import XCTest

@testable import MonitorCore

final class ReadingsTests: XCTestCase {
  func testLiveGenerationAndRecentRate() throws {
    let active = Data(#"{"active_models":{"models":[{"id":"a","is_loading":true,"generating":[{"generated_tokens":37,"elapsed_seconds":2}]}]}}"#.utf8)
    let idle = Data(#"{"active_models":{"models":[{"id":"a","generating":[]}]}}"#.utf8)
    var h = HostViewState()
    let t = Date()
    h.recordModels(try Decode.models(active, for: .omlx), at: t)
    XCTAssertEqual(h.omlxModels.first?.state, "Gerando")
    XCTAssertEqual(h.omlxModels.first?.tokens, 18.5)
    h.recordModels(try Decode.models(idle, for: .omlx), at: t.addingTimeInterval(1))
    XCTAssertEqual(h.omlxModels.first?.state, "Ocioso")
    XCTAssertEqual(h.tokens.points.last?.value, 0)
    XCTAssertEqual(h.lastRate(for: "a", at: t.addingTimeInterval(2)), 18.5)
    XCTAssertNil(h.lastRate(for: "b", at: t.addingTimeInterval(2)))
    XCTAssertNil(h.lastRate(at: t.addingTimeInterval(301)))
    XCTAssertNil(Decode.decodeRate(["generated_tokens": 5, "elapsed_seconds": 0]))
    XCTAssertEqual(Decode.decodeRate(["tokens_per_second": 0, "generated_tokens": 2, "elapsed_seconds": 1]), 0)
  }

  func testRunningWithoutRateAndLoading() throws {
    let d = Data(#"{"active_models":{"models":[{"id":"a","active_requests":1},{"id":"b","is_loading":true},{"id":"c","activities":[{"tokens_per_second":8.3}]}]}}"#.utf8)
    let rows = try Decode.models(d, for: .omlx)
    XCTAssertEqual(rows.map(\.state), ["Em execução", "Carregando", "Gerando"])
    var h = HostViewState()
    h.recordModels(rows, at: Date())
    XCTAssertNil(h.tokens.points.last?.value)
  }

  func testOllamaWindowsIndependentFromWSL() throws {
    var h = HostViewState()
    h.wslStatus = "Ativo"
    h.record(Data(#"{"models":[{"name":"example","size":1073741824}]}"#.utf8), for: .ollama, at: Date())
    XCTAssertEqual(h.ollamaStatus, "Online")
    XCTAssertEqual(h.ollamaModels.first?.gib, 1)
    h.record(Data(), for: .ollama, at: Date())
    XCTAssertEqual(h.ollamaStatus, "Sem leitura")
    XCTAssertTrue(h.ollamaModels.isEmpty)
    XCTAssertEqual(h.wslStatus, "Ativo")
    h.record(nil, for: .ollama, at: Date())
    XCTAssertNil(h.ollamaStatus)
  }

  func testRestrictedMacCollector() throws {
    let macB = Data(#"{"models":[{"name":"example","size":1073741824}]}"#.utf8)
    let payload = "GPU 14\nGL-MODELS/1 \(macB.base64EncodedString())\r\n"
    XCTAssertEqual(try Decode.mac(payload).gpu, 14)
    let data = try XCTUnwrap(Decode.bundledModels(payload))
    XCTAssertEqual(try Decode.models(data, for: .ollama).first?.gib, 1)
    let macA = Data(#"{"active_models":{"models":[]}}"#.utf8)
    let empty = try XCTUnwrap(Decode.bundledModels("GL-MODELS/1 \(macA.base64EncodedString())"))
    XCTAssertTrue(try Decode.models(empty, for: .omlx).isEmpty)
  }

  func testAbsentOrBrokenCollectorResponse() throws {
    XCTAssertNil(Decode.bundledModels("GPU 12\n"))
    for response in ["GL-MODELS/1 \n", "GL-MODELS/1 ???"] {
      let invalid = try XCTUnwrap(Decode.bundledModels(response))
      XCTAssertThrowsError(try Decode.models(invalid, for: .omlx))
      XCTAssertThrowsError(try Decode.models(invalid, for: .ollama))
    }
  }

  func testPrivateAddressesOnly() {
    for ip in ["192.168.254.201", "10.254.0.201", "172.20.0.201"] {
      XCTAssertTrue(LAN.isPrivateIPv4(ip))
    }
    for ip in ["198.51.100.1", "127.0.0.1", "172.32.0.1", "10.3", "10.3.0.1:80", "010.4.2.1"] {
      XCTAssertFalse(LAN.isPrivateIPv4(ip))
    }
  }
  func testDistroIsLocalAndMustBeRunning() throws {
    let d = try XCTUnwrap(Distro("Linux-Test.1"))
    XCTAssertTrue(d.isRunning(Data("Linux-Test.1\r\n".utf16.flatMap { [UInt8($0), 0] })))
    XCTAssertFalse(d.isRunning(Data("Linux-Test.12\n".utf8)))
    XCTAssertFalse(d.isRunning(Data()))
    XCTAssertNil(Distro("unsafe name"))
    XCTAssertNil(Distro("-x"))
    XCTAssertNil(Distro("abc;123"))
    XCTAssertNil(Distro("test\n"))
    XCTAssertEqual(Distro.usage(Data("Mem: 2147483648 1073741824 0\n".utf8)), "1.0 / 2.0 GiB")
  }

  func testMacSensorsAndMultipleFans() throws {
    let s = try Decode.mac(
      #"""
      GPU 12
      NET en0 2000000 900000
      DISK 61
      {"temp":{"cpu_temp_avg":51,"gpu_temp_avg":62},"gpu_active_ratio":0.77,"cpu_active_ratio":0.4,"fans":[{"rpm":1200},{"rpm":1275}],"gpu_power":8.2,"sys_power":40.6,"memory":{"ram_total":137438953472,"ram_usage":8589934592}}
      """#)
    XCTAssertEqual(s.cpu, 40)
    XCTAssertEqual(s.gpu, 77)
    XCTAssertEqual(s.fans, [1200, 1275])
    XCTAssertEqual(s.gpuC, 62)
    XCTAssertEqual(s.cpuC, 51)
    XCTAssertEqual(s.systemW, 40.6)
    XCTAssertEqual(s.gpuW, 8.2)
    XCTAssertEqual(s.ram, 8)
    XCTAssertEqual(s.capacity, 128)
    XCTAssertEqual(s.sent, 900000)
    XCTAssertEqual(s.disk, 61)
  }
  func testMissingDoesNotBecomeZero() throws {
    let row = try Decode.mac(
      "GPU 0\n" + #"{"gpu_active_ratio":2,"gpu_power":null,"fans":[],"temp":{"gpu_temp_avg":null}}"#
    )
    XCTAssertEqual(row.gpu, 0)
    XCTAssertNil(row.gpuC)
    XCTAssertNil(row.systemW)
    XCTAssertNil(row.gpuW)
    XCTAssertTrue(row.fans.isEmpty)
    XCTAssertThrowsError(try Decode.mac("not data"))
  }
  func testFallback() throws {
    let row = try Decode.mac(
      "GPU 55\nCPU usage: 30.0% user, 17.0% sys, 53.0% idle\nPhysMem: 10240M used")
    XCTAssertEqual(row.cpu, 47)
    XCTAssertEqual(row.gpu, 55)
    XCTAssertEqual(row.ram, 10)
    XCTAssertTrue(row.fans.isEmpty)
  }
  func testWindows() throws {
    let row = try Decode.windows(
      "{\"LoadPercentage\":21}\r\n83, 64, 200.42, [N/A], 11264, 16384\r\n")
    XCTAssertEqual(row.cpu, 21)
    XCTAssertEqual(row.gpu, 83)
    XCTAssertEqual(row.gpuC, 64)
    XCTAssertEqual(row.gpuW, 200.42)
    XCTAssertEqual(row.vram, 11)
    XCTAssertEqual(row.vramMax, 16)
    XCTAssertNil(row.fanPercent)
  }
  func testWindowsPerformanceCountersAndFallback() throws {
    let row = try Decode.windows(
      #"""
      {"PercentProcessorTime":0}
      {"BytesReceivedPersec":5000000}
      {"BytesSentPersec":1200000}
      {"TotalVisibleMemorySize":8388608,"FreePhysicalMemory":2097152}
      """#)
    XCTAssertEqual(row.cpu, 0)
    XCTAssertEqual(row.received, 5_000_000)
    XCTAssertEqual(row.sent, 1_200_000)
    XCTAssertEqual(row.ram, 6)
    XCTAssertEqual(row.capacity, 8)
    let fallback = try Decode.windows("{\"PercentProcessorTime\":null}\n{\"LoadPercentage\":7}")
    XCTAssertEqual(fallback.cpu, 7)
    let partial = try Decode.windows("{\"PercentProcessorTime\":null}\n0, 42, 24, 0, 1024, 8192")
    XCTAssertNil(partial.cpu)
    XCTAssertEqual(partial.fanPercent, 0)
    XCTAssertEqual(partial.gpuC, 42)
  }

  func testOllamaNeverInfersActivity() throws {
    let data = Data(#"{"models":[{"name":"macB","context_length":4096,"size":1073741824}]}"#.utf8)
    let m = try XCTUnwrap(Decode.models(data, for: .ollama).first)
    XCTAssertEqual(m.state, "Carregado")
    XCTAssertNil(m.tokens)
    XCTAssertNil(m.waiting)
    XCTAssertEqual(m.gib, 1)
    XCTAssertEqual(m.context, 4096)
  }
  func testOMLX() throws {
    let data = Data(
      #"{"active_models":{"models":[{"id":"alpha","generating":[{"tokens_per_second":12},{"tokens_per_second":10}],"waiting_requests":1},{"id":"beta","prefilling":[{}]}]}}"#
        .utf8)
    let rows = try Decode.models(data, for: .omlx)
    XCTAssertEqual(rows.first?.tokens, 22)
    XCTAssertEqual(rows.first?.waiting, 1)
    XCTAssertEqual(rows.last?.state, "Prefill")
    XCTAssertNil(rows.last?.tokens)
    XCTAssertThrowsError(try Decode.models(Data(), for: .omlx))
  }
  func testCounterResetAndInterfaceChange() {
    let a = Reading(received: 100, sent: 30, interface: "en0")
    var b = Reading(received: 2_000_100, sent: 2, interface: "en0")
    XCTAssertEqual(Reading.rates(b, after: a, seconds: 2).0, 1)
    XCTAssertNil(Reading.rates(b, after: a, seconds: 2).1)
    b.interface = "en1"
    XCTAssertNil(Reading.rates(b, after: a, seconds: 2).0)
  }
  func testHistoryDoesNotMixOldOrFutureData() {
    var h = History()
    let now = Date()
    for age in stride(from: 3700, through: 0, by: -2) {
      h.append(5, at: now.addingTimeInterval(-Double(age)))
    }
    h.append(4, at: now.addingTimeInterval(-5))
    XCTAssertEqual(h.points.count, 1801)
    XCTAssertEqual(h.recent(5, at: now).count, 151)
  }

  func testModelHistoriesAndGaps() throws {
    let date = Date()
    var h = HostViewState()
    let a = ModelRow(name: "A", state: "Gerando", tokens: 12)
    let b = ModelRow(name: "B", state: "Gerando", tokens: 8)
    h.recordModels([a, b], at: date)
    XCTAssertEqual(h.tokens.points.last?.value, 20)
    h.recordModels([b, a], at: date.addingTimeInterval(2))
    XCTAssertEqual(h.modelHistory["A"]?.points.last?.value, 12)
    h.clearOMLX(at: date.addingTimeInterval(4))
    XCTAssertNil(h.tokens.points.last?.value)
    XCTAssertNil(h.modelHistory["B"]?.points.last?.value)
    h.recordModels([a], at: date.addingTimeInterval(6))
    XCTAssertNil(h.modelHistory["B"]?.points.last?.value)
    XCTAssertEqual(h.modelHistory["B"]?.points.first?.value, 8)
    XCTAssertEqual(h.modelHistory["A"]?.points.count, 4)
    h.recordModels([ModelRow(name: "C", state: "Gerando")], at: date.addingTimeInterval(8))
    XCTAssertNil(h.tokens.points.last?.value)
  }

  func testWslMemoryIsSeparateAndClearedOnDisconnect() throws {
    let date = Date()
    let sample = Reading(ram: 6, capacity: 12, received: 1000, sent: 2000)
    var h = HostViewState()
    h.update(sample, at: date)
    h.wslMemory = try XCTUnwrap(Distro.readMemory(Data("Mem: 4294967296 1073741824 0".utf8)))
    XCTAssertEqual(h.wslMemory?.used, 1)
    XCTAssertEqual(h.wslMemory?.total, 4)
    XCTAssertEqual(h.reading?.ram, 6)
    XCTAssertNil(h.download.points.last?.value)
    h.update(Reading(received: 2_001_000, sent: 1_002_000), at: date.addingTimeInterval(2))
    XCTAssertEqual(h.download.points.last?.value, 1)
    XCTAssertEqual(h.upload.points.last?.value, 0.5)
    h.markUnavailable("Offline", at: date.addingTimeInterval(4))
    XCTAssertNil(h.download.points.last?.value)
    XCTAssertNil(h.wslMemory)
    h.update(sample, at: date.addingTimeInterval(6))
    XCTAssertNil(h.rx)
  }

  func testTwoServicesPerMacAndUnifiedList() throws {
    let omlx = Data(#"{"active_models":{"models":[{"id":"Qwen-X","generating":[{"tokens_per_second":17}],"waiting_requests":2}]}}"#.utf8)
    let ollama = Data(#"{"models":[{"name":"Qwen-X","size":2147483648}]}"#.utf8)
    let packet = "GL-ACTIVITY/1\nGL-MODELS/2 ollama \(ollama.base64EncodedString())\r\nGL-MODELS/2 omlx \(omlx.base64EncodedString())\n"
    let now = Date()
    var hosts = Machine.legacy.map { HostViewState(machine: $0) }
    for (i, machine) in [Machine.macA, .macB].enumerated() {
      let batch = try XCTUnwrap(ModelBatch(packet, machine: machine))
      for source in ModelService.allCases {
        hosts[i].record(batch.payloads[source], for: source, at: now)
      }
    }
    hosts[2].record(ollama, for: .ollama, at: now)
    let summary = ModelOverview(hosts)
    XCTAssertEqual(summary.online, 5)
    XCTAssertEqual(summary.rate, 34)
    XCTAssertEqual(summary.queue, 4)
    let list = ModelInstance.list(hosts)
    XCTAssertEqual(list.count, 5)
    XCTAssertEqual(list.map(\.service), [.omlx, .omlx, .ollama, .ollama, .ollama])
    XCTAssertEqual(list.map(\.machine), [.macA, .macB, .macA, .macB, .windows])
    XCTAssertTrue(list.allSatisfy { $0.model.isQwen })
    XCTAssertTrue(list.suffix(3).allSatisfy { $0.model.tokens == nil && $0.model.gib == 2 })
  }

  func testCollectorFailureKeepsOtherServiceAndDoesNotInventRows() throws {
    let idle = Data(#"{"active_models":{"models":[]}}"#.utf8)
    let ollama = Data(#"{"models":[{"name":"org/qWeN3:8b"}]}"#.utf8)
    let withFailure = "GL-MODELS/2 omlx \nGL-MODELS/2 ollama \(ollama.base64EncodedString())"
    let withoutOllama = "GL-MODELS/2 omlx \(idle.base64EncodedString())"
    var host = HostViewState()
    let now = Date()
    host.recordModels([ModelRow(name: "old", state: "Gerando", tokens: 16)], at: now)
    for (step, packet) in [withFailure, withoutOllama].enumerated() {
      let batch = try XCTUnwrap(ModelBatch(packet, machine: .macA))
      for service in ModelService.allCases {
        host.record(batch.payloads[service], for: service, at: now.addingTimeInterval(Double(step+1)))
      }
      let list = ModelInstance.list([host])
      XCTAssertEqual(ModelOverview([host]).online, 1)
      if step == 0 {
        XCTAssertEqual(host.omlxStatus, "Sem leitura")
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.model.isQwen, true)
        XCTAssertNil(ModelOverview([host]).rate)
      } else {
        XCTAssertEqual(host.ollamaStatus, "Sem leitura")
        XCTAssertTrue(list.isEmpty)
        XCTAssertEqual(ModelOverview([host]).rate, 0)
      }
    }
    host.markUnavailable("Offline", at: now.addingTimeInterval(5))
    XCTAssertEqual(ModelOverview([host]).online, 0)
  }

  func testLegacyMacAndWindowsBatches() {
    let old = "GL-MODELS/1 e30="
    XCTAssertNotNil(ModelBatch(old, machine: .macA)?.payloads[.omlx])
    XCTAssertNotNil(ModelBatch(old, machine: .macB)?.payloads[.ollama])
    XCTAssertNotNil(ModelBatch(old, machine: .windows)?.payloads[.ollama])
    XCTAssertNil(ModelBatch("GPU 42", machine: .macB))
    XCTAssertNil(ModelBatch("GL-MODELS/2 omlx e30=", machine: .windows))
  }

  func testOllamaLeaseRenewalExpiresAndDoesNotAddToTokens() {
    var host = HostViewState()
    let date = Date(timeIntervalSince1970: 1_735_689_600)
    var row = ModelRow(name: "example", state: "Carregado", expiresAt: "2025-01-01T00:05:00Z")
    host.recordOllama([row], at: date)
    XCTAssertEqual(host.ollamaModels.first?.state, "Carregado")
    row.expiresAt = "2025-01-01T00:05:03.126545Z"
    host.recordOllama([row], at: date.addingTimeInterval(3))
    XCTAssertEqual(host.ollamaModels.first?.state, "Uso recente")
    XCTAssertNil(ModelOverview([host]).rate)
    host.recordOllama([row], at: date.addingTimeInterval(19))
    XCTAssertEqual(host.ollamaModels.first?.state, "Carregado")
    host.recordOllama([], at: date.addingTimeInterval(20))
    XCTAssertTrue(ModelInstance.list([host]).isEmpty)
  }

  func testMiniOnlyAndPartialOmlxReadings() {
    var hosts = Machine.legacy.map { HostViewState(machine: $0) }
    let now = Date()
    hosts[1].recordModels([ModelRow(name: "one", state: "Gerando", tokens: 8, waiting: 0)], at: now)
    XCTAssertEqual(ModelOverview(hosts).macs, [.macB])
    XCTAssertEqual(ModelOverview(hosts).rate, 8)
    hosts[0].recordModels([ModelRow(name: "two", state: "Gerando")], at: now)
    XCTAssertNil(ModelOverview(hosts).rate)
    XCTAssertNil(ModelOverview(hosts).queue)
    hosts[0].record(Data(), for: .omlx, at: now)
    XCTAssertEqual(ModelOverview(hosts).rate, 8)
  }

  func testLogDeduplicationFinalMeanAndRotation() throws {
    let now = Date()
    let row = ModelRow(name: "x", state: "Carregado")
    var meter = OllamaMeter()
    func read(_ size: Int, _ records: String, file: Int = 1, age: Double) {
      let batch = TimingBatch("GL-LOG/1 \(file) \(size)\n" + records)
      meter.update(batch, models: [row], at: now.addingTimeInterval(age))
    }
    read(200, "GL-RATE/1 170 0 1 F 12 29.9", age: 0)
    XCTAssertTrue(meter.history.isEmpty)
    let live = "GL-RATE/1 312 0 1 L 69 21.2"
    read(330, live, age: 1)
    XCTAssertEqual(meter.rate, 21.2)
    read(340, live, age: 2)
    XCTAssertEqual(meter.rate, 21.2)
    read(610, live + "\nGL-RATE/1 451 0 1 P 400 425\nGL-RATE/1 565 0 1 F 90 22.5", age: 3)
    XCTAssertEqual(meter.rate, 0)
    XCTAssertEqual(meter.lastPrefill?.value, 425)
    XCTAssertEqual(meter.mean("x", at: now.addingTimeInterval(5)), 22.5)
    XCTAssertEqual(meter.history["x"]?.points.last?.value, 22.5)
    read(690, "GL-RATE/1 565 0 1 F 90 22.5", age: 4)
    XCTAssertNil(meter.history["x"]?.points.last?.value)
    read(900, live, file: 2, age: 5)
    XCTAssertEqual(meter.rate, 0)
    read(330, live, file: 2, age: 6)
    XCTAssertEqual(meter.rate, 0)
    XCTAssertNil(meter.mean("x", at: now.addingTimeInterval(304)))
  }

  func testRecoverMeanAfterSSHTimeoutButNeverReplayStaleLiveTokens() {
    let start = Date()
    let row = ModelRow(name: "model", state: "Carregado")
    var meter = OllamaMeter()
    let initial = TimingBatch("GL-LOG/1 1 10")
    let batch = TimingBatch("GL-LOG/1 1 240\nGL-RATE/1 140 0 1 L 82 15\nGL-RATE/1 180 1 2 L 86 16\nGL-RATE/1 210 0 1 F 100 18")
    meter.update(initial, models: [row], at: start)
    meter.disconnect(at: start.addingTimeInterval(9))
    XCTAssertNil(meter.rate)
    meter.update(batch, models: [row], at: start.addingTimeInterval(48))
    XCTAssertEqual(meter.rate, 0)
    XCTAssertEqual(meter.mean("model", at: start.addingTimeInterval(49)), 18)
    XCTAssertEqual(meter.history["model"]?.points.count, 1)
    meter.update(batch, models: [row], at: start.addingTimeInterval(50))
    XCTAssertNil(meter.history["model"]?.points.last?.value)
    meter.resetBaseline(at: start.addingTimeInterval(51))
    meter.update(TimingBatch("GL-LOG/1 1 400\nGL-RATE/1 360 1 2 F 200 26"), models: [row], at: start.addingTimeInterval(52))
    XCTAssertEqual(meter.mean("model", at: start.addingTimeInterval(53)), 18)
  }

  func testConcurrentOllamaAndOmlxNeverDoubleCount() {
    var host = HostViewState()
    let now = Date()
    let model = ModelRow(name: "Qwen", state: "Carregado")
    host.recordModels([ModelRow(name: "Qwen", state: "Gerando", tokens: 6, waiting: 2)], at: now)
    host.recordOllama([model], at: now)
    host.applyTimings(TimingBatch("GL-LOG/1 5 100"), at: now)
    host.applyTimings(TimingBatch("GL-LOG/1 5 340\nGL-RATE/1 210 0 3 L 75 10\nGL-RATE/1 315 1 4 L 63 9"), at: now.addingTimeInterval(1))
    XCTAssertEqual(ModelOverview([host]).rate, 25)
    XCTAssertEqual(ModelOverview([host]).queue, 2)
    XCTAssertEqual(host.ollamaModels[0].tokens, 19)
    let items = ModelTrace.visible([host], minutes: 5, at: now.addingTimeInterval(1))
    XCTAssertEqual(items.count, 2)
    XCTAssertNotEqual(items[0].title, items[1].title)
    host.recordOllama([model], at: now.addingTimeInterval(9))
    host.applyTimings(TimingBatch("GL-LOG/1 5 400"), at: now.addingTimeInterval(9))
    XCTAssertEqual(ModelOverview([host]).rate, 6)
    XCTAssertNil(host.ollamaModels[0].tokens)
  }

  func testOnlyVerifiedEmbeddingModelsAreExcludedFromAttribution() throws {
    let now = Date()
    let data = Data(#"{"models":[{"name":"vector","capabilities":["tools","embedding"]},{"name":"text","capabilities":["completion","embedding"]}]}"#.utf8)
    var host = HostViewState()
    host.record(data, for: .ollama, at: now)
    XCTAssertTrue(try XCTUnwrap(host.ollamaModels.first).embeddingOnly)
    host.applyTimings(TimingBatch("GL-LOG/1 1 10"), at: now)
    host.applyTimings(TimingBatch("GL-LOG/1 1 120\nGL-RATE/1 100 0 1 L 67 21"), at: now.addingTimeInterval(1))
    XCTAssertNil(host.ollamaModels.first?.tokens)
    XCTAssertEqual(host.meter.current["text"], 21)
    host.applyTimings(TimingBatch("GL-LOG/1 1 200\nGL-RATE/1 190 0 1 F 90 22"), at: now.addingTimeInterval(2))
    XCTAssertNil(host.ollamaModels.last?.tokens)
    XCTAssertEqual(host.meter.mean("text", at: now.addingTimeInterval(3)), 22)
    XCTAssertEqual(host.meter.rate, 0)
  }

  func testAmbiguousModelsAndMalformedRecords() {
    let now = Date()
    let rows = ["One", "Two"].map { ModelRow(name: $0, state: "Carregado") }
    var meter = OllamaMeter()
    meter.update(TimingBatch("GL-LOG/1 1 1"), models: rows, at: now)
    meter.update(TimingBatch("GL-LOG/1 1 300\nGL-RATE/1 50 0 1 F 2 NaN\nGL-RATE/1 120 1 1 L 10 26\nGL-RATE/1 400 2 1 L 10 22"), models: rows, at: now.addingTimeInterval(2))
    XCTAssertEqual(meter.rate, 26)
    XCTAssertEqual(meter.current[""], 26)
    XCTAssertNil(meter.current["One"])
    XCTAssertTrue(meter.lastMean.isEmpty)
  }

  func testSessionCacheAndWeightedPrefill() throws {
    let a = try XCTUnwrap(SessionStats.parse("GL-STATS/1 1000 900 100"))
    let b = try XCTUnwrap(SessionStats.parse("GL-STATS/1 500 100 200"))
    let result = SessionStats.combined([a,b])
    XCTAssertEqual(try XCTUnwrap(result.cache), 1000.0/15.0, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(result.prefill), 500.0/3.0, accuracy: 0.001)
    XCTAssertNil(SessionStats.parse("GL-STATS/1 100 900 10"))
    XCTAssertNil(SessionStats.parse("GL-STATS/1 -1 0 0"))
    XCTAssertNil(SessionStats.combined([]).cache)
    let raw = Data(#"{"active_models":{"models":[{"id":"a","active_requests":1,"generating":[{"prompt_tokens":70,"generated_tokens":30,"tokens_per_second":3}]},{"id":"b","prefilling":[{"speed":130}]}]}}"#.utf8)
    let models = try Decode.models(raw, for: .omlx)
    XCTAssertEqual(models.first?.contextUsed, 100)
    XCTAssertEqual(models.last?.prefillRate, 130)
  }

  func testHistoryIncludesEqualTimestampsAndExcludesFuture() {
    var history = History()
    let end = Date(timeIntervalSince1970: 10_000)
    for offset in [-301, -300, -300, -2, 0, 0, 1] {
      history.append(Double(offset), at: end.addingTimeInterval(Double(offset)))
    }
    XCTAssertEqual(history.recent(5, at: end).compactMap(\.value), [-300, -300, -2, 0, 0])
    XCTAssertEqual(history.recent(0, at: end).count, 2)
    XCTAssertTrue(history.recent(-1, at: end).isEmpty)
    XCTAssertTrue(History().recent(60, at: end).isEmpty)
  }
}
