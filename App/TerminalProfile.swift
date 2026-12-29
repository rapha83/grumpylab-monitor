import CryptoKit
import Foundation
import NIOSSH

/// Independent profiles and per-host keys. Never read or promote the monitor identity.
struct TerminalProfile: Codable, Equatable {
  let address: String
  let port: Int
  let user: String
  let hostKey: String
  let distribution: String?

  var destination: Destination {
    Destination(address: address, user: user, port: port, hostKey: hostKey)
  }

  static func account(_ machine: Machine) -> String { machine.terminalAccount }
  static func keyAccount(_ machine: Machine) -> String { machine.terminalKey }

  func validate(for machine: Machine) throws {
    try destination.validate()
    guard user.utf8.count <= 128, user.rangeOfCharacter(from: .controlCharacters) == nil,
      hostKey.utf8.count <= 1024,
      distribution == nil || TerminalPlan(machine: machine, useWSL: true, distribution: distribution) != nil
    else { throw AccessIssue.invalidHost }
  }

  static func load(_ machine: Machine) throws -> Self? {
    guard let data = try Vault.read(account(machine)) else { return nil }
    let profile = try JSONDecoder().decode(Self.self, from: data)
    try profile.validate(for: machine)
    return profile
  }

  func save(_ machine: Machine) throws {
    try validate(for: machine)
    try Vault.write(JSONEncoder().encode(self), to: Self.account(machine))
  }

  static func identity(for machine: Machine, create: Bool = false) throws -> NIOSSHPrivateKey {
    let name = keyAccount(machine)
    if let raw = try Vault.read(name) {
      return try NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey(rawRepresentation: raw))
    }
    guard create else { throw AccessIssue.unauthorized }
    let key = Curve25519.Signing.PrivateKey()
    try Vault.write(key.rawRepresentation, to: name)
    return NIOSSHPrivateKey(ed25519Key: key)
  }
}
