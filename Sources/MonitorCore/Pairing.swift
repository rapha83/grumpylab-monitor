import Foundation

/// Only a public SSH identity, a single-use invitation and display metadata.
/// Never deserialize a catalog, a terminal profile or shell arguments from a QR.
struct PairOffer: Decodable {
  let v: Int
  let name: String
  let platform: Machine.Platform
  let address: String
  let port: Int
  let host: String
  let id: String
  let expires: Int
  let extras: Bool
  enum Issue: Error { case invalid, expired, duplicate, denied }

  static func parse(_ text: String, now: Date = Date()) throws -> Self {
    guard text.hasPrefix("GLPAIR:"), text.utf8.count <= 1024 else { throw Issue.invalid }
    let data = Data(text.dropFirst(7).utf8)
    guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          Set(fields.keys) == ["v", "name", "platform", "address", "port", "host", "id", "expires", "extras"],
          let value = try? JSONDecoder().decode(Self.self, from: data),
          value.v == 1, ServerAddress(value.address)?.kind == .privateIP, (1024...65535).contains(value.port),
          value.id.utf8.count == 32, value.id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
          !value.name.isEmpty, value.name.count <= 32, value.name.utf8.count <= 128,
          value.name == value.name.trimmingCharacters(in: .whitespacesAndNewlines),
          value.name.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl && !CharacterSet.controlCharacters.contains($0) }),
          let blob = Data(base64Encoded: value.host), blob.count == 51, blob.base64EncodedString() == value.host,
          blob.prefix(19) == Data([0,0,0,11] + Array("ssh-ed25519".utf8) + [0,0,0,32])
    else { throw Issue.invalid }
    try value.checkTime(now)
    return value
  }

  func checkTime(_ now: Date = Date()) throws {
    let remaining = Double(expires) - now.timeIntervalSince1970
    guard remaining > 0 && remaining <= 210 else { throw Issue.expired }
  }

  func newMachine(in catalog: MachineCatalog) throws -> Machine {
    var machine = Machine.new(platform, title: name)
    machine.localCollector = extras
    var copy = catalog
    try copy.save(machine)
    return machine
  }
}
