import Foundation

struct SampleStats: Codable, Equatable {
  var count = 0
  var sum = 0.0
  var low = 0.0
  var high = 0.0
  var mean: Double? { count > 0 ? sum / Double(count) : nil }

  mutating func add(_ value: Double?) {
    guard let value, value.isFinite, value >= 0, value <= 1e12 else { return }
    low = count == 0 ? value : min(low, value)
    high = max(high, value)
    sum += value
    count += 1
  }

  mutating func merge(_ other: Self) {
    guard other.count > 0 else { return }
    low = count == 0 ? other.low : min(low, other.low)
    high = max(high, other.high)
    sum += other.sum
    count += other.count
  }
}

enum Gauge: Int, CaseIterable {
  case cpu, gpu, ram, disk, cpuC, gpuC, systemW, gpuW, rx, tx

  func read(_ r: Reading, rx: Double?, tx: Double?) -> Double? {
    switch self {
    case .cpu: return r.cpu
    case .gpu: return r.gpu
    case .ram: return AlertMetric.memory.value(r)
    case .disk: return r.disk
    case .cpuC: return r.cpuC
    case .gpuC: return r.gpuC
    case .systemW: return r.systemW
    case .gpuW: return r.gpuW
    case .rx: return rx
    case .tx: return tx
    }
  }
}

struct ModelID: Hashable, Codable {
  let service: ModelService
  let name: String
}

struct Generation: Codable {
  var speed = SampleStats()
  var tokens: Double?
  var estimated = false
  var generating = 0.0
  var idle = 0.0
  var wattHours: Double?
  var partialEnergy = false

  mutating func merge(_ b: Self) {
    speed.merge(b.speed)
    if let n = b.tokens { tokens = (tokens ?? 0) + n }
    if let wh = b.wattHours { wattHours = (wattHours ?? 0) + wh }
    generating += b.generating
    idle += b.idle
    estimated = estimated || b.estimated
    partialEnergy = partialEnergy || b.partialEnergy
  }
}

struct HostSummary: Codable {
  var stats: [Int: SampleStats] = [:]
  // Optional for pre-0.10 caches. Never persist device names or serial numbers.
  var deviceLoads: [String: SampleStats]?
  mutating func addLoad(_ id: String, _ stats: SampleStats) {
    if deviceLoads == nil { deviceLoads = [:] }
    if let loads = deviceLoads, loads.count >= 32 && loads[id] == nil { return }
    deviceLoads?[id, default: SampleStats()].merge(stats)
  }
  var models: [ModelID: Generation] = [:]
  var successes = 0
  var failures = 0
  var outages = 0
  var connected: Date?
  var available: Double? {
    let total = successes + failures
    return total > 0 ? 100 * Double(successes) / Double(total) : nil
  }
  subscript(_ gauge: Gauge) -> SampleStats { stats[gauge.rawValue] ?? SampleStats() }

  mutating func merge(_ b: Self) {
    for (id, load) in b.deviceLoads ?? [:] { addLoad(id, load) }
    for (key, value) in b.stats { stats[key, default: SampleStats()].merge(value) }
    for (key, value) in b.models { models[key, default: Generation()].merge(value) }
    successes += b.successes
    failures += b.failures
    outages += b.outages
    if let date = b.connected { connected = date }
  }
}

struct HistoryBlock: Codable {
  let start: Date
  var hosts: [String: HostSummary] = [:]
  var interrupted = false
  var resolution = 5
}

struct PastIncident: Codable {
  let machine: String
  let time: Date
  let metric: AlertMetric
  let recovery: Bool
  let value: Double?
  let limit: Int?

  init(machine: String, time: Date, change: AlertChange) {
    self.machine = machine
    self.time = time
    switch change {
    case .opened(let alert):
      metric = alert.metric
      value = alert.value
      limit = alert.limit
      recovery = false
    case .recovered(let key):
      metric = key
      value = nil
      limit = nil
      recovery = true
    }
  }
  var change: AlertChange {
    recovery ? .recovered(metric) : .opened(ActiveAlert(metric: metric, since: time, limit: limit, value: value))
  }
}

