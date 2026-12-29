import CommonCrypto
import Darwin
import Foundation
import Security

enum PasswordIssue: Error, Equatable {
  case invalidLength, mismatch, incorrect, locked(Int), unavailable
  var message: String {
    switch self {
    case .invalidLength: return L("Use de 8 a 128 caracteres. A senha não pode conter apenas espaços.")
    case .mismatch: return L("A confirmação não corresponde à nova senha.")
    case .incorrect: return L("Senha local incorreta.")
    case .locked(let seconds): return L("Aguarde %@ s antes de tentar novamente.", seconds)
    case .unavailable: return L("Não foi possível verificar a senha neste aparelho.")
    }
  }
}

/// Store only a salted verifier and retry state. The password never enters SSH.
struct TerminalPassword: Codable {
  private let salt: Data
  private let digest: Data
  // A missing identifier keeps previous password-only records compatible.
  var biometricID: UUID?
  private var failures = 0
  private var retryAfter: Date?

  init(new: String, confirmation: String) throws {
    guard new == confirmation else { throw PasswordIssue.mismatch }
    guard (8...128).contains(new.count), new.utf8.count <= 1024,
      !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw PasswordIssue.invalidLength }
    var bytes = [UInt8](repeating: 0, count: 16)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess
    else { throw PasswordIssue.unavailable }
    salt = Data(bytes)
    digest = try Self.derive(new, salt: salt)
  }

  private static func derive(_ value: String, salt: Data) throws -> Data {
    guard salt.count == 16, value.utf8.count <= 1024 else { throw PasswordIssue.unavailable }
    let password = value.precomposedStringWithCanonicalMapping
    var output = [UInt8](repeating: 0, count: 32)
    let result = password.withCString { pass in
      salt.withUnsafeBytes { raw in
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass, password.utf8.count,
          raw.bindMemory(to: UInt8.self).baseAddress, salt.count,
          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &output, 32)
      }
    }
    guard result == kCCSuccess else { throw PasswordIssue.unavailable }
    return Data(output)
  }

  mutating func verify(_ candidate: String, at date: Date) throws {
    if let retryAfter, retryAfter > date {
      throw PasswordIssue.locked(Int(min(3600, ceil(retryAfter.timeIntervalSince(date)))))
    }
    guard digest.count == 32, (0...10).contains(failures) else { throw PasswordIssue.unavailable }
    let entered = try Self.derive(candidate, salt: salt)
    let valid = digest.withUnsafeBytes { stored in
      entered.withUnsafeBytes { provided in
        timingsafe_bcmp(stored.baseAddress!, provided.baseAddress!, 32) == 0
      }
    }
    guard valid else {
      failures = min(10, failures + 1)
      if failures >= 5 {
        let seconds = min(900, 30 << (failures - 5))
        retryAfter = date.addingTimeInterval(Double(seconds))
        throw PasswordIssue.locked(seconds)
      }
      throw PasswordIssue.incorrect
    }
    failures = 0
    retryAfter = nil
  }
}
