import Foundation

/// Identity is independent of the order, display name and hardware illustration.
/// IDs 0...2 are the original Keychain suffixes. New IDs never reuse a slot.
struct Machine: Codable, Hashable, Identifiable {
  enum Platform: String, Codable, CaseIterable { case macOS, windows, linux }
  enum Icon: String, Codable, CaseIterable { case compact, mini, tower, tux
    var title: String {
      switch self {
      case .compact: return L("Compacto")
      case .mini: return "Mini"
      case .tower: return L("Torre")
      case .tux: return "Tux"
      }
    }
    static func options(for platform: Platform) -> [Self] {
      allCases.filter { $0 != .tux || platform == .linux }
    }
    static func preferred(for platform: Platform) -> Self {
      switch platform {
      case .macOS: return .compact
      case .windows: return .tower
      case .linux: return .tux
      }
    }
  }
  let id: String
  let platform: Platform
  var title: String
  var icon: Icon
  var group = ""
  var favorite = false
  var shortLabel: String?
  var hardware: String?
  var gpuName: String?
  // Optional fields preserve decoding and equality for existing catalogs.
  var localCollector: Bool?
  var linuxRDP: Bool?
  var alerts: AlertRules?
  var isLinux: Bool { platform == .linux }
  var usesRDP: Bool { isWindows || (isLinux && linuxRDP == true) }
  var shortTitle: String { shortLabel ?? title }
  var isWindows: Bool { platform == .windows }
  var chip: String { hardware ?? (isWindows ? "Windows" : isLinux ? "Linux" : "Apple Silicon") }

  static let macA = Machine(id: "0", platform: .macOS, title: "Mac A", icon: .compact)
  static let macB = Machine(id: "1", platform: .macOS, title: "Mac B", icon: .mini)
  static let windows = Machine(id: "2", platform: .windows, title: "Windows", icon: .tower)
  static let legacy = [macA, macB, windows]

  static func new(_ platform: Platform, title: String) -> Machine {
    Machine(id: UUID().uuidString, platform: platform, title: title,
            icon: .preferred(for: platform))
  }

  var monitorAccount: String { "machine.\(id)" }
  var terminalAccount: String { "terminal.profile.v1.\(id)" }
  var terminalKey: String { "terminal.identity.v1.\(id)" }
  var desktopAccount: String { "desktop.profile.\(id)" }
  var certificateAccount: String { "desktop.certificate.\(id)" }
}

struct MachineCatalog: Codable, Equatable {
  enum Issue: Error { case invalid, duplicateName, lastMachine, missing }
  enum Filter: Equatable {
    case all, favorites, group(String)
    func includes(_ machine: Machine) -> Bool {
      switch self {
      case .all: return true
      case .favorites: return machine.favorite
      case .group(let group): return machine.group == group
      }
    }
  }

  private(set) var machines: [Machine]
  // Removing from the dashboard is reversible and never deletes a Keychain item.
  private(set) var archived: [Machine] = []
  init(_ machines: [Machine] = Machine.legacy) { self.machines = machines }

  static func load(_ data: Data?, initial: [Machine] = Machine.legacy) throws -> Self {
    let value = try data.map { try JSONDecoder().decode(Self.self, from: $0) } ?? Self(initial)
    try value.validate()
    return value
  }

  private func validate() throws {
    let all = machines + archived
    guard !machines.isEmpty, Set(all.map(\.id)).count == all.count else { throw Issue.invalid }
    var names = Set<String>()
    for item in all {
      let legacy = Machine.legacy.first { $0.id == item.id }
      guard (legacy?.platform == item.platform || UUID(uuidString: item.id)?.uuidString == item.id),
            item.alerts?.valid != false, !item.title.isEmpty, item.title.count <= 32, item.group.count <= 32,
            [item.title, item.group].allSatisfy({
              $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines)
                && $0.rangeOfCharacter(from: .controlCharacters) == nil
            }) else { throw Issue.invalid }
      guard names.insert(item.title.lowercased()).inserted else { throw Issue.duplicateName }
    }
  }

  func encoded() throws -> Data {
    try validate()
    return try JSONEncoder().encode(self)
  }

  mutating func save(_ item: Machine) throws {
    var next = self
    if let i = machines.firstIndex(where: { $0.id == item.id }) {
      guard item.platform == machines[i].platform else { throw Issue.invalid }
      next.machines[i] = item
    } else {
      guard UUID(uuidString: item.id) != nil else { throw Issue.invalid }
      next.machines.append(item)
    }
    try next.validate()
    self = next
  }

  mutating func move(from: Int, to: Int) throws {
    guard machines.indices.contains(from), machines.indices.contains(to) else { throw Issue.missing }
    machines.insert(machines.remove(at: from), at: to)
  }

  mutating func archive(_ id: String) throws {
    guard machines.count > 1 else { throw Issue.lastMachine }
    guard let i = machines.firstIndex(where: { $0.id == id }) else { throw Issue.missing }
    archived.append(machines.remove(at: i))
  }

  mutating func restore(_ id: String) throws {
    guard let i = archived.firstIndex(where: { $0.id == id }) else { throw Issue.missing }
    machines.append(archived.remove(at: i))
  }
}
