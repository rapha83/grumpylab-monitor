import XCTest
@testable import MonitorCore

final class TerminalPasswordTests: XCTestCase {
  func testMatchingConfirmationAndMinimumLength() {
    XCTAssertThrowsError(try TerminalPassword(new: "short", confirmation: "short"))
    XCTAssertThrowsError(try TerminalPassword(new: "        ", confirmation: "        "))
    XCTAssertThrowsError(try TerminalPassword(new: "test-only-a", confirmation: "test-only-b"))
  }

  func testVerifierIsSaltedAndDoesNotStoreThePassword() throws {
    let value = UUID().uuidString + "ç"
    var first = try TerminalPassword(new: value, confirmation: value)
    let second = try TerminalPassword(new: value, confirmation: value)
    let encoded = try JSONEncoder().encode(first)
    XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains(value))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    XCTAssertNotEqual(try encoder.encode(first), try encoder.encode(second))
    XCTAssertNoThrow(try first.verify(value.decomposedStringWithCanonicalMapping, at: Date()))
  }

  func testDelaySurvivesReloadAndCorrectEntryClearsTheCounter() throws {
    let start = Date()
    let value = UUID().uuidString
    var record = try TerminalPassword(new: value, confirmation: value)
    for index in 1...5 {
      XCTAssertThrowsError(try record.verify("wrong", at: start)) { error in
        XCTAssertEqual(error as? PasswordIssue, index == 5 ? .locked(30) : .incorrect)
      }
    }
    var restored = try JSONDecoder().decode(TerminalPassword.self, from: JSONEncoder().encode(record))
    XCTAssertThrowsError(try restored.verify(value, at: start.addingTimeInterval(12))) {
      XCTAssertEqual($0 as? PasswordIssue, .locked(18))
    }
    XCTAssertNoThrow(try restored.verify(value, at: start.addingTimeInterval(31)))
    XCTAssertThrowsError(try restored.verify("wrong", at: start.addingTimeInterval(32))) {
      XCTAssertEqual($0 as? PasswordIssue, .incorrect)
    }
  }
}

extension TerminalPasswordTests {
  func testMigrationAndBiometricLink() throws {
    let value = UUID().uuidString
    var initial = try TerminalPassword(new: value, confirmation: value)
    let legacy = try JSONEncoder().encode(initial)
    XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("biometricID"))
    initial = try JSONDecoder().decode(TerminalPassword.self, from: legacy)
    XCTAssertNil(initial.biometricID)
    try initial.verify(value, at: Date())
    let marker = UUID()
    initial.biometricID = marker
    let loaded = try JSONDecoder().decode(TerminalPassword.self, from: JSONEncoder().encode(initial))
    XCTAssertEqual(loaded.biometricID, marker)
    let changed = try TerminalPassword(new: value, confirmation: value)
    XCTAssertNil(changed.biometricID)
  }
}
