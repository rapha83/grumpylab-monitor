import UIKit
import RoyalVNCKit

enum ScreenProgress {
  case opening, login, firstFrame, decoding
  var title: String {
    switch self {
    case .opening: return L("Conectando…")
    case .login: return L("Aguardando autorização do Mac…")
    case .firstFrame: return L("Conectado. Aguardando a primeira imagem…")
    case .decoding: return L("Preparando a imagem…")
    }
  }
  var timeout: String {
    switch self {
    case .opening: return L("O serviço remoto não respondeu. Confira a rede, o endereço e a porta.")
    case .login: return L("O Mac respondeu, mas não confirmou o acesso. Confira a conta, a senha e se há um pedido de autorização na tela do Mac.")
    case .firstFrame: return L("O Mac aceitou a conexão, mas ainda não enviou a imagem. Confira se a sessão do Mac está ativa.")
    case .decoding: return L("A imagem chegou, mas não foi possível exibi-la.")
    }
  }
}

struct DesktopTile {
  let id: Int
  let rect: CGRect
  let image: CGImage

  static func copy(_ source: UnsafeRawPointer, damage: DesktopDamage) -> [Self]? {
    var result = [Self]()
    let full = damage.prefersFullFrame
    result.reserveCapacity(full ? 1 : damage.tiles.count)
    let color = CGColorSpaceCreateDeviceRGB()
    let bounds = CGRect(x: 0, y: 0, width: damage.width, height: damage.height)
    for id in full ? Set([0]) : damage.tiles {
      let rect = full ? bounds : damage.rect(id)
      let w = Int(rect.width), h = Int(rect.height)
      let stride = w * 4
      let start = source.advanced(by: (Int(rect.minY) * damage.width + Int(rect.minX)) * 4)
      let pixels: Data
      if full {
        pixels = Data(bytes: source, count: h * stride)
      } else {
        var region = Data(count: h * stride)
        region.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
          guard let ptr = dst.baseAddress else { return }
          for row in 0..<h {
            ptr.advanced(by: row * stride).copyMemory(from: start.advanced(by: row * damage.width * 4), byteCount: stride)
          }
        }
        pixels = region
      }
      guard let provider = CGDataProvider(data: pixels as CFData),
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: stride, space: color,
          bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
      else { return nil }
      result.append(Self(id: id, rect: rect, image: image))
    }
    return result
  }
}

enum DesktopEvent {
  case patches(CGSize, [DesktopTile], Double)
  case progress(ScreenProgress)
  case frame(CGImage)
  case certificate(String)
  case failed(String)
}

protocol DesktopSession: AnyObject {
  func start(_ password: String)
  func send(_ event: DesktopInput)
  func stop()
}

/// FreeRDP owns the framebuffer. Access it and the input channel only on this queue.
/// The cancellation handle stays live under the lock until an abort has returned.
final class WindowsDesktop: DesktopSession {
  private let endpoint: DesktopEndpoint
  private let pin: String
  private let output: (DesktopEvent) -> Void
  private let worker = DispatchQueue(label: "desktop.rdp", qos: .userInitiated)
  private let lock = NSLock()
  private var handle: OpaquePointer?
  private var cancelled = false
  private var drawing = false
  private var lastFrame = 0.0

  init(_ endpoint: DesktopEndpoint, pin: String, output: @escaping (DesktopEvent) -> Void) {
    self.endpoint = endpoint
    self.pin = pin
    self.output = output
  }

  func start(_ password: String) {
    worker.async { [self] in
      guard let client = glrdp_new() else { fail(L("Não foi possível iniciar o RDP.")); return }
      lock.lock()
      if cancelled { lock.unlock(); glrdp_free(client); return }
      handle = client
      lock.unlock()
      let login = endpoint.account
      // The first handshake deliberately has no credentials and stops at the certificate.
      let connected = glrdp_connect(client, endpoint.address, endpoint.port,
        pin.isEmpty ? "" : login.domain, pin.isEmpty ? "GrumpyLab" : login.name,
        pin.isEmpty ? "" : password, pin)
      if connected != 0 { scheduleTick(); return }
      let observed = String(cString: glrdp_fingerprint(client))
      shutdown()
      if observed.isEmpty {
        fail(L("Não foi possível verificar o servidor RDP. Confira a rede, a porta e o certificado."))
      } else if pin.isEmpty {
        DispatchQueue.main.async { [output] in output(.certificate(observed)) }
      } else if pin != observed {
        fail(L("Certificado diferente do aprovado. A senha não foi enviada. Verifique o servidor RDP antes de remover a aprovação."))
      } else {
        fail(L("O servidor RDP não abriu a sessão. Confira a conta, a senha e a permissão de acesso remoto."))
      }
    }
  }

