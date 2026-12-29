import XCTest
@testable import MonitorCore

final class UniversalTests: XCTestCase {
  let linux = Machine.new(.linux, title: "Render")
  let now = Date(timeIntervalSince1970: 1_000)

  func testCatalogBeforeCollectorKeepsEveryIdentity() throws {
    let data = Data(#"{"machines":[{"id":"0","platform":"macOS","title":"Mac A","icon":"compact","group":"","favorite":false}],"archived":[]}"#.utf8)
    var catalog = try MachineCatalog.load(data)
    XCTAssertEqual(catalog.machines, [.macA])
    var m = linux
    m.linuxRDP = true
    m.localCollector = true
    try catalog.save(m)
    try catalog.archive(m.id)
    catalog = try MachineCatalog.load(catalog.encoded())
    try catalog.restore(m.id)
    XCTAssertEqual(catalog.machines, [.macA, m])
    XCTAssertNil(catalog.machines.first?.localCollector)
    XCTAssertEqual(catalog.machines.last?.terminalKey, linux.terminalKey)
    XCTAssertNotEqual(linux.monitorAccount, linux.terminalKey)
  }

  func testTuxIsDefaultAndSavedCaseWins() throws {
    XCTAssertEqual(linux.icon, .tux)
    XCTAssertEqual(Machine.Icon.options(for: .linux), [.compact, .mini, .tower, .tux])
    XCTAssertFalse(Machine.Icon.options(for: .windows).contains(.tux))
    XCTAssertFalse(Machine.Icon.options(for: .macOS).contains(.tux))
    var catalog = MachineCatalog()
    var custom = linux
    try catalog.save(custom)
    XCTAssertEqual(try MachineCatalog.load(catalog.encoded()).machines.last?.icon, .tux)
    custom.icon = .tower
    try catalog.save(custom)
    XCTAssertEqual(try MachineCatalog.load(catalog.encoded()).machines.last?.icon, .tower)
  }

  func testLinuxPlansAndAuthenticationTypes() throws {
    let address = [10, 0, 0, 11].map(String.init).joined(separator: ".")
    XCTAssertNil(TerminalPlan(machine: linux, useWSL: true, distribution: "Test"))
    XCTAssertEqual(TerminalPlan(machine: linux, useWSL: false, distribution: nil), .linux(.login))
    XCTAssertNil(TerminalPlan.linux(.login).command)
    XCTAssertEqual(TerminalPlan.linux(.bash).command, "exec bash -l")
    XCTAssertEqual(TerminalPlan.linux(.zsh).command, "exec zsh -l")
    let endpoint = try XCTUnwrap(DesktopEndpoint(linux, address: address, port: "5900", user: "unused"))
    XCTAssertEqual(endpoint.kind, .vnc)
    XCTAssertEqual(endpoint.user, "")
    var other = linux
    other.linuxRDP = true
    XCTAssertEqual(DesktopProtocol(other), .rdp)
    XCTAssertNil(DesktopEndpoint(other, address: address, port: "3389", user: ""))
    XCTAssertNil(DesktopEndpoint(.macA, address: address, port: "5900", user: ""))
  }

  func testAMDAndNetwork() throws {
    let sample = try Decode.linux("""
      CPU 31.4
      DISK 78
      MEM 16777216 4194304
      TEMP 51000
      NET en0: 2000000 3000000
      AMD gpu_busy_percent 62
      AMD power1_average 104000000
      AMD power1_input 156000000
      AMD temp1_input 67000
      AMD fan1_input 1400
      AMD mem_info_vram_used 8589934592
      AMD mem_info_vram_total 17179869184
      """)
    XCTAssertEqual(sample.cpu, 31.4)
    XCTAssertEqual(sample.ram, 12)
    XCTAssertEqual(sample.capacity, 16)
    XCTAssertEqual(sample.disk, 78)
    XCTAssertEqual(sample.cpuC, 51)
    XCTAssertEqual(sample.gpu, 62)
    XCTAssertEqual(sample.gpuC, 67)
    XCTAssertEqual(sample.gpuW, 104)
    XCTAssertEqual(sample.fans, [1400])
    XCTAssertEqual(sample.vram, 8)
    XCTAssertEqual(sample.vramMax, 16)
    let next = try Decode.linux("CPU 27\nNET en0: 4000000 9000000")
    let rates = Reading.rates(next, after: sample, seconds: 2)
    XCTAssertEqual(rates.0, 1)
    XCTAssertEqual(rates.1, 3)
  }

  func testNVIDIAAndMissingHardware() throws {
    let sample = try Decode.linux("CPU 21\nNVIDIA 62, 71, 145.5, [N/A], 4096, 8192")
    XCTAssertEqual(sample.sensor, "nvidia-smi")
    XCTAssertEqual(sample.vramMax, 8)
    XCTAssertEqual(sample.gpuW, 145.5)
    XCTAssertNil(sample.fanPercent)
    XCTAssertNil(try Decode.linux("CPU 0\nAMD gpu_busy_percent 101").gpu)
    XCTAssertThrowsError(try Decode.linux("CPU -1\nMEM 1 3\nDISK 105\nTEMP nan"))
  }

  func testOptionalPayloadIsolation() throws {
    XCTAssertNil(CollectorSample(Data("{}".utf8)))
    XCTAssertNil(CollectorSample(Data(#"{"version":2,"uptime":20}"#.utf8)))
    let sample = try XCTUnwrap(CollectorSample(Data(#"{"version":1,"uptime":42,"containers":[{"name":"worker","cpu":240.3,"memory":"4GiB"},{"name":"bad","cpu":-1}],"ollama":{"models":[{"name":"unit"}]},"omlx":{},"lmStudio":[{"name":"unit","context":8192}]}"#.utf8)))
    XCTAssertEqual(sample.containers?.count, 1)
    XCTAssertEqual(sample.containers?.first?.cpu, 240.3)
    XCTAssertNil(sample.payloads[.omlx])
    var host = HostViewState(machine: linux)
    host.collector.update(sample, at: now)
    host.record(sample.payloads[.ollama], for: .ollama, at: now)
    let list = ModelInstance.list([host])
    XCTAssertEqual(list.count, 2)
    XCTAssertEqual(list.first(where: { $0.service == .lmStudio })?.model.context, 8192)
    XCTAssertEqual(ModelOverview([host]).online, 2)
    XCTAssertNil(ModelOverview([host]).rate)
    XCTAssertTrue(CollectorSample.command(windows: false, models: false).hasSuffix(" --docker-only"))
    XCTAssertFalse(CollectorSample.command(windows: true, models: true).contains("--docker-only"))
  }

  func testRatePerModelResetsAndStaleSamples() {
    var host = HostViewState(machine: linux)
    func update(_ seconds: Int, _ first: Int, _ second: Int) {
      let data = Data("""
      {"version":1,"uptime":\(seconds),"vllm":[{"name":"alpha","total":\(first)},{"name":"beta","total":\(second)}]}
      """.utf8)
      host.collector.update(CollectorSample(data), at: now.addingTimeInterval(Double(seconds)))
    }
    update(5, 80, 50)
    XCTAssertNil(ModelOverview([host]).rate)
    update(10, 180, 80)
    XCTAssertEqual(ModelOverview([host]).rate, 26)
    let traces = ModelTrace.visible([host], minutes: 5, at: now.addingTimeInterval(11))
    XCTAssertEqual(traces.map(\.current), [20, 6])
    host.recordModels([ModelRow(name: "alpha", state: "Gerando", tokens: 7)], at: now)
    XCTAssertEqual(ModelOverview([host]).rate, 33)
    XCTAssertEqual(ModelInstance.list([host]).count, 3)
    update(15, 10, 0)
    XCTAssertNil(host.collector.rate)
    update(55, 410, 10)
    XCTAssertNil(host.collector.rate)
    host.markUnavailable("Offline", at: now.addingTimeInterval(60))
    XCTAssertTrue(ModelInstance.list([host]).isEmpty)
    update(65, 500, 30)
    XCTAssertNil(host.collector.rate)
  }
}
