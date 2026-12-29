import XCTest
@testable import MonitorCore

final class PairingTests: XCTestCase {
  let now = Date(timeIntervalSince1970: 1000)
  func offer(_ changes: [String: Any] = [:]) throws -> PairOffer {
    let blob = Data([0,0,0,11] + Array("ssh-ed25519".utf8) + [0,0,0,32] + Array(repeating: UInt8(42), count: 32))
    let base: [String: Any] = ["v": 1, "name": "Render", "platform": "linux", "address": "10.0.0.4",
      "port": 22940, "host": blob.base64EncodedString(), "extras": true,
      "id": String(repeating: "b", count: 32), "expires": 1180]
    let data = try JSONSerialization.data(withJSONObject: base.merging(changes) { _, new in new })
    return try PairOffer.parse("GLPAIR:" + String(decoding: data, as: UTF8.self), now: now)
  }

  func testDeviceOnlyAddsNewID() throws {
    var catalog = MachineCatalog()
    let original = catalog.machines
    let m = try offer().newMachine(in: catalog)
    XCTAssertEqual(m.icon, .tux)
    XCTAssertEqual(m.localCollector, true)
    try catalog.save(m)
    XCTAssertEqual(Array(catalog.machines.dropLast()), original)
    XCTAssertThrowsError(try offer().newMachine(in: catalog))
    try catalog.archive(m.id)
    XCTAssertThrowsError(try offer().newMachine(in: catalog))
    XCTAssertEqual(try MachineCatalog.load(catalog.encoded()), catalog)
  }

  func testScopeAndIdentity() throws {
    for bad: [String: Any] in [
      ["port": 22], ["port": 65536], ["address": "127.0.0.1"], ["address": "203.0.113.9"],
      ["address": "example.org"], ["host": "invalid"], ["id": "bad"], ["v": 2], ["platform": "other"],
      ["user": "root"], ["token": "invalid"], ["name": "a\u{202e}b"], ["name": " "], ["name": "foo\nbar"]
    ] { XCTAssertThrowsError(try offer(bad)) }
    XCTAssertThrowsError(try PairOffer.parse("https://example.org"))
    XCTAssertThrowsError(try PairOffer.parse("GLPAIR:" + String(repeating: "a", count: 1024)))
  }

  func testPrivateV6Only() throws {
    for ip in ["fd42::2", "fc00::5"] {
      XCTAssertEqual(try offer(["address": ip]).address, ip)
    }
    for invalid in ["100.64.0.2", "2001:db8::3", "fd42::1%en0", "fd42::beef/64", "ff02::1", "node.local", "::1"] {
      XCTAssertThrowsError(try offer(["address": invalid]), invalid)
    }
  }

  func testValidity() throws {
    XCTAssertThrowsError(try offer(["expires": 1000]))
    XCTAssertThrowsError(try offer(["expires": 1220]))
    let qr = try offer()
    XCTAssertThrowsError(try qr.checkTime(now.addingTimeInterval(180)))
    XCTAssertNoThrow(try qr.checkTime(now.addingTimeInterval(179)))
  }
}
