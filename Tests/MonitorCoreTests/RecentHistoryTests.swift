import XCTest
@testable import MonitorCore

final class RecentHistoryTests: XCTestCase {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let model = ModelID(service: .omlx, name: "alpha")

  func testDayOfThreeMachinesRoundTrip() throws {
    var h = RecentHistory()
    for i in 0..<1500 {
      let time = now.addingTimeInterval(-Double((1500 - i) * 60))
      for id in 0..<3 {
        var r = Reading()
        let value = Double(i % 97) + Double(id)
        r.cpu = value
        r.gpu = value / 2
        r.ram = value
        r.capacity = 100
        r.disk = value
        r.gpuC = value
        r.cpuC = value
        r.gpuW = value * 2
        r.systemW = value * 3
        h.sample(String(id), at: time, row: r, rx: value / 3, tx: value / 7)
        h.record(String(id), at: time) {
          var gen = Generation(tokens: value * 60, estimated: true, generating: 60)
          gen.speed.add(value)
          $0.models[model] = gen
        }
      }
    }
    let bytes = try XCTUnwrap(h.encoded(at: now))
    print("24h sample cache bytes", bytes.count)
    XCTAssertLessThanOrEqual(bytes.count, 4_000_000)
    let copy = RecentHistory.restored(bytes, at: now, hours: 24)
    XCTAssertEqual(copy.blocks.count, 288)
    let host = copy.summary("0", minutes: 1440, end: now)
    XCTAssertEqual(host[.cpu].count, 1440)
    XCTAssertEqual(host[.cpu].low, 0)
    XCTAssertEqual(host[.cpu].high, 96)
    XCTAssertEqual(host[.gpu].mean, host[.cpu].mean.map { $0 / 2 })
    XCTAssertEqual(host.models[model]?.generating, 86400)
    XCTAssertEqual(copy.traces([HostViewState(machine: .macA)], minutes: 1440, at: now).first?.history.points.count, 288)
    let small = try XCTUnwrap(h.encoded(at: now, limit: 25000))
    XCTAssertLessThanOrEqual(small.count, 25000)
    let short = RecentHistory.restored(small, at: now, hours: 24)
    XCTAssertEqual(short.blocks.last?.start, copy.blocks.last?.start)
    XCTAssertLessThan(short.blocks.count, copy.blocks.count)
    XCTAssertEqual(RecentHistory.restored(bytes, at: now, hours: 1).blocks.count, 12)
    XCTAssertEqual(RecentHistory.restored(bytes, at: now, hours: 6).blocks.count, 72)
    XCTAssertTrue(RecentHistory.restored(bytes, at: now.addingTimeInterval(86400), hours: 24).blocks.isEmpty)
  }

  func testOffAndInvalidFiles() throws {
    var h = RecentHistory()
    h.sample("0", at: now, row: Reading(cpu: 35))
    let bytes = try XCTUnwrap(h.encoded(at: now))
    h.trim(at: now, hours: 0)
    XCTAssertNil(try h.encoded(at: now))
    XCTAssertTrue(RecentHistory.restored(bytes, at: now, hours: 0).blocks.isEmpty)
    XCTAssertTrue(RecentHistory.restored(Data([1,2,3]), at: now, hours: 24).blocks.isEmpty)
    XCTAssertTrue(RecentHistory.restored(bytes, at: now.addingTimeInterval(-20), hours: 24).blocks.isEmpty)
  }

  func testPartialMinuteNeverAddsAnExtraMinuteOfGeneration() {
    var history = RecentHistory()
    let end = now.addingTimeInterval(18)
    for index in 0..<400 {
      let date = end.addingTimeInterval(Double(index - 400))
      history.record("0", at: date) {
        $0.models[model, default: Generation()].generating += 1
      }
    }
    let value = history.summary("0", minutes: 5, end: end).models[model]?.generating ?? 0
    XCTAssertTrue((295...300).contains(value))
  }

  func testAvailabilityAndGaps() {
    var history = RecentHistory()
    history.sample("0", at: now, row: Reading(cpu: 70), connected: true)
    history.sample("0", at: now, row: nil, outage: true)
    history.pause()
    let end = now.addingTimeInterval(120)
    history.sample("0", at: end, row: Reading(cpu: 40), connected: true)
    let summary = history.summary("0", minutes: 5, end: end)
    XCTAssertEqual(summary.outages, 1)
    XCTAssertEqual(summary.available, 200.0 / 3)
    XCTAssertEqual(summary[.cpu].mean, 55)
    XCTAssertNil(summary[.gpu].mean)
    XCTAssertEqual(summary.connected, end)
    let points = history.series("0", minutes: 5, end: end) { $0[.cpu].mean }.points
    XCTAssertEqual(points.map(\.value), [70, nil, 40])
    var raw = History()
    raw.append(42, at: end)
    let merged = history.series("0", minutes: 5, end: end, live: raw) { $0[.cpu].mean }
    XCTAssertEqual(merged.points.compactMap(\.value), [70, 42])
  }

