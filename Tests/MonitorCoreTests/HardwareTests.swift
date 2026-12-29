import XCTest
@testable import MonitorCore

final class HardwareTests: XCTestCase {
  typealias Row = [String: Any]
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  func card(_ slot: Int, _ id: Int, _ load: Double, _ watts: Double = 100) -> Row {
    ["vendor":"NVIDIA", "name":"Demo", "id":String(format:"%024x",id),
     "index":slot, "load":load, "watts":watts, "used":16, "total":40,
     "temperature":50+slot, "fan":30+slot]
  }
  func group(_ cards: [Row]) throws -> HardwareInventory {
    guard let inventory = HardwareInventory(["version":1,"cpu":"Demo CPU","threads":96,"cards":cards])
    else { throw DecodeError.unavailable }
    return inventory
  }
  func testTotalsAndIndependentSelection() throws {
    var row = Reading(cpu: 33)
    row.applyHardware(try group([card(1,11,80),card(0,42,40,250)]))
    XCTAssertEqual(row.devices.map(\.index),[0,1])
    XCTAssertEqual(row.gpu,60)
    XCTAssertEqual(row.gpuC,51)
    XCTAssertEqual(row.gpuW,350)
    XCTAssertEqual(row.vram,32)
    XCTAssertEqual(row.vramMax,80)
    XCTAssertEqual(row.fanPercent,31)
    var detail = row
    detail.selectGPU(row.devices[0])
    XCTAssertEqual(detail.gpu,40)
    XCTAssertEqual(detail.gpuW,250)
    XCTAssertEqual(row.gpuW,350)
  }

  func testPhysicalIDsSurviveIndexChangeAndDiskRoundTrip() throws {
    var h = RecentHistory()
    var r = Reading()
    r.applyHardware(try group([card(0,1,20),card(1,2,65)]))
    let key = r.devices[0].id
    h.sample("0",at:now.addingTimeInterval(-610),row:r)
    r.applyHardware(try group([card(0,2,76),card(1,1,40)]))
    h.sample("0",at:now.addingTimeInterval(-310),row:r)
    let data = try XCTUnwrap(h.encoded(at:now))
    XCTAssertNil(data.range(of:Data("Demo CPU".utf8)))
    let restored = RecentHistory.restored(data,at:now,hours:24)
    let history = restored.series("0",minutes:60,end:now) { $0.deviceLoads?[key]?.mean }
    XCTAssertEqual(history.points.compactMap(\.value),[20,40])
    XCTAssertEqual(restored.summary("0",minutes:60,end:now).deviceLoads?[key]?.mean,30)
    XCTAssertNil(restored.summary("1",minutes:60,end:now).deviceLoads)
  }

  func testOldCacheAndOldReadings() throws {
    var r = Reading(gpu: 40, gpuW: 200, gpuC: 54)
    r.applyHardware(nil)
    r.applyHardware(try group([]))
    XCTAssertEqual(r.gpuW,200)
    var h = RecentHistory()
    h.sample("A",at:now,row:r)
    let file = try XCTUnwrap(h.encoded(at:now))
    XCTAssertNil(file.range(of:Data("deviceLoads".utf8)))
    let restored = RecentHistory.restored(file,at:now,hours:24)
    XCTAssertEqual(restored.summary("A",minutes:5,end:now)[.gpu].mean,40)
  }

  func testMissingSensorsDoNotBecomeZerosOrPartialTotals() throws {
    var r = Reading(gpu: 70, gpuW: 270, gpuC: 60)
    var passive = card(1,99,45)
    for key in ["watts","load","fan","used","temperature"] { passive[key] = NSNull() }
    r.applyHardware(try group([card(0,1,33),passive]))
    XCTAssertNil(r.gpu)
    XCTAssertNil(r.vram)
    XCTAssertEqual(r.vramMax,80)
    XCTAssertNil(r.gpuW)
    XCTAssertEqual(r.gpuC,50)
    r.selectGPU(r.devices[1])
    XCTAssertNil(r.fanPercent)
    XCTAssertNil(r.gpuC)
    XCTAssertNil(r.gpu)
  }