// A decodable plist can still be incomplete after a failed write or an old build.
// Check bounds before adding counters or feeding the graph calculations.
private extension SampleStats {
  var validCache: Bool {
    (0...1_000_000).contains(count) && (0...1e18).contains(sum) &&
      (0...1e12).contains(low) && (low...1e12).contains(high)
  }
}

private extension HistoryBlock {
  var validCache: Bool {
    guard start.timeIntervalSince1970.isFinite, [5, 60, 300].contains(resolution) else { return false }
    return hosts.values.allSatisfy { host in
      guard (0...1_000_000).contains(host.successes), (0...1_000_000).contains(host.failures),
            (0...host.failures).contains(host.outages),
            host.connected?.timeIntervalSince1970.isFinite != false,
            host.stats.allSatisfy({ Gauge(rawValue: $0.key) != nil && $0.value.validCache }),
            (host.deviceLoads?.count ?? 0) <= 32,
            host.deviceLoads?.values.allSatisfy(\.validCache) != false else { return false }
      return host.models.values.allSatisfy { model in
        model.speed.validCache && [model.tokens ?? 0, model.wattHours ?? 0, model.generating, model.idle]
          .allSatisfy { (0...1e24).contains($0) }
      }
    }
  }
}

/// Recent five-second samples and minute summaries stay in RAM. Only five-minute summaries reach disk.
struct RecentHistory: Codable {
  static let limit = 4_000_000
  static let periods = [0, 1, 6, 24]
  private(set) var blocks: [HistoryBlock] = []
  private(set) var incidents: [PastIncident] = []
  private(set) var hours: Int = 24
  private var breakBeforeNext = false
  private var detailStart: Date?
  private var minuteStart: Date?
  private enum CodingKeys: CodingKey { case blocks, incidents }