  private func fail(_ reason: String) {
    DispatchQueue.main.async { [output] in output(.failed(reason)) }
  }

  private func shutdown() {
    lock.lock()
    let old = handle
    handle = nil
    lock.unlock()
    if let old { glrdp_free(old) }
  }

  private func scheduleTick() {
    worker.async { [self] in
      guard let handle else { return }
      guard glrdp_tick(handle) != 0 else {
        shutdown()
        fail(L("O servidor RDP encerrou a conexão."))
        return
      }
      let now = ProcessInfo.processInfo.systemUptime
      if !drawing && now - lastFrame > 1.0 / 30.0 {
        var w: Int32 = 0, h: Int32 = 0, stride: Int32 = 0
        if let bytes = glrdp_frame(handle, &w, &h, &stride),
          let data = CGDataProvider(data: Data(bytes: bytes, count: Int(h * stride)) as CFData),
          let image = CGImage(width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: Int(stride), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
            provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
          lastFrame = now
          drawing = true
          DispatchQueue.main.async { [self] in
            output(.frame(image))
            worker.async { [self] in drawing = false }
          }
        }
      }
      scheduleTick()
    }
  }

  func send(_ event: DesktopInput) {
    worker.async { [self] in
      guard let handle else { return }
      switch event {
      case let .pointer(action, x, y): glrdp_pointer(handle, x, y, action.rawValue)
      case let .key(key): glrdp_key(handle, key.rawValue, 0)
      case let .text(value): for code in value.utf16 { glrdp_key(handle, code, 1) }
      }
    }
  }

  func stop() {
    lock.lock()
    cancelled = true
    if let handle { glrdp_abort(handle) }
    lock.unlock()
    worker.async { [self] in shutdown() }
  }
}

final class MacDesktop: NSObject, DesktopSession, VNCConnectionDelegate {
  private let connection: VNCConnection
  private let user: String
  private let output: (DesktopEvent) -> Void
  private let lock = NSLock()
  private let linuxVNC: Bool
  private var credential: VNCCredential?
  private var usedAccount = false
  private var stopped = false
  private var pending: VNCFramebuffer?
  private var damage = DesktopDamage(width: 0, height: 0)
  private var timer: Timer?
  private var rendering = false
  private var firstImage = true
  private let drawingQueue = DispatchQueue(label: "desktop.vnc.image", qos: .userInitiated)

  init(_ endpoint: DesktopEndpoint, output: @escaping (DesktopEvent) -> Void) {
    linuxVNC = endpoint.kind == .vnc
    user = endpoint.user
    self.output = output
    let options = VNCConnection.Settings(isDebugLoggingEnabled: false, hostname: endpoint.address,
      port: endpoint.port, isShared: true, isScalingEnabled: true, useDisplayLink: false,
      inputMode: .forwardKeyboardShortcutsEvenIfInUseLocally, isClipboardRedirectionEnabled: false,
      colorDepth: .depth24Bit, frameEncodings: [.zlib, .hextile, .zrle, .rre])
    connection = VNCConnection(settings: options, framebufferAllocator: VNCFramebufferMallocAllocator())
    super.init()
    connection.delegate = self
  }

