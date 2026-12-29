import CryptoKit
import Foundation
import NIOSSH

@MainActor
final class PairingSession {
  let offer: PairOffer
  let machine: Machine
  let destination: Destination
  private let previous: MachineCatalog
  private let invitation: SSHSession
  private let reader: SSHLink
  private var verified = false

  init(_ offer: PairOffer, catalog: MachineCatalog) throws {
    try offer.checkTime()
    self.offer = offer
    previous = catalog
    machine = try offer.newMachine(in: catalog)
    destination = Destination(address: offer.address, user: "monitor", port: offer.port,
                              hostKey: "ssh-ed25519 " + offer.host, monitorModels: offer.extras)
    try destination.validate()
    for old in catalog.machines + catalog.archived {
      if let existing = try Destination.load(old),
         existing.hostKey.split(separator: " ").dropFirst().first == Substring(offer.host)
          || (ServerAddress(existing.address) == ServerAddress(offer.address) && existing.port == offer.port) {
        throw PairOffer.Issue.duplicate
      }
    }
    var ticket = destination
    ticket.user = "pair-" + offer.id
    invitation = SSHSession(ticket)
    reader = SSHLink(machine: machine, destination: destination)
  }

  func close() {
    invitation.close()
    reader.close()
  }

  func code() throws -> String {
    let key = String(openSSHPublicKey: try Vault.identity().publicKey)
    guard let part = key.split(separator: " ").dropFirst().first,
          let data = Data(base64Encoded: String(part)) else { throw AccessIssue.keychain }
    let hex = SHA256.hash(data: data).prefix(4).map { String(format: "%02X", $0) }.joined()
    return String(hex.prefix(4)) + " " + String(hex.suffix(4))
  }

  func connect() async throws {
    defer { close() }
    try offer.checkTime()
    try Task.checkCancellation()
    guard try await invitation.run(command: "grumpylab-pair-v1") == Data("pending".utf8)
    else { throw PairOffer.Issue.denied }
    while true {
      try await Task.sleep(nanoseconds: 1_000_000_000)
      try offer.checkTime()
      let status = try await invitation.run(command: "grumpylab-status-v1")
      if status == Data("approved".utf8) { break }
      guard status == Data("pending".utf8) else { throw PairOffer.Issue.denied }
    }
    try Task.checkCancellation()
    _ = try await reader.snapshot()
    if offer.extras, await reader.collect() == nil { throw AccessIssue.service }
    try Task.checkCancellation()
    verified = true
  }

  // This method runs synchronously on the main actor. Insert a fresh item only.
  func commit() throws -> MachineCatalog {
    guard verified else { throw PairOffer.Issue.denied }
    verified = false
    var next = previous
    try next.save(machine)
    guard try MachineStore.load() == previous else { throw AccessIssue.keychain }
    let key = Destination.key(machine)
    try Vault.insert(JSONEncoder().encode(destination), to: key)
    do { try MachineStore.commit(next, replacing: previous) }
    catch {
      try Vault.write(nil, to: key)
      throw error
    }
    return next
  }
}