  static func floorDate(_ date: Date, seconds: Int) -> Date {
    let step = Double(seconds)
    return Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / step) * step)
  }

  mutating func pause() { breakBeforeNext = true }

  mutating func trim(at now: Date, hours selected: Int) {
    hours = Self.periods.contains(selected) ? selected : 24
    let cutoff = now.addingTimeInterval(-Double(max(1, hours)) * 3600)
    if let last = blocks.last, last.start > now { blocks.removeAll() }
    if let first = blocks.first, first.start < cutoff {
      blocks.removeFirst(blocks.prefix(while: { $0.start < cutoff }).count)
    }
    incidents.removeAll { $0.time < cutoff || $0.time > now }
    let minute = Self.floorDate(now.addingTimeInterval(-900), seconds: 60)
    if minuteStart != minute {
      minuteStart = minute
      let end = blocks.prefix { $0.start < minute }.count
      let begin = blocks[..<end].lastIndex { $0.start < minute.addingTimeInterval(-60) }.map { $0 + 1 } ?? 0
      if begin < end {
        let reduced = Self.combined(blocks[begin..<end], seconds: 60)
        blocks.replaceSubrange(begin..<end, with: reduced.filter { $0.start >= cutoff })
      }
    }
    let recent = Self.floorDate(now.addingTimeInterval(-3600), seconds: 300)
    if detailStart != recent {
      detailStart = recent
      let count = blocks.prefix { $0.start < recent }.count
      if count > 0 {
        let older = Self.combined(blocks.prefix(count))
        blocks.replaceSubrange(0..<count, with: older.filter { $0.start >= cutoff })
      }
    }
  }

  mutating func incident(_ event: PastIncident) {
    incidents.append(event)
    if incidents.count > 256 { incidents.removeFirst(incidents.count - 256) }
  }

  mutating func record(_ id: String, at date: Date, _ update: (inout HostSummary) -> Void) {
    let time = Self.floorDate(date, seconds: 5)
    if blocks.last?.start != time {
      trim(at: date, hours: hours)
      blocks.append(HistoryBlock(start: time, interrupted: breakBeforeNext))
    } else if breakBeforeNext {
      blocks[blocks.count-1].interrupted = true
    }
    breakBeforeNext = false
    update(&blocks[blocks.count-1].hosts[id, default: HostSummary()])
  }

  mutating func sample(_ id: String, at date: Date, row: Reading?, rx: Double? = nil,
                       tx: Double? = nil, connected: Bool = false, outage: Bool = false) {
    record(id, at: date) { host in
      guard let row else {
        host.failures += 1
        if outage { host.outages += 1 }
        return
      }
      host.successes += 1
      for device in row.devices {
        guard let load = device.load else { continue }
        var value = SampleStats()
        value.add(load)
        host.addLoad(device.id, value)
      }
      if connected { host.connected = date }
      for gauge in Gauge.allCases {
        if let value = gauge.read(row, rx: rx, tx: tx) {
          host.stats[gauge.rawValue, default: SampleStats()].add(value)
        }
      }
    }
  }

  func summary(_ id: String, minutes: Int, end: Date) -> HostSummary {
    let cutoff = end.addingTimeInterval(-Double(minutes * 60))
    var result = HostSummary()
    for block in blocks.reversed() {
      if block.start < cutoff { break }
      guard block.start <= end, let row = block.hosts[id] else { continue }
      let latest = result.connected
      result.merge(row)
      if let latest { result.connected = latest }
    }
    return result
  }

  func series(_ id: String, minutes: Int, end: Date, live: History? = nil,
              value: (HostSummary) -> Double?) -> History {
    let cutoff = end.addingTimeInterval(-Double(minutes*60))
    let raw = minutes <= 60 ? live?.recent(minutes, at: end) ?? [] : []
    let boundary = raw.first.map { Self.floorDate($0.time, seconds: 5) } ?? end.addingTimeInterval(1)
    var result = History()
    if let live, boundary <= cutoff { return live }
    var previous: Date?
    var spacing = 0
    for block in blocks where block.start >= cutoff && block.start < boundary && block.start <= end {
      let step = Double(max(15, spacing, block.resolution))
      spacing = block.resolution
      if block.interrupted || previous.map({ block.start.timeIntervalSince($0) > step }) == true {
        result.appendRollup(nil, at: block.start)
      }
      previous = block.start
      result.appendRollup(block.hosts[id].flatMap(value), at: block.start)
    }
    for point in raw { result.appendRollup(point.value, at: point.time, summary: false) }
    return result
  }

  func traces(_ hosts: [HostViewState], minutes: Int, at end: Date) -> [ModelTrace] {
    let live = ModelTrace.visible(hosts, minutes: minutes, at: end)
    var result: [ModelTrace] = []
    for host in hosts {
      let id = host.machine.id
      var keys = Set<ModelID>()
      let cutoff = end.addingTimeInterval(-Double(minutes * 60))
      for block in blocks.reversed() {
        if block.start < cutoff { break }
        guard block.start <= end, let row = block.hosts[id] else { continue }
        for (key, generation) in row.models where generation.speed.count > 0 { keys.insert(key) }
      }
      let current = live.filter { $0.machine.id == id }
      for trace in current { keys.insert(ModelID(service: trace.service, name: trace.name)) }
      for key in keys.sorted(by: { ($0.name, $0.service.rawValue) < ($1.name, $1.service.rawValue) }) {
        let trace = current.first { $0.name == key.name && $0.service == key.service }
        let history = series(id, minutes: minutes, end: end, live: trace?.history) {
          $0.models[key]?.speed.mean
        }
        result.append(ModelTrace(machine: host.machine, service: key.service, name: key.name,
                                 history: history, current: trace?.current))
      }
    }
    return result.sorted { $0.title < $1.title }
  }

  private static func combined(_ input: ArraySlice<HistoryBlock>, seconds: Int = 300) -> [HistoryBlock] {
    var output: [HistoryBlock] = []
    for block in input {
      let start = floorDate(block.start, seconds: seconds)
      if output.last?.start != start { output.append(HistoryBlock(start: start, resolution: seconds)) }
      let i = output.count - 1
      if block.interrupted { output[i].interrupted = true }
      for (key, host) in block.hosts {
        output[i].hosts[key, default: HostSummary()].merge(host)
      }
    }
    return output
  }

  func encoded(at date: Date, limit: Int = Self.limit) throws -> Data? {
    guard hours != 0 else { return nil }
    var copy = self
    copy.blocks = Self.combined(blocks[...])
    copy.trim(at: date, hours: hours)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    while !copy.blocks.isEmpty || !copy.incidents.isEmpty {
      let data = try encoder.encode(copy)
      if data.count <= limit { return data }
      if !copy.blocks.isEmpty {
        copy.blocks.removeFirst(max(1, copy.blocks.count - copy.blocks.count * limit / data.count))
      } else { copy.incidents.removeFirst() }
    }
    return nil
  }

  static func restored(_ data: Data?, at date: Date, hours: Int) -> Self {
    var result = Self()
    if hours != 0, let data, data.count <= limit,
       let saved = try? PropertyListDecoder().decode(Self.self, from: data),
       saved.blocks.count <= 289, saved.incidents.count <= 256,
       saved.blocks.allSatisfy(\.validCache),
       saved.incidents.allSatisfy({ $0.time.timeIntervalSince1970.isFinite && $0.value?.isFinite != false }),
       zip(saved.blocks, saved.blocks.dropFirst()).allSatisfy({ $0.start < $1.start }) {
      result = saved
    }
    result.trim(at: date, hours: hours)
    result.pause()
    return result
  }
}

