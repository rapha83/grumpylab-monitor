import XCTest
@testable import MonitorCore

final class MachineTests: XCTestCase {
  func testOriginalAccountsSurviveReorderRenameArchiveAndRelaunch() throws {
    var catalog = try MachineCatalog.load(nil)
    for (index, m) in catalog.machines.enumerated() {
      XCTAssertEqual(m.monitorAccount, "machine.\(index)")
      XCTAssertEqual(m.terminalAccount, "terminal.profile.v1.\(index)")
      XCTAssertEqual(m.terminalKey, "terminal.identity.v1.\(index)")
      XCTAssertEqual(m.desktopAccount, "desktop.profile.\(index)")
      XCTAssertEqual(m.certificateAccount, "desktop.certificate.\(index)")
    }
    try catalog.move(from: 2, to: 0)
    var pc = catalog.machines[0]
    pc.title = "Workstation"
    pc.icon = .mini
    pc.favorite = true
    pc.group = "Build"
    try catalog.save(pc)
    try catalog.archive("1")
    try catalog.save(.new(.macOS, title: "Laptop"))
    var restored = try MachineCatalog.load(catalog.encoded())
    try restored.restore("1")
    XCTAssertEqual(restored.machines.first?.terminalKey, "terminal.identity.v1.2")
    XCTAssertEqual(restored.machines.last?.monitorAccount, "machine.1")
    XCTAssertEqual(restored.machines.filter(MachineCatalog.Filter.favorites.includes), [pc])
    XCTAssertEqual(restored.machines.filter(MachineCatalog.Filter.group("Build").includes), [pc])
    XCTAssertEqual(DesktopProtocol(pc), .rdp)
  }

  func testNewHostsHaveIndependentAccess() throws {
    var catalog = MachineCatalog()
    for n in 0..<9 {
      let win = n.isMultiple(of: 2)
      let m = Machine.new(win ? .windows : .macOS, title: "Host \(n)")
      try catalog.save(m)
      XCTAssertEqual(DesktopProtocol(m), win ? .rdp : .screenSharing)
      XCTAssertEqual(TerminalPlan(machine: m, useWSL: true, distribution: "Example") != nil, win)
    }
    let accounts = catalog.machines.flatMap { [$0.monitorAccount,$0.terminalAccount,$0.terminalKey,$0.desktopAccount,$0.certificateAccount] }
    XCTAssertEqual(Set(accounts).count, 60)
    XCTAssertEqual(try MachineCatalog.load(catalog.encoded()), catalog)
  }

  func testInvalidRecordsNeverReplaceExistingMachines() throws {
    var catalog = MachineCatalog()
    XCTAssertThrowsError(try MachineCatalog.load(Data([0])))
    XCTAssertThrowsError(try catalog.save(.new(.macOS, title: "mac a")))
    XCTAssertThrowsError(try catalog.save(.new(.windows, title: "")))
    XCTAssertThrowsError(try catalog.save(Machine(id:"0", platform:.windows, title:"Other", icon:.tower)))
    XCTAssertThrowsError(try MachineCatalog([.macA,.macA]).encoded())
    XCTAssertEqual(catalog, MachineCatalog())
    try catalog.archive("0")
    try catalog.archive("2")
    XCTAssertThrowsError(try catalog.archive("1"))
    XCTAssertEqual(catalog.machines, [.macB])
  }

  func testSameModelAcrossEightHostsKeepsEveryTrace() {
    let now = Date()
    let hosts = (1...8).map { i in
      var state = HostViewState(machine: .new(.macOS, title: "Worker \(i)"))
      state.recordModels([ModelRow(name: "Example", state: "Gerando", tokens: Double(i))], at: now)
      return state
    }
    XCTAssertEqual(ModelOverview(hosts).rate, 36)
    XCTAssertEqual(ModelInstance.list(hosts).count, 8)
    let lines = ModelTrace.visible(hosts, minutes: 5, at: now)
    XCTAssertEqual(Set(lines.map(\.title)).count, 8)
    for line in lines {
      XCTAssertEqual(line.current, hosts.first { $0.machine.id == line.machine.id }?.tokens.points.last?.value)
    }
  }
}
