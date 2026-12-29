import XCTest
@testable import MonitorCore

final class AlertTests: XCTestCase {
  var tracker = AlertTracker()
  var rules = AlertRules(enabled: true)
  let time = Date(timeIntervalSince1970: 120)

  @discardableResult
  func send(_ sample: AlertTracker.Sample) -> [AlertChange] {
    tracker.observe(sample, rules: rules, at: time)
  }

  func testDisabledByDefaultAndIndividualSwitches() {
    rules = AlertRules()
    for _ in 0...4 { XCTAssertTrue(send(.unreachable).isEmpty) }
    rules.enabled = true
    rules.connection = false
    rules.gpu.enabled = false
    for _ in 0...4 { XCTAssertTrue(send(.unreachable).isEmpty) }
    for _ in 0...4 { XCTAssertTrue(send(.reading(Reading(gpuC: 92))).isEmpty) }
    XCTAssertTrue(tracker.active.isEmpty)
  }

  func testOfflineDebounceSingleTransitionAndRecovery() {
    send(.unreachable)
    send(.unreachable)
    send(.unknown)
    XCTAssertTrue(send(.unreachable).isEmpty)
    XCTAssertTrue(send(.unreachable).isEmpty)
    XCTAssertEqual(send(.unreachable), [.opened(ActiveAlert(metric: .connection, since: time, limit: nil))])
    for _ in 0..<12 { XCTAssertTrue(send(.unreachable).isEmpty) }
    XCTAssertTrue(send(.unknown).isEmpty)
    XCTAssertEqual(send(.reading(Reading(cpu: 0))), [.recovered(.connection)])
    XCTAssertTrue(send(.reading(Reading(cpu: 1))).isEmpty)
    XCTAssertTrue(tracker.active.isEmpty)
  }

  func testSensorsRecoverOnlyAfterTwoCoolReadings() {
    let hot = AlertTracker.Sample.reading(Reading(gpuC: 85))
    let cool = AlertTracker.Sample.reading(Reading(gpuC: 82))
    XCTAssertTrue(send(hot).isEmpty)
    send(.reading(Reading(gpuC: 84)))
    XCTAssertTrue(send(hot).isEmpty)
    XCTAssertEqual(send(hot), [.opened(ActiveAlert(metric: .gpu, since: time, limit: 85, value: 85))])
    XCTAssertTrue(send(hot).isEmpty)
    XCTAssertTrue(send(cool).isEmpty)
    send(.reading(Reading(gpuC: 84)))
    XCTAssertTrue(send(cool).isEmpty)
    XCTAssertEqual(send(cool), [.recovered(.gpu)])
    XCTAssertTrue(send(cool).isEmpty)
  }

  func testMissingDataIsNotRecoveryAndDoesNotReuseStreak() {
    let full = AlertTracker.Sample.reading(Reading(ram: 9, capacity: 10, disk: 93))
    send(full)
    XCTAssertEqual(send(full).count, 2)
    send(.unknown)
    send(.reading(Reading(ram: 8, capacity: 0, disk: .nan)))
    XCTAssertEqual(tracker.active[.memory]?.stale, true)
    XCTAssertEqual(tracker.active[.disk]?.value, 93)
    let ok = AlertTracker.Sample.reading(Reading(ram: 8, capacity: 10, disk: 88))
    send(ok)
    tracker.pause()
    XCTAssertTrue(send(ok).isEmpty)
    XCTAssertEqual(send(ok), [.recovered(.memory), .recovered(.disk)])
    XCTAssertNil(AlertMetric.memory.value(Reading(ram: 20, capacity: 5)))
    XCTAssertNil(AlertMetric.cpu.value(Reading(cpuC: .infinity)))
  }

  func testConnectionRecoveryDoesNotClearMissingSensor() {
    for _ in 0..<2 { send(.reading(Reading(cpuC: 94))) }
    for _ in 0..<3 { send(.unreachable) }
    XCTAssertEqual(tracker.active.count, 2)
    XCTAssertEqual(send(.reading(Reading(cpu: 7))), [.recovered(.connection)])
    XCTAssertEqual(tracker.active[.cpu]?.stale, true)
  }

  func testPerMachineThresholdsAndLegacyKeychainIdentifiers() throws {
    var catalog = MachineCatalog()
    var mac = Machine.macA
    let key = mac.terminalKey
    rules.cpu.limit = 71
    mac.alerts = rules
    try catalog.save(mac)
    try catalog.archive(mac.id)
    catalog = try MachineCatalog.load(catalog.encoded())
    try catalog.restore(mac.id)
    XCTAssertEqual(catalog.machines.last?.alerts?.cpu.limit, 71)
    XCTAssertNil(catalog.machines.first?.alerts)
    XCTAssertEqual(catalog.machines.last?.terminalKey, key)
    XCTAssertNil(Machine.macB.alerts)
    mac.alerts?.memory.limit = 110
    XCTAssertThrowsError(try catalog.save(mac))
    let sample = AlertTracker.Sample.reading(Reading(cpuC: 75))
    send(sample)
    tracker.pause()
    XCTAssertTrue(send(sample).isEmpty)
    XCTAssertEqual(send(sample).count, 1)
  }

  func testUntrustedNamesAreNotFormatStrings() {
    let name = "%@ %d %% model"
    XCTAssertTrue(L("Remover %@ do painel?", name).contains(name))
  }
}
