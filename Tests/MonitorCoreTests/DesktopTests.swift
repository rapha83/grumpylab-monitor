import XCTest
@testable import MonitorCore

final class DesktopTests: XCTestCase {
  func testContiguousCopyForLargeUpdatesOnly() {
    var dirty = DesktopDamage(width: 1024, height: 768)
    XCTAssertFalse(dirty.prefersFullFrame)
    dirty.mark(x: 0, y: 0, width: 512, height: 512)
    XCTAssertFalse(dirty.prefersFullFrame)
    dirty.mark(x: 0, y: 512, width: 256, height: 256)
    XCTAssertTrue(dirty.prefersFullFrame)
    var edge = DesktopDamage(width: 257, height: 257)
    edge.mark(x: 256, y: 0, width: 1, height: 257)
    XCTAssertFalse(edge.prefersFullFrame)
  }

  func testTrackpadZoomAndEdges() {
    var cursor = DesktopCursor()
    let size = CGSize(width: 1300, height: 820)
    cursor.place(CGPoint(x: 510, y: 540), in: size)
    cursor.move(CGPoint(x: 20, y: -12), zoom: 0.5, in: size)
    XCTAssertEqual(cursor.point, CGPoint(x: 550, y: 516))
    for _ in 0..<4 { cursor.move(CGPoint(x: 1, y: 0), zoom: 4, in: size) }
    XCTAssertEqual(cursor.point.x, 551)
    cursor.move(CGPoint(x: -3000, y: 2000), zoom: 1, in: size)
    XCTAssertEqual(cursor.point, CGPoint(x: 0, y: 819))
  }

  func testHoverRequiresControlAndNeverClicks() {
    var gate = DesktopControl()
    gate.received(CGSize(width: 1920, height: 1080))
    XCTAssertNil(gate.pointer(.move, at: .zero))
    gate.enable()
    guard case .pointer(.move, 12, 9) = gate.pointer(.move, at: CGPoint(x: 12.5, y: 9)) else { return XCTFail() }
    XCTAssertEqual(DesktopPointer.move.rawValue, 5)
    gate.suspend()
    XCTAssertNil(gate.pointer(.move, at: .zero))
  }

  func testDragReleasesOnceAfterSuspension() {
    var drag = DesktopDrag()
    var gate = DesktopControl()
    gate.received(CGSize(width: 1280, height: 720))
    XCTAssertNil(drag.begin(gate, at: .zero))
    gate.enable()
    guard case .pointer(.leftDown, 12, 9) = drag.begin(gate, at: CGPoint(x: 12, y: 9)) else { return XCTFail() }
    XCTAssertNil(drag.begin(gate, at: .zero))
    guard case .pointer(.move, 80, 99) = drag.move(gate, to: CGPoint(x: 80, y: 99)) else { return XCTFail() }
    gate.suspend()
    XCTAssertNil(drag.move(gate, to: .zero))
    guard case .pointer(.leftUp, 80, 99) = drag.finish() else { return XCTFail() }
    XCTAssertNil(drag.finish())
    XCTAssertFalse(drag.active)
    XCTAssertEqual(DesktopPointer.leftDown.rawValue, 6)
    XCTAssertEqual(DesktopPointer.leftUp.rawValue, 7)
  }

  func testDragKeepsLastValidPosition() {
    var gate = DesktopControl()
    var drag = DesktopDrag()
    gate.received(CGSize(width: 10, height: 10))
    gate.enable()
    XCTAssertNil(drag.move(gate, to: .zero))
    XCTAssertNotNil(drag.begin(gate, at: CGPoint(x: 4, y: 6)))
    XCTAssertNil(drag.move(gate, to: CGPoint(x: 10, y: 11)))
    gate.received(CGSize(width: 100, height: 100))
    guard case .pointer(.leftUp, 4, 6) = drag.finish() else { return XCTFail() }
  }

  private let address = [10, 0, 0, 11].map(String.init).joined(separator: ".")