  func testRestoredAlertRecoveryAndChangedThreshold() throws {
    var h = RecentHistory()
    let alert = ActiveAlert(metric: .gpu, since: now, limit: 85, value: 89)
    h.incident(PastIncident(machine: "1", time: now, change: .opened(alert)))
    let cache = RecentHistory.restored(try h.encoded(at: now), at: now, hours: 6)
    var tracker = AlertTracker()
    var rules = AlertRules(enabled: true)
    let change = try XCTUnwrap(cache.incidents.first?.change)
    tracker.restore(change, rules: rules)
    XCTAssertTrue(tracker.active[.gpu]?.stale == true)
    XCTAssertTrue(tracker.observe(.reading(Reading(gpuC: 78)), rules: rules, at: now).isEmpty)
    XCTAssertEqual(tracker.observe(.reading(Reading(gpuC: 78)), rules: rules, at: now), [.recovered(.gpu)])
    rules.gpu.limit = 80
    tracker.restore(change, rules: rules)
    XCTAssertTrue(tracker.active.isEmpty)
    for _ in 0..<300 { h.incident(PastIncident(machine: "1", time: now, change: .recovered(.gpu))) }
    XCTAssertEqual(h.incidents.count, 256)
    h.trim(at: now.addingTimeInterval(3700), hours: 1)
    XCTAssertTrue(h.incidents.isEmpty)
  }

  func testGenerationAndEnergyRequireConsecutiveSamples() {
    var tracker = GenerationTracker()
    var host = HostViewState(machine: .macA)
    host.update(Reading(gpuW: 36), at: now)
    let active = ModelRow(name: "alpha", state: "Gerando", tokens: 22)
    host.recordModels([active], at: now)
    XCTAssertNil(tracker.measure(host, service: .omlx, at: now)[model]?.tokens)
    let gen = tracker.measure(host, service: .omlx, at: now.addingTimeInterval(5))[model]
    XCTAssertEqual(gen?.tokens, 110)
    XCTAssertEqual(gen?.estimated, true)
    XCTAssertEqual(gen?.wattHours, 0.05)
    host.recordModels([active, ModelRow(name: "beta", state: "Gerando", tokens: 10)], at: now)
    let shared = tracker.measure(host, service: .omlx, at: now.addingTimeInterval(9))[model]
    XCTAssertTrue(shared?.partialEnergy == true)
    XCTAssertNil(shared?.wattHours)
    XCTAssertNil(tracker.measure(host, service: .omlx, at: now.addingTimeInterval(45))[model]?.tokens)
  }

  func testOllamaOnlyCountsNewCompletions() {
    var tracker = GenerationTracker()
    var host = HostViewState(machine: .macA)
    host.recordOllama([ModelRow(name: "alpha", state: "Carregado")], at: now)
    host.applyTimings(TimingBatch("GL-LOG/1 1 100"), at: now)
    let batch = TimingBatch("GL-LOG/1 1 200\nGL-RATE/1 150 1 2 F 42 7")
    let id = ModelID(service: .ollama, name: "alpha")
    host.applyTimings(batch, at: now)
    let result = tracker.measure(host, service: .ollama, at: now)[id]
    XCTAssertEqual(result?.tokens, 42)
    XCTAssertEqual(result?.estimated, false)
    host.applyTimings(batch, at: now)
    XCTAssertNil(tracker.measure(host, service: .ollama, at: now)[id]?.tokens)
  }

  func testVLLMCounterResetAndSeparateClocks() {
    var host = HostViewState(machine: .macA)
    var tracker = GenerationTracker()
    let id = ModelID(service: .vllm, name: "alpha")
    for (i, count) in [80, 100, 1].enumerated() {
      let data = Data("""
      {"version":1,"uptime":\(i+1),"vllm":[{"name":"alpha","total":\(count)}]}
      """.utf8)
      let time = now.addingTimeInterval(Double(i))
      host.collector.update(CollectorSample(data), at: time)
      XCTAssertEqual(tracker.measure(host, service: .vllm, at: time)[id]?.tokens, i == 1 ? 20 : nil)
      XCTAssertTrue(tracker.measure(host, service: .omlx, at: time).isEmpty)
    }
  }

  func testAdaptiveCadenceAndProcesses() throws {
    var cadence = SampleCadence()
    var host = HostViewState(machine: .macA)
    host.update(Reading(cpu: 4), at: now)
    XCTAssertEqual((0..<5).map { _ in cadence.delay(host) }, [5,5,5,10,10])
    host.update(Reading(cpu: 80), at: now)
    XCTAssertEqual(cadence.delay(host), 5)
    let data = Data("""
    {"version":1,"uptime":20,"bootSeconds":300,"processes":[
      {"name":"ollama","cpu":110,"gpu":15,"memory":1024},{"name":"a/b","gpu":5},
      {"name":"worker","gpu":110}]}
    """.utf8)
    let sample = try XCTUnwrap(CollectorSample(data))
    XCTAssertEqual(sample.bootSeconds, 300)
    let rows = try XCTUnwrap(sample.processes)
    XCTAssertEqual(rows.count, 2)
    XCTAssertTrue(rows[0].inference)
    XCTAssertEqual(rows[0].value(.cpu), 110)
    XCTAssertNil(rows[1].gpu)
  }
}
