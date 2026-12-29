import XCTest

@testable import MonitorCore

final class TerminalPlanTests: XCTestCase {
  func testMacRequestsTheAccountLoginShellOnly() throws {
    for mac in [Machine.macA, .macB] {
      let plan = try XCTUnwrap(TerminalPlan(machine: mac, useWSL: false, distribution: nil))
      XCTAssertEqual(plan, .macOS)
      XCTAssertNil(plan.command)
      XCTAssertNil(TerminalPlan(machine: mac, useWSL: true, distribution: "Ubuntu-Test"))
    }
  }

  func testOnlyExplicitlySelectedEnvironmentIsStarted() {
    let win = TerminalPlan(machine: .windows, useWSL: false, distribution: "TestLinux")
    XCTAssertEqual(win?.command, "powershell.exe -NoLogo -NoProfile")
    let linux = TerminalPlan(machine: .windows, useWSL: true, distribution: "Sample-24.04")
    XCTAssertEqual(linux?.command, "wsl.exe -d Sample-24.04")
    XCTAssertNil(TerminalPlan(machine: .windows, useWSL: true, distribution: nil))
  }

  func testInvalidWSLNamesAreRefused() {
    for bad in ["", "two words", "name\n", "abc&cmd", "-x", "--help", "one/other",
                "x\"y", "x|y", "%PATH%", "$(name)", String(repeating: "a", count: 65)] {
      XCTAssertNil(TerminalPlan(machine: .windows, useWSL: true, distribution: bad))
    }
  }

  func testPTYSizeIsBoundedDuringLayoutTransitions() {
    XCTAssertEqual(TerminalSize(80, 24).columns, 80)
    XCTAssertEqual(TerminalSize(0, -1), TerminalSize(1, 1))
    XCTAssertEqual(TerminalSize(.max, .max), TerminalSize(1024, 1024))
  }
}

extension TerminalPlanTests {
  func testImmediateBiometricApprovalIsSingleUse() {
    var approval = TerminalApproval(.windows, saved: "match", at: 50)
    XCTAssertTrue(approval.consume(.windows, connecting: "match", at: 51))
    XCTAssertFalse(approval.consume(.windows, connecting: "match", at: 52))
  }

  func testApprovalDoesNotCoverDifferentProfileOrHostAndExpires() {
    for (machine, profile, time) in [(Machine.macA, "match", 51.0),
      (.windows, "changed", 51), (.windows, "match", 95), (.windows, "match", 49)] {
      var approval = TerminalApproval(.windows, saved: "match", at: 50)
      XCTAssertFalse(approval.consume(machine, connecting: profile, at: time))
      XCTAssertFalse(approval.consume(.windows, connecting: "match", at: 52))
    }
  }
}
