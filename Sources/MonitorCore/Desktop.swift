import Foundation

enum DesktopProtocol: String, Codable {
  case rdp, screenSharing, vnc
  init(_ machine: Machine) { self = machine.usesRDP ? .rdp : machine.isLinux ? .vnc : .screenSharing }
  var port: UInt16 { self == .rdp ? 3389 : 5900 }
  var title: String { self == .rdp ? L("Área de Trabalho Remota") : self == .vnc ? "VNC" : L("Compartilhamento de Tela") }
}

/// Only non-secret endpoint details. A changed address or port always requires a new pin.
struct DesktopEndpoint: Equatable, Codable {
  let kind: DesktopProtocol
  let address: String
  let port: UInt16
  let user: String

  init?(_ machine: Machine, address: String, port: String, user: String, allowDNS: Bool = false) {
    let address = address.trimmingCharacters(in: .whitespaces)
    let user = DesktopProtocol(machine) == .vnc ? "" : user.trimmingCharacters(in: .whitespaces)
    guard let server = ServerAddress(address),
      server.kind == .privateIP || (allowDNS && server.kind == .dns),
      let number = UInt16(port), number > 0,
      (DesktopProtocol(machine) == .vnc || !user.isEmpty), user.utf8.count < (machine.usesRDP ? 256 : 64),
      user.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    if machine.usesRDP {
      let parts = user.split(separator: "\\", omittingEmptySubsequences: false)
      guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
    }
    kind = DesktopProtocol(machine)
    self.address = server.host
    self.port = number
    self.user = user
  }

  var account: (domain: String, name: String) {
    guard kind == .rdp, let slash = user.firstIndex(of: "\\") else { return ("", user) }
    return (String(user[..<slash]), String(user[user.index(after: slash)...]))
  }
}

struct DesktopCertificate: Codable {
  let address: String
  let port: UInt16
  let sha256: String

  func matches(_ destination: DesktopEndpoint) -> Bool {
    destination.kind == .rdp && address == destination.address && port == destination.port
      && sha256.utf8.count == 64 && sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
  }
}

enum DesktopKey: UInt16 {
  case escape = 1, backspace = 14, tab = 15, enter = 28
  case left = 0x14b, right = 0x14d, up = 0x148, down = 0x150
}
enum DesktopPointer: Int32 { case click = 1, secondary, wheelUp, wheelDown, move = 5, leftDown = 6, leftUp = 7 }
enum DesktopInput {
  case pointer(DesktopPointer, UInt16, UInt16)
  case key(DesktopKey)
  case text(String)
}

struct DesktopControl {
  private(set) var enabled = false
  private(set) var size: CGSize = .zero
  mutating func received(_ newSize: CGSize) {
    if newSize != size { enabled = false }
    size = newSize
  }
  mutating func enable() { enabled = size.width > 0 && size.height > 0 }
  mutating func suspend() { enabled = false }
  func pointer(_ action: DesktopPointer, at p: CGPoint) -> DesktopInput? {
    guard enabled, p.x >= 0, p.y >= 0, p.x < size.width, p.y < size.height,
      size.width <= 65535, size.height <= 65535 else { return nil }
    return .pointer(action, UInt16(p.x), UInt16(p.y))
  }
}

/// Pixel-space tiles, not points. Keep all outstanding changes until the renderer takes them.
struct DesktopDamage {
  static let side = 256
  let width: Int
  let height: Int
  private(set) var tiles = Set<Int>()
  private var columns: Int { (width + Self.side - 1) / Self.side }

  init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }

  mutating func mark(x: Int, y: Int, width w: Int, height h: Int) {
    guard x >= 0, y >= 0, x < width, y < height, w > 0, h > 0 else { return }
    let lastX = x + min(w, width - x) - 1
    let lastY = y + min(h, height - y) - 1
    for row in (y / Self.side)...(lastY / Self.side) {
      for column in (x / Self.side)...(lastX / Self.side) {
        tiles.insert(row * columns + column)
      }
    }
  }

  // On older iPads a contiguous copy costs less once roughly 40% of pixels are dirty.
  var prefersFullFrame: Bool {
    let threshold = Int64(width) * Int64(height) * 2 / 5
    var pixels: Int64 = 0
    for id in tiles {
      let box = rect(id)
      pixels += Int64(box.width * box.height)
      if pixels >= threshold { return true }
    }
    return false
  }

  func rect(_ id: Int) -> CGRect {
    let x = id % columns * Self.side, y = id / columns * Self.side
    return CGRect(x: x, y: y, width: min(Self.side, width - x), height: min(Self.side, height - y))
  }
}

/// Relative movement in screen points, retaining subpixel precision at high zoom.
struct DesktopCursor {
  private(set) var point: CGPoint = .zero

  mutating func place(_ target: CGPoint, in size: CGSize) {
    point = CGPoint(x: max(0, min(target.x, size.width - 1)),
                    y: max(0, min(target.y, size.height - 1)))
  }

  mutating func move(_ delta: CGPoint, zoom: CGFloat, in size: CGSize) {
    guard zoom > 0 else { return }
    place(CGPoint(x: point.x + delta.x / zoom, y: point.y + delta.y / zoom), in: size)
  }
}

/// Preserve the last valid position for a release even if control is suspended.
struct DesktopDrag {
  private var last: (UInt16, UInt16)?
  var active: Bool { last != nil }

  mutating func begin(_ control: DesktopControl, at point: CGPoint) -> DesktopInput? {
    guard !active, case let .pointer(_, x, y) = control.pointer(.leftDown, at: point) else { return nil }
    last = (x, y)
    return .pointer(.leftDown, x, y)
  }

  mutating func move(_ control: DesktopControl, to point: CGPoint) -> DesktopInput? {
    guard active, case let .pointer(_, x, y) = control.pointer(.move, at: point) else { return nil }
    last = (x, y)
    return .pointer(.move, x, y)
  }

  mutating func finish() -> DesktopInput? {
    guard let (x, y) = last else { return nil }
    last = nil
    return .pointer(.leftUp, x, y)
  }
}
