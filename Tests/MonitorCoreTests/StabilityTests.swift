import Foundation
import XCTest
@testable import MonitorCore

final class StabilityTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)

  func testDamagedButDecodableCountersAreNotMerged() throws {
    for value in [Int.max, -1] {
      var history = RecentHistory()
      history.record("0", at: start) { host in
        host.successes = value
        host.failures = 1
      }
      let bytes = try PropertyListEncoder().encode(history)
      XCTAssertTrue(RecentHistory.restored(bytes, at: start, hours: 24).blocks.isEmpty)
    }
    var history = RecentHistory()
    history.record("0", at: start) {
      $0.stats[Gauge.cpu.rawValue] = SampleStats(count: 1, sum: .nan, low: 0, high: 8)
    }
    let bytes = try PropertyListEncoder().encode(history)
    XCTAssertTrue(RecentHistory.restored(bytes, at: start, hours: 24).blocks.isEmpty)
  }

  func testOldCacheResumesOnceAndTrimsToOneHour() throws {
    var history = RecentHistory()
    for i in 0..<24 {
      history.sample("0", at: start.addingTimeInterval(-Double((23-i)*300)), row: Reading(cpu: 60))
    }
    let bytes = try XCTUnwrap(history.encoded(at: start))
    var resumed = RecentHistory.restored(bytes, at: start, hours: 1)
    resumed.sample("0", at: start.addingTimeInterval(1), row: Reading(cpu: 90))
    let next = try XCTUnwrap(resumed.encoded(at: start.addingTimeInterval(1)))
    let loaded = RecentHistory.restored(next, at: start.addingTimeInterval(1), hours: 1)
    XCTAssertEqual(loaded.blocks.count, 12)
    XCTAssertEqual(loaded.blocks.last?.hosts["0"]?[.cpu].mean, 75)
    XCTAssertEqual(loaded.blocks.last?.interrupted, true)
  }

  func testLongPauseEvictsAllOldPointsAndKeepsRecovery() {
    var series = History()
    for i in 0...7200 { series.append(1, at: start.addingTimeInterval(Double(i)/2)) }
    series.append(2, at: start.addingTimeInterval(8000))
    XCTAssertEqual(series.points.map(\.value), [2])
    var host = HostViewState()
    host.update(Reading(cpu: 42, gpu: 21), at: start)
    host.markUnavailable("test", at: start.addingTimeInterval(3))
    host.update(Reading(cpu: 24, gpu: 18), at: start.addingTimeInterval(8))
    XCTAssertEqual(host.cpu.points.map(\.value), [42, nil, 24])
    XCTAssertEqual(host.gpu.points.map(\.value), [21, nil, 18])
  }

  func testVLLMHistoryBoundAndNoCatchUpAfterSuspension() throws {
    var state = CollectorState()
    func sample(_ name: Int, _ n: Int) throws -> CollectorSample {
      let data = Data("""
        {"version":1,"uptime":\(n),"vllm":[{"name":"demo-\(name)","total":\(n)}]}
        """.utf8)
      return try XCTUnwrap(CollectorSample(data))
    }
    for n in 0..<240 {
      state.update(try sample(n / 2, n), at: start.addingTimeInterval(Double(n)))
    }
    XCTAssertEqual(state.history.count, 96)
    XCTAssertEqual(state.current["demo-119"], 1)
    state.update(try sample(119, 240), at: start.addingTimeInterval(700))
    XCTAssertNil(state.rate)
    XCTAssertTrue(state.increments.isEmpty)
    state.update(try sample(119, 241), at: start.addingTimeInterval(701))
    XCTAssertEqual(state.rate, 1)
  }
}