  func testServiceFollowsMachineAndLoginIsSeparated() throws {
    XCTAssertEqual(DesktopProtocol(.macB).port, 5900)
    XCTAssertEqual(DesktopProtocol(.macA), .screenSharing)
    XCTAssertEqual(DesktopProtocol(.windows).port, 3389)
    let windows = try XCTUnwrap(DesktopEndpoint(.windows, address: address, port: "3389", user: "LAB\\tester"))
    XCTAssertEqual(windows.account.domain, "LAB")
    XCTAssertEqual(windows.account.name, "tester")
    let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(windows)) as? [String: Any])
    XCTAssertEqual(Set(keys.keys), ["kind", "address", "port", "user"])
  }

  func testRejectsUnsafeOrAmbiguousDestinations() {
    for host in ["example.org", "127.0.0.1", "8.8.8.8", "::1", address + "/path"] {
      XCTAssertNil(DesktopEndpoint(.macA, address: host, port: "5900", user: "fixture"))
    }
    for port in ["0", "-1", "65536", ""] {
      XCTAssertNil(DesktopEndpoint(.macB, address: address, port: port, user: "fixture"))
    }
    for name in ["", " ", "bad\nname", "a\\b\\c", "a\\", "\\b"] {
      XCTAssertNil(DesktopEndpoint(.windows, address: address, port: "3389", user: name))
    }
  }

  func testCertificateRequiresSameRDPHostPortAndFullDigest() throws {
    let target = try XCTUnwrap(DesktopEndpoint(.windows, address: address, port: "3389", user: "test"))
    let digest = String(repeating: "a0", count: 32)
    XCTAssertTrue(DesktopCertificate(address: address, port: 3389, sha256: digest).matches(target))
    XCTAssertFalse(DesktopCertificate(address: address, port: 3390, sha256: digest).matches(target))
    XCTAssertFalse(DesktopCertificate(address: address + "1", port: 3389, sha256: digest).matches(target))
    for hash in ["", "xx", String(repeating: "z", count: 64)] {
      XCTAssertFalse(DesktopCertificate(address: address, port: 3389, sha256: hash).matches(target))
    }
    let mac = try XCTUnwrap(DesktopEndpoint(.macB, address: address, port: "3389", user: "test"))
    XCTAssertFalse(DesktopCertificate(address: address, port: 3389, sha256: digest).matches(mac))
  }

  func testReadOnlyByDefaultAndOnResizeOrResign() {
    var control = DesktopControl()
    control.enable()
    XCTAssertFalse(control.enabled)
    control.received(CGSize(width: 320, height: 200))
    XCTAssertNil(control.pointer(.click, at: .zero))
    control.enable()
    XCTAssertNotNil(control.pointer(.secondary, at: CGPoint(x: 319.9, y: 199.9)))
    XCTAssertNil(control.pointer(.click, at: CGPoint(x: -1, y: 20)))
    XCTAssertNil(control.pointer(.click, at: CGPoint(x: 320, y: 20)))
    control.received(CGSize(width: 320, height: 200))
    XCTAssertTrue(control.enabled)
    control.received(CGSize(width: 800, height: 600))
    XCTAssertFalse(control.enabled)
    control.enable()
    control.suspend()
    XCTAssertNil(control.pointer(.wheelUp, at: .zero))
  }
}

extension DesktopTests {
  func testOverlappingAndSeparatedDamageSurviveCoalescing() {
    var d = DesktopDamage(width: 1920, height: 1080)
    d.mark(x: 0, y: 0, width: 32, height: 32)
    d.mark(x: 5, y: 5, width: 10, height: 20)
    d.mark(x: 1919, y: 1079, width: 128, height: 90)
    XCTAssertEqual(d.tiles, [0, 39])
    XCTAssertEqual(d.rect(39), CGRect(x: 1792, y: 1024, width: 128, height: 56))
    d.mark(x: 255, y: 255, width: 2, height: 2)
    XCTAssertEqual(d.tiles, [0, 1, 8, 9, 39])
  }

  func testFullDesktopCoverageAndInvalidDamage() {
    var d = DesktopDamage(width: 3840, height: 2160)
    d.mark(x: 3840, y: 0, width: 1, height: 1)
    d.mark(x: 4, y: 0, width: 0, height: 8)
    XCTAssertTrue(d.tiles.isEmpty)
    d.mark(x: 0, y: 0, width: 3840, height: 2160)
    XCTAssertEqual(d.tiles.reduce(0) { $0 + Int(d.rect($1).width * d.rect($1).height) }, 3840 * 2160)
  }
}