  func start(_ password: String) {
    lock.lock()
    if linuxVNC { credential = VNCPasswordCredential(password: password) }
    else { credential = VNCUsernamePasswordCredential(username: user, password: password) }
    lock.unlock()
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.draw() }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    connection.connect()
  }

  func connection(_ connection: VNCConnection, credentialFor authenticationType: VNCAuthenticationType,
    completion: @escaping (VNCCredential?) -> Void) {
    lock.lock()
    let supplied = authenticationType == (linuxVNC ? .vnc : .appleRemoteDesktop) && !stopped ? credential : nil
    credential = nil
    usedAccount = supplied != nil
    lock.unlock()
    if supplied != nil {
      DispatchQueue.main.async { [output] in output(.progress(.login)) }
    }
    completion(supplied)
  }

  func connection(_ connection: VNCConnection, stateDidChange state: VNCConnection.ConnectionState) {
    lock.lock()
    let refused = state.status == .connected && !usedAccount
    let ended = !stopped && (refused || state.status == .disconnected)
    lock.unlock()
    if state.status == .connected && !refused {
      DispatchQueue.main.async { [output] in output(.progress(.firstFrame)) }
    }
    guard ended else { return }
    DispatchQueue.main.async { [output, linuxVNC] in
      if linuxVNC {
        output(.failed(refused ? L("O servidor precisa exigir senha VNC.") : L("A sessão VNC terminou. Confira a rede e a senha VNC.")))
        return
      }
      output(.failed(refused ? L("O Mac precisa exigir uma conta do macOS.")
        : L("O Mac encerrou a conexão. Confira a rede, o Compartilhamento de Tela e a senha da conta.")))
    }
  }

  func connection(_ connection: VNCConnection, didCreateFramebuffer framebuffer: VNCFramebuffer) {}
  func connection(_ connection: VNCConnection, didResizeFramebuffer framebuffer: VNCFramebuffer) {}
  func connection(_ connection: VNCConnection, didUpdateCursor cursor: VNCCursor) {}
  func connection(_ connection: VNCConnection, didUpdateFramebuffer framebuffer: VNCFramebuffer,
    x: UInt16, y: UInt16, width: UInt16, height: UInt16) {
    lock.lock()
    if usedAccount && !stopped {
      let w = Int(framebuffer.size.width), h = Int(framebuffer.size.height)
      if damage.width != w || damage.height != h || (pending != nil && pending !== framebuffer) {
        damage = DesktopDamage(width: w, height: h)
        damage.mark(x: 0, y: 0, width: w, height: h)
      } else {
        damage.mark(x: Int(x), y: Int(y), width: Int(width), height: Int(height))
      }
      pending = framebuffer
    }
    lock.unlock()
  }

  private func draw() {
    guard !rendering else { return }
    lock.lock()
    guard let frame = pending, !damage.tiles.isEmpty else { lock.unlock(); return }
    let changed = damage
    damage = DesktopDamage(width: changed.width, height: changed.height)
    pending = nil
    lock.unlock()
    if firstImage { firstImage = false; output(.progress(.decoding)) }
    rendering = true
    drawingQueue.async { [weak self] in
      let start = ProcessInfo.processInfo.systemUptime
      let pictures = Self.snapshot(frame, changed)
      let seconds = ProcessInfo.processInfo.systemUptime - start
      DispatchQueue.main.async { [weak self] in
        guard let self, self.timer != nil else { return }
        self.rendering = false
        if let pictures {
          self.output(.patches(CGSize(width: changed.width, height: changed.height), pictures, seconds))
        } else { self.output(.failed(ScreenProgress.decoding.timeout)) }
      }
    }
  }

  private static func snapshot(_ frame: VNCFramebuffer, _ changed: DesktopDamage) -> [DesktopTile]? {
    guard frame.surfaceByteCount == changed.width * changed.height * 4 else { return nil }
    frame.allocator.lockReadOnly()
    defer { frame.allocator.unlockReadOnly() }
    return DesktopTile.copy(frame.surfaceAddress, damage: changed)
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    lock.lock()
    stopped = true
    pending = nil
    credential = nil
    lock.unlock()
    connection.disconnect()
  }

  func send(_ event: DesktopInput) {
    switch event {
    case let .pointer(action, x, y):
      if action == .leftDown {
        connection.mouseButtonDown(.left, x: x, y: y)
      } else if action == .leftUp {
        connection.mouseButtonUp(.left, x: x, y: y)
      } else if action == .move {
        connection.mouseMove(x: x, y: y)
      } else if action == .wheelDown || action == .wheelUp {
        connection.mouseWheel(action == .wheelUp ? .up : .down, x: x, y: y, steps: 1)
      } else {
        let button: VNCMouseButton = action == .click ? .left : .right
        connection.mouseButtonDown(button, x: x, y: y)
        connection.mouseButtonUp(button, x: x, y: y)
      }
    case let .key(key):
      let code: VNCKeyCode
      switch key {
      case .escape: code = .escape
      case .enter: code = .return
      case .backspace: code = .delete
      case .tab: code = .tab
      case .up: code = .upArrow
      case .down: code = .downArrow
      case .left: code = .leftArrow
      case .right: code = .rightArrow
      }
      press(code)
    case let .text(text): VNCKeyCode.keyCodesFrom(characters: text).forEach(press)
    }
  }

  private func press(_ code: VNCKeyCode) {
    connection.keyDown(code)
    connection.keyUp(code)
  }
}
