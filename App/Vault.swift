import CryptoKit
import Foundation
import NIOSSH
import Security

enum AccessIssue: Error {
  case dns, privateOnly, refused, connectTimeout, noRoute
  case keychain, invalidHost, wrongHost, unauthorized, timeout, service, unavailable, tooLarge
  var title: String {
    switch self {
    case .keychain: return L("Keychain indisponível")
    case .invalidHost: return L("Confira o endereço e a chave do servidor")
    case .wrongHost: return L("Chave do servidor divergente")
    case .unauthorized: return L("Chave SSH recusada")
    case .timeout: return L("Leitura atrasada")
    case .service: return L("Serviço indisponível")
    case .dns: return L("Falha de DNS")
    case .privateOnly: return L("O destino da tela remota precisa ter endereço privado.")
    case .refused: return L("Porta recusada")
    case .connectTimeout: return L("Tempo esgotado")
    case .noRoute: return L("Sem rota")
    case .unavailable: return L("Sem resposta")
    case .tooLarge: return L("Resposta acima do limite")
    }
  }
}

enum Vault {
  private static func query(_ name: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier ?? "lab.grumpy.monitor",
      kSecAttrAccount as String: name,
    ]
  }

  static func read(_ name: String) throws -> Data? {
    var q = query(name)
    q[kSecReturnData as String] = true
    var object: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &object)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = object as? Data else { throw AccessIssue.keychain }
    return data
  }

  static func insert(_ data: Data, to name: String) throws {
    var item = query(name)
    item[kSecValueData as String] = data
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AccessIssue.keychain }
  }

  static func write(_ data: Data?, to name: String) throws {
    let q = query(name)
    guard let data else {
      let status = SecItemDelete(q as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw AccessIssue.keychain
      }
      return
    }
    let fields: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let result = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
    if result == errSecItemNotFound {
      let new = q.merging(fields) { _, b in b }
      guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else {
        throw AccessIssue.keychain
      }
    } else if result != errSecSuccess {
      throw AccessIssue.keychain
    }
  }

  static func identity() throws -> NIOSSHPrivateKey {
    let name = "device.ed25519"
    if let data = try read(name) {
      return try NIOSSHPrivateKey(
        ed25519Key: Curve25519.Signing.PrivateKey(rawRepresentation: data))
    }
    let new = Curve25519.Signing.PrivateKey()
    try write(new.rawRepresentation, to: name)
    return NIOSSHPrivateKey(ed25519Key: new)
  }
}

/// O token fica vinculado ao destino e à chave pública do servidor no mesmo item do Keychain.
struct Destination: Codable {
  var address: String
  var user: String
  var port: Int
  var hostKey: String
  var apiPort: Int? = nil  // Single-port records from earlier versions.
  var omlxPort: Int?
  var ollamaPort: Int?
  var monitorModels: Bool?
  var modelsEnabled: Bool { monitorModels ?? (omlxPort != nil || ollamaPort != nil) }
  func port(for service: ModelService) -> Int? { service == .omlx ? omlxPort : service == .ollama ? ollamaPort : nil }
  var token: String?
  var distro: String?

  func validate() throws {
    guard distro.map({ Distro($0) != nil }) ?? true, ServerAddress(address) != nil,
      (1...65535).contains(port), !user.isEmpty,
      hostKey.hasPrefix("ssh-ed25519 "), (try? NIOSSHPublicKey(openSSHPublicKey: hostKey)) != nil,
      [omlxPort, ollamaPort].compactMap({ $0 }).allSatisfy({ (1...65535).contains($0) }),
      omlxPort == nil || omlxPort != ollamaPort,
      token?.utf8.allSatisfy({ $0 >= 33 && $0 <= 126 }) ?? true
    else { throw AccessIssue.invalidHost }
  }
  static func key(_ machine: Machine) -> String { machine.monitorAccount }

  static func load(_ machine: Machine) throws -> Destination? {
    guard let data = try Vault.read(key(machine)) else { return nil }
    var value = try JSONDecoder().decode(Self.self, from: data)
    if let old = value.apiPort, value.omlxPort == nil, value.ollamaPort == nil {
      if machine.id == Machine.macA.id { value.omlxPort = old }
      if machine.id == Machine.macB.id { value.ollamaPort = old }
      value.apiPort = nil
    }
    try value.validate()
    return value
  }
  func save(_ machine: Machine) throws {
    try validate()
    try Vault.write(JSONEncoder().encode(self), to: Self.key(machine))
  }
}

/// One metadata item per device. Never rewrites the 0.4.x credentials.
enum MachineStore {
  private static let account = "machines.catalog.v1"

  static func load() throws -> MachineCatalog {
    try MachineCatalog.load(Vault.read(account))
  }

  static func commit(_ next: MachineCatalog, replacing current: MachineCatalog) throws {
    let data = try next.encoded()
    guard try load() == current else { throw AccessIssue.keychain }
    try Vault.write(data, to: account)
  }
}