/// Per-service clocks prevent a fast oMLX refresh from replaying another service's counters.
struct GenerationTracker {
  private struct Previous {
    let time: Date
    let active: Bool
    let exclusive: Bool
    let watts: Double?
  }
  private var previous: [ModelID: Previous] = [:]

  mutating func measure(_ host: HostViewState, service: ModelService, at date: Date) -> [ModelID: Generation] {
    let old = previous
    previous = previous.filter { $0.key.service != service }
    guard host.status(for: service) == "Online" else { return [:] }
    let all = ModelInstance.list([host])
    var rows = all.filter { $0.service == service }.map(\.model)
    if service == .ollama, host.meter.current[""] != nil || host.meter.completions[""] != nil {
      rows.append(ModelRow(name: "", state: "Gerando", tokens: host.meter.current[""]))
    }
    let concurrent = all.filter { $0.model.state == "Gerando" || $0.model.state == "Em execução" }.count
    let fresh = host.last.map { (0...15).contains(date.timeIntervalSince($0)) } ?? false
    var result = [ModelID: Generation]()
    for row in rows where !row.embeddingOnly {
      let key = ModelID(service: service, name: row.name)
      guard result[key] == nil else { continue }
      var point = Generation()
      let speed = row.tokens
      let active = (speed ?? 0) > 0
      let idle = (service == .omlx && row.state == "Ocioso")
        || (service == .vllm && speed == 0)
      if active { point.speed.add(speed) }
      if service == .ollama, let count = host.meter.completions[row.name] {
        point.tokens = count
        if !active { point.speed.add(host.meter.mean(row.name, at: date)) }
      } else if service == .vllm {
        point.tokens = host.collector.increments[row.name]
      }
      if active || idle {
        let exclusive = active && concurrent == 1 && !row.name.isEmpty && host.meter.current[""] == nil
        // A machine-wide sum cannot be attributed to one multi-GPU model.
        let watts = fresh && (host.reading?.devices.count ?? 0) <= 1 ? host.reading?.gpuW : nil
        previous[key] = Previous(time: date, active: active, exclusive: exclusive, watts: watts)
        if let before = old[key], before.active == active {
          let seconds = date.timeIntervalSince(before.time)
          if seconds > 0 && seconds <= 20 {
            if active {
              point.generating = seconds
              if service == .omlx, let speed {
                point.tokens = seconds * speed
                point.estimated = true
              }
              if exclusive, before.exclusive, let watts, let first = before.watts {
                point.wattHours = (first + watts) * 0.5 * seconds / 3600
              } else { point.partialEnergy = true }
            } else { point.idle = seconds }
          }
        }
      }
      if active || idle || point.tokens != nil { result[key] = point }
    }
    return result
  }
}

struct SampleCadence {
  private var quiet = 0
  mutating func delay(_ host: HostViewState) -> Int {
    let normal = host.machine.isWindows ? 3 : 5
    guard let cpu = host.reading?.cpu, cpu < 15, (host.reading?.gpu ?? 0) < 10,
          host.machine.alerts?.enabled != true, host.meter.rate == nil,
          ModelInstance.list([host]).isEmpty else {
      quiet = 0
      return normal
    }
    quiet = min(4, quiet + 1)
    return quiet >= 4 ? 10 : normal
  }
}
