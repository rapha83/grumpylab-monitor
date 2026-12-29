import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A host only. Ports and credentials must come from their own fields.
/// Keep the original spelling in saved profiles, canonicalize at connection time.
struct ServerAddress: Equatable, Sendable {
  enum Kind: Sendable { case privateIP, publicIP, dns }
  let host: String
  let kind: Kind

  init?(_ value: String) {
    guard !value.isEmpty, value.utf8.count <= 254,
          value.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
    var raw = value
    if raw.first == "[", raw.last == "]", raw.contains(":") {
      raw = String(raw.dropFirst().dropLast())
    }
    if raw.contains(":") {
      var v6 = in6_addr()
      guard raw.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }),
            inet_pton(AF_INET6, raw, &v6) == 1 else { return nil }
      let octets = withUnsafeBytes(of: v6) { Array($0) }
      if octets[0] & 0xfe == 0xfc {
        kind = .privateIP
      } else if octets.prefix(12).elementsEqual([0, 100, 255, 155, 0, 0, 0, 0, 0, 0, 0, 0]) {
        // DNS64 well-known prefix. Never treat translated addresses as a private desktop.
        let ipv4 = octets.suffix(4).map(String.init).joined(separator: ".")
        guard ServerAddress(ipv4)?.kind == .publicIP else { return nil }
        kind = .publicIP
      } else if octets[0] & 0xe0 == 0x20 {
        kind = .publicIP
      } else {
        return nil
      }
      var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
      guard inet_ntop(AF_INET6, &v6, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
      host = String(cString: buf)
      return
    }
    let fields = raw.split(separator: ".", omittingEmptySubsequences: false)
    let bytes = fields.compactMap { UInt8($0) }
    if bytes.count == 4, bytes.map(String.init).joined(separator: ".") == raw {
      let a = bytes[0], b = bytes[1]
      guard a != 0, a != 127, a < 224, !(a == 169 && b == 254) else { return nil }
      kind = LAN.isPrivateIPv4(raw) ? .privateIP : .publicIP
      host = raw
      return
    }
    let name = raw.lowercased()
    let base = name.hasSuffix(".") ? name.dropLast() : name[...]
    let labels = base.split(separator: ".", omittingEmptySubsequences: false)
    guard base.utf8.count <= 253, labels.count >= 2,
          let last = labels.last, last != "localhost",
          last.contains(where: { $0.isLetter }),
          labels.allSatisfy({ label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
              && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
          }),
          !labels.allSatisfy({ $0.allSatisfy(\.isNumber) || ($0.hasPrefix("0x") && $0.dropFirst(2).allSatisfy(\.isHexDigit)) })
    else { return nil }
    kind = .dns
    host = name
  }

  /// Revalidate the concrete address, even for a valid DNS name. Never hand
  /// a name to a second resolver after selecting a private desktop target.
  func routes(_ answers: [String], privateOnly: Bool) -> [String] {
    var result: [String] = []
    for value in kind == .dns ? answers : [host] {
      guard let ip = ServerAddress(value), ip.kind != .dns,
            !privateOnly || ip.kind == .privateIP, !result.contains(ip.host) else { continue }
      result.append(ip.host)
      if result.count == 32 { break }
    }
    return result
  }
}