  func testRejectMalformedHardware() throws {
    let a = card(0,1,20)
    XCTAssertThrowsError(try group([a,a]))
    XCTAssertThrowsError(try group([a,card(1,1,50)]))
    XCTAssertThrowsError(try group([a,card(0,3,50)]))
    XCTAssertThrowsError(try group((0..<33).map { card($0,$0,20) }))
    XCTAssertThrowsError(try group([["name":"x"]]))
    XCTAssertNil(HardwareInventory.extract("GL-HW/1 x"))
    var b = a
    b["name"] = "invalid\nname"
    XCTAssertThrowsError(try group([b]))
    b = a
    b["watts"] = -1
    b["fan"] = 300
    b["load"] = "N/A"
    let device = try group([b]).cards[0]
    XCTAssertNil(device.watts)
    XCTAssertNil(device.fan)
    XCTAssertNil(device.load)
  }

  func testLegacyCollectorAndInlineMonitor() throws {
    let payload: Row = ["version":1, "cpu":"Demo", "cards":[card(1,1,42)]]
    let data = try JSONSerialization.data(withJSONObject:payload)
    let inline = try XCTUnwrap(HardwareInventory.extract("CPU 12\nGL-HW/1 " + String(decoding:data,as:UTF8.self) + "\n"))
    let process: Row = ["name":"engine","gpu":42,"gpuIndices":[1,0,1]]
    let sample: Row = ["version":1,"uptime":12,"hardware":payload,"processes":[process]]
    let collector = try XCTUnwrap(CollectorSample(try JSONSerialization.data(withJSONObject:sample)))
    XCTAssertEqual(collector.hardware,inline)
    XCTAssertEqual(collector.processes?.first?.gpuIndices,[0,1])
    var state = CollectorState()
    state.update(collector,at:now)
    XCTAssertEqual(state.hardware(at:now),inline)
    XCTAssertNil(state.hardware(at:now.addingTimeInterval(13)))
    state.update(nil,at:now)
    XCTAssertNil(state.hardware(at:now))
  }

  func testEightCardsDayBoundAndTruncation() throws {
    var h = RecentHistory()
    var r = Reading()
    let cards = (0..<8).map { card($0,$0,Double($0*10)) }
    r.applyHardware(try group(cards))
    for i in 1...1440 {
      h.sample("box", at:now.addingTimeInterval(-Double((1441-i)*60)),row:r)
    }
    let file = try XCTUnwrap(h.encoded(at:now))
    XCTAssertLessThanOrEqual(file.count,RecentHistory.limit)
    let copy = RecentHistory.restored(file,at:now,hours:24)
    XCTAssertEqual(copy.blocks.count,288)
    XCTAssertEqual(copy.summary("box",minutes:1440,end:now).deviceLoads?.count,8)
    r.applyHardware(HardwareInventory(["version":1,"truncated":true,"cards":cards]))
    XCTAssertNil(r.gpuW)
    XCTAssertNil(r.gpu)
  }

  func testNoTotalEnergyAttributedToSingleModel() throws {
    var tracker = GenerationTracker()
    var host = HostViewState(machine:.macA)
    var reading = Reading()
    reading.applyHardware(try group([card(0,1,20),card(1,2,50)]))
    host.update(reading,at:now)
    host.recordModels([ModelRow(name:"alpha",state:"Gerando",tokens:22)],at:now)
    _ = tracker.measure(host,service:.omlx,at:now)
    let result = tracker.measure(host,service:.omlx,at:now.addingTimeInterval(5))
    let point = try XCTUnwrap(result[ModelID(service:.omlx,name:"alpha")])
    XCTAssertTrue(point.partialEnergy)
    XCTAssertNil(point.wattHours)
  }
}
