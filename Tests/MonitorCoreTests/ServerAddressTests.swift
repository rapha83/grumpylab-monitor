import XCTest
@testable import MonitorCore

final class ServerAddressTests: XCTestCase {
  func testCloudAndLocalHosts() {
    XCTAssertEqual(ServerAddress("Render-1.Example.Org.")?.host, "render-1.example.org.")
    XCTAssertEqual(ServerAddress("node.local")?.kind, .dns)
    XCTAssertEqual(ServerAddress("203.0.113.24")?.kind, .publicIP)
    XCTAssertEqual(ServerAddress("[2001:DB8::0010]")?.host, "2001:db8::10")
    XCTAssertEqual(ServerAddress("2001:db8::10")?.kind, .publicIP)
    XCTAssertEqual(ServerAddress("64:ff9b::cb00:710a")?.kind, .publicIP)
    XCTAssertNil(ServerAddress("64:ff9b::7f00:1"))
    XCTAssertEqual(ServerAddress("fd01::42")?.kind, .privateIP)
    XCTAssertEqual(ServerAddress("100.64.0.2")?.kind, .publicIP)
    XCTAssertEqual(ServerAddress("100.127.255.254")?.kind, .publicIP)
    XCTAssertEqual(ServerAddress("100.128.0.2")?.kind, .publicIP)
    XCTAssertEqual(ServerAddress("100.63.0.2")?.kind, .publicIP)
  }

  func testDesktopPinStaysBoundToProfile() throws {
    let profile = try XCTUnwrap(DesktopEndpoint(.windows, address: "Desk.Example.Org", port: "3389", user: "test", allowDNS: true))
    let pin = DesktopCertificate(address: "desk.example.org", port: 3389, sha256: String(repeating: "ca", count: 32))
    let route = try XCTUnwrap(DesktopEndpoint(.windows, address: "[fd05::2]", port: "3389", user: "test"))
    XCTAssertEqual(route.address, "fd05::2")
    XCTAssertTrue(pin.matches(profile))
    XCTAssertFalse(pin.matches(route))
    for invalid in ["2001:db8::5", "203.0.113.14", "127.0.0.1"] {
      XCTAssertNil(DesktopEndpoint(.windows, address: invalid, port: "3389", user: "test", allowDNS: true))
    }
  }

  func testMalformedHosts() {
    for value in ["", "a", "localhost", "a.localhost.", "ssh://server.test", "demo.test:22", "x@demo.test",
                  "[fd00::1]:22", "[demo.test]", "demo.test/path", "demo.test\n", "x. test", "a\u{0}.b",
                  "a..b", ".demo.test", "a.test..", "name-.test", "-name.test", "a_b.local",
                  "0x7f.0x01", "127.1", "1234", "00.0.0.0", "257.0.0.1", "1.2.3.4.",
                  "0.0.0.0", "127.1.2.3", "169.254.169.254", "224.0.0.1", "255.255.255.255",
                  "::", "::1", "::ffff:127.0.0.1", "fe80::1", "fe80::1%en1", "ff02::1",
                  "abc\u{202e}.test", String(repeating: "s", count: 64) + ".test"] {
      XCTAssertNil(ServerAddress(value), value)
    }
  }

  func testRecheckAllAnswersAndKeepSystemOrder() throws {
    let server = try XCTUnwrap(ServerAddress("node.example.org"))
    let answers = ["127.0.0.1", "2001:db8::5", "fd22::1", "fd22:0:0::1", "100.65.0.8",
                   "::1", "alias.test", "203.0.113.17", "169.254.0.7"]
    XCTAssertEqual(server.routes(answers, privateOnly: false), ["2001:db8::5","fd22::1","100.65.0.8","203.0.113.17"])
    XCTAssertEqual(server.routes(answers, privateOnly: true), ["fd22::1"])
    XCTAssertEqual(server.routes(["203.0.113.17"], privateOnly: true), [])
    XCTAssertEqual(ServerAddress("203.0.113.5")?.routes(answers, privateOnly: true), [])
    XCTAssertEqual(ServerAddress("fd22::5")?.routes(answers, privateOnly: true), ["fd22::5"])
  }
}
