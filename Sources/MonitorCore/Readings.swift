import Foundation

enum ModelService: String, CaseIterable, Codable {
  case omlx, ollama, lmStudio, vllm
  static let classic: [Self] = [.omlx, .ollama]
  var title: String {
    switch self {
    case .omlx: return "oMLX"
    case .ollama: return "Ollama"
    case .lmStudio: return "LM Studio"
    case .vllm: return "vLLM"
    }
  }
  var path: String? {
    switch self {
    case .omlx: return "/admin/api/activity"
    case .ollama: return "/api/ps"
    case .lmStudio, .vllm: return nil
    }
  }
}

/// Older collectors sent one untagged service. A v2 batch always describes both
/// services, including the case where one of them failed to respond.
struct ModelBatch {
  var payloads: [ModelService: Data] = [:]
  var statistics: SessionStats?
  var timings: TimingBatch?

  init?(_ text: String, machine: Machine) {
    timings = TimingBatch(text)
    if !machine.isWindows {
      statistics = SessionStats.parse(text)
      for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("GL-MODELS/2 ") {
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, let service = ModelService(rawValue: String(parts[1])), ModelService.classic.contains(service) else { continue }
        payloads[service] = parts.count == 3 ? Data(base64Encoded: String(parts[2])) ?? Data() : Data()
      }
      if !payloads.isEmpty {
        for service in ModelService.classic where payloads[service] == nil { payloads[service] = Data() }
        return
      }
    }
    guard let legacy = Decode.bundledModels(text) else { return nil }
    payloads[machine.id == Machine.macA.id ? .omlx : .ollama] = legacy
  }
}

/// The collector strips everything except these counters before transmission.
struct SessionStats {
  let prompt, cached, averagePrefill: Double

  static func parse(_ text: String) -> Self? {
    guard let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("GL-STATS/1 ") })
    else { return nil }
    let fields = line.split(separator: " ")
    guard fields.count == 4, let prompt = Double(fields[1]), let cached = Double(fields[2]),
          let rate = Double(fields[3]), (0...1e17).contains(prompt),
          (0...prompt).contains(cached), (0...1e9).contains(rate) else { return nil }
    return Self(prompt: prompt, cached: cached, averagePrefill: rate)
  }

  // Weight by processed tokens and time, not by the number of computers.
  static func combined(_ stats: [Self]) -> (prefill: Double?, cache: Double?) {
    let prompt = stats.reduce(0) { $0 + $1.prompt }
    let cached = stats.reduce(0) { $0 + $1.cached }
    let processed = stats.filter { $0.prompt > $0.cached }
    let elapsed = processed.reduce(0) { $0 + ($1.prompt - $1.cached) / $1.averagePrefill }
    return (elapsed.isFinite && elapsed > 0 ? (prompt - cached) / elapsed : nil,
            prompt > 0 ? 100 * cached / prompt : nil)
  }
}

/// Only the collector sees the file. Offsets prevent counting a line twice.
struct TimingBatch {
  struct Sample {
    let end: Int64
    let slot, task: Int
    let kind: String
    let count: Int
    let speed: Double
  }
  let file: Int64
  let size: Int64
  let samples: [Sample]

  init?(_ text: String) {
    let lines = text.split(whereSeparator: \.isNewline)
    guard let line = lines.first(where: { $0.hasPrefix("GL-LOG/1 ") }) else { return nil }
    let header = line.split(separator: " ")
    guard header.count == 3, let file = Int64(header[1]), file >= 0,
      let size = Int64(header[2]), size >= 0 else { return nil }
    self.file = file
    self.size = size
    samples = lines.suffix(64).compactMap { line in
      guard line.hasPrefix("GL-RATE/1 ") else { return nil }
      let f = line.split(separator: " ")
      guard f.count == 7, let end = Int64(f[1]), end > 0, end <= size,
        let slot = Int(f[2]), slot >= 0, let task = Int(f[3]), task >= 0,
        ["L","F","P"].contains(f[4]), let count = Int(f[5]), count > 0,
        let speed = Double(f[6]), speed.isFinite, speed > 0, speed < 1e8 else { return nil }
      return Sample(end: end, slot: slot, task: task, kind: String(f[4]), count: count, speed: speed)
    }.sorted { $0.end < $1.end }
  }
}

struct OllamaMeter {
  private struct Running {
    let task: Int
    let model: String
    let date: Date
    let speed: Double
  }
  private var file: Int64?
  private var cursor: Int64 = 0
  private var slots: [Int: Running] = [:]
  private var previous: Set<String> = []
  private var lastPoll: Date?
  private(set) var history: [String: History] = [:]
  private(set) var current: [String: Double] = [:]
  private(set) var completions: [String: Double] = [:]
  private(set) var lastMean: [String: History.Point] = [:]
  private(set) var lastPrefill: History.Point?
  private(set) var available = false
  var rate: Double? { available ? current.values.reduce(0, +) : nil }

  mutating func resetBaseline(at date: Date) {
    disconnect(at: date)
    file = nil
    previous.removeAll()
    lastPoll = nil
  }

  mutating func disconnect(at date: Date) {
    available = false
    completions.removeAll()
    current.removeAll()
    slots.removeAll()
    for key in history.keys where history[key]?.points.last?.value != nil {
      history[key]?.append(nil, at: date)
    }
  }

  mutating func update(_ batch: TimingBatch?, models: [ModelRow], at now: Date) {
    completions.removeAll()
    guard let batch else { disconnect(at: now); return }
    // Some collectors augment /api/ps with verified /api/show capabilities.
    // Keep unknown models eligible. A model name alone cannot prove its role.
    let names = Set(models.filter { !$0.embeddingOnly }.map(\.name))
    defer {
      available = true
      previous = names
      file = batch.file
      cursor = batch.size
      lastPoll = now
    }
    // Preserve the cursor across brief SSH failures. After a long gap we can
    // still recover a completion, but never replay a stale sample as live.
    guard file == batch.file, batch.size >= cursor, let lastPoll,
      (0...90).contains(now.timeIntervalSince(lastPoll)) else {
      disconnect(at: now)
      return
    }
    let live = available && now.timeIntervalSince(lastPoll) <= 7
    slots = slots.filter { now.timeIntervalSince($0.value.date) <= 7 }
    var finished: [String: Double] = [:]
    var seen = cursor
    let candidates = previous.union(names)
    // Empty is an explicit unassigned service trace, never a guessed model.
    let model = candidates.count == 1 && names.count == 1 ? (names.first ?? "") : ""
    for sample in batch.samples where sample.end > seen {
      seen = sample.end
      let previousSlot = slots[sample.slot]
      let key = previousSlot?.task == sample.task ? (previousSlot?.model ?? model) : model
      switch sample.kind {
      case "L":
        guard live else { continue }
        slots[sample.slot] = Running(task: sample.task, model: key, date: now, speed: sample.speed)
      case "F":
        completions[key, default: 0] += Double(sample.count)
        if previousSlot?.task == sample.task { slots[sample.slot] = nil }
        lastMean[key] = .init(time: now, value: sample.speed)
        finished[key] = sample.speed
      default:
        if live { lastPrefill = .init(time: now, value: sample.speed) }
      }
    }
    current = [:]
    for slot in slots.values { current[slot.model, default: 0] += slot.speed }
    let keys = Set(current.keys).union(finished.keys)
    for key in keys {
      history[key, default: History()].append(current[key] ?? finished[key], at: now)
    }
    for key in history.keys where !keys.contains(key) {
      if let last = history[key]?.points.last, now.timeIntervalSince(last.time) > 3600 {
        history[key] = nil
        lastMean[key] = nil
      } else if history[key]?.points.last?.value != nil {
        history[key]?.append(nil, at: now)
      }
    }
    if history.count > 96 {
      let old = history.keys.filter { current[$0] == nil }.sorted {
        (history[$0]?.points.last?.time ?? .distantPast) < (history[$1]?.points.last?.time ?? .distantPast)
      }
      for key in old.prefix(history.count - 96) { history[key] = nil; lastMean[key] = nil }
    }
  }

  func mean(_ name: String, at now: Date) -> Double? {
    guard let sample = lastMean[name], (0...300).contains(now.timeIntervalSince(sample.time)) else { return nil }
    return sample.value
  }
}

struct Reading {
  var cpu, gpu, systemW, gpuW, cpuC, gpuC, ram, capacity, disk, vram, vramMax, fanPercent: Double?
  var fans: [Double] = []
  var received, sent: Double?
  var interface: String?
  var sensor: String?
  var hardware: HardwareInventory?
  var hasValues: Bool {
    [cpu, gpu, systemW, gpuW, cpuC, gpuC, ram, disk].contains { $0 != nil } || !fans.isEmpty
  }
  static func rates(_ current: Reading, after previous: Reading?, seconds: Double) -> (
    Double?, Double?
  ) {
    guard let previous, seconds > 0, seconds < 30, current.interface == previous.interface else {
      return (nil, nil)
    }
    func delta(_ new: Double?, _ old: Double?) -> Double? {
      guard let new, let old, new >= old else { return nil }
      return (new - old) / seconds / 1e6
    }
    return (delta(current.received, previous.received), delta(current.sent, previous.sent))
  }
}

struct ModelRow: Equatable {
  var name: String
  var state: String
  var gib, tokens: Double?
  var waiting: Int?
  var context: Int?
  var contextUsed: Int?
  var expiresAt: String?
  var activeRequests: Int?
  var prefillRate: Double?
  var embeddingOnly = false
  var isQwen: Bool { name.localizedCaseInsensitiveContains("qwen") }
}

struct History {
  struct Point {
    let time: Date
    let value: Double?
    var summary = false
  }
  private(set) var points: [Point] = []
  mutating func appendRollup(_ value: Double?, at date: Date, summary: Bool = true) {
    points.append(.init(time: date, value: value, summary: summary))
  }
  mutating func append(_ value: Double?, at date: Date) {
    guard points.last.map({ $0.time <= date }) ?? true else { return }
    points.append(.init(time: date, value: value))
    // Evict a whole expired prefix once when returning after a long pause.
    if let first = points.first, date.timeIntervalSince(first.time) > 3600 {
      let expired = points.prefix { date.timeIntervalSince($0.time) > 3600 }.count
      points.removeFirst(max(expired, points.count - 7201))
    } else if points.count > 7201 {
      points.removeFirst(points.count - 7201)
    }
  }
  func recent(_ minutes: Int, at now: Date) -> [Point] {
    guard minutes >= 0 else { return [] }
    let start = now.addingTimeInterval(-Double(minutes) * 60)
    // append maintains chronological order, including equal timestamps.
    func boundary(_ predicate: (Date) -> Bool) -> Int {
      var low = 0, high = points.count
      while low < high {
        let mid = low + (high - low) / 2
        if predicate(points[mid].time) { high = mid } else { low = mid + 1 }
      }
      return low
    }
    let lower = boundary { $0 >= start }
    let upper = boundary { $0 > now }
    return Array(points[lower..<upper])
  }
}

enum DecodeError: Error { case unavailable }

enum Decode {
  typealias Object = [String: Any]
  static func object(_ bytes: Data) -> Object? {
    (try? JSONSerialization.jsonObject(with: bytes)) as? Object
  }

  static func number(_ v: Any?, _ range: ClosedRange<Double> = 0...1e17) -> Double? {
    let x: Double?
    if let n = v as? NSNumber, String(cString: n.objCType) != "c" {
      x = n.doubleValue
    } else {
      x = (v as? String).flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    guard let x, x.isFinite, range.contains(x) else { return nil }
    return x
  }

  static func mac(_ output: String) throws -> Reading {
    var row = Reading()
    for line in output.components(separatedBy: .newlines) {
      if line.hasPrefix("{"), let json = object(Data(line.utf8)) {
        let virtual = (json["soc"] as? Object)?["vm"] as? Bool == true
        if !virtual {
          row.sensor = "macmon"
          row.cpu = number(json["cpu_active_ratio"], 0...1).map { $0 * 100 } ?? row.cpu
          row.gpu = number(json["gpu_active_ratio"], 0...1).map { $0 * 100 } ?? row.gpu
          row.systemW = number(json["sys_power"], 0...5000)
          row.gpuW = number(json["gpu_power"], 0...1000)
          let temp = json["temp"] as? Object
          row.gpuC = number(temp?["gpu_temp_avg"], 1...150)
          row.cpuC = number(temp?["cpu_temp_avg"], 1...150)
          row.fans = (json["fans"] as? [Object] ?? []).compactMap { number($0["rpm"], 0...30000) }
        }
        let memory = json["memory"] as? Object
        row.capacity = number(memory?["ram_total"]).map { $0 / 1_073_741_824 } ?? row.capacity
        row.ram = number(memory?["ram_usage"]).map { $0 / 1_073_741_824 } ?? row.ram
      }
      let fields = line.split(separator: " ").map(String.init)
      guard let key = fields.first, fields.count >= 2 else { continue }
      switch key {
      case "GPU":
        if row.gpu == nil, let usage = number(fields[1], 0...100) {
          row.gpu = usage
          row.sensor = "IORegistry"
        }
      case "CAP": row.capacity = number(fields[1]).map { $0 / 1_073_741_824 }
      case "DISK": row.disk = number(fields[1], 0...100)
      case "NET" where fields.count == 4:
        row.interface = fields[1]
        row.received = number(fields[2])
        row.sent = number(fields[3])
      case "CPU" where line.contains("idle") && fields.count >= 3:
        row.cpu = number(fields[fields.count - 2].replacingOccurrences(of: "%", with: ""), 0...100)
          .map { 100 - $0 }
      case "PhysMem:":
        let factors: [Character: Double] = ["M": 1 / 1024, "G": 1, "T": 1024]
        if let unit = fields[1].last, let factor = factors[unit],
          let amount = number(String(fields[1].dropLast()))
        {
          row.ram = amount * factor
        }
      default: break
      }
    }
    guard row.hasValues else { throw DecodeError.unavailable }
    return row
  }

  static func windows(_ output: String) throws -> Reading {
    var r = Reading()
    for line in output.components(separatedBy: .newlines) {
      if let json = object(Data(line.utf8)) {
        r.cpu =
          number(json["PercentProcessorTime"], 0...100) ?? r.cpu
          ?? number(json["LoadPercentage"], 0...100)
        // PerfRawData returns cumulative byte counters despite the property names.
        if let rx = number(json["BytesReceivedPersec"]) { r.received = rx }
        if let tx = number(json["BytesSentPersec"]) { r.sent = tx }
        if let total = number(json["TotalVisibleMemorySize"]),
          let free = number(json["FreePhysicalMemory"]), total >= free
        {
          r.capacity = total / 1_048_576
          r.ram = (total - free) / 1_048_576
        }
        if let total = number(json["Size"]), let free = number(json["FreeSpace"]), total > 0,
          total >= free
        {
          r.disk = (total - free) * 100 / total
        }
        continue
      }
      let cells = line.components(separatedBy: ",")
      guard cells.count == 6 else { continue }
      r.gpu = number(cells[0], 0...100)
      r.gpuC = number(cells[1], 1...150)
      r.gpuW = number(cells[2], 0...2000)
      r.fanPercent = number(cells[3], 0...100)
      r.vram = number(cells[4]).map { $0 / 1024 }
      r.vramMax = number(cells[5]).map { $0 / 1024 }
      r.sensor = "nvidia-smi"
    }
    guard r.hasValues else { throw DecodeError.unavailable }
    return r
  }

  /// A restricted SSH collector can return one base64-encoded JSON response
  /// alongside the sensors. An empty response means the local API failed.
  static func bundledModels(_ output: String) -> Data? {
    let marker = "GL-MODELS/1 "
    guard let line = output.split(whereSeparator: \.isNewline).last(where: {
      $0.hasPrefix(marker)
    }) else { return nil }
    return Data(base64Encoded: String(line.dropFirst(marker.count))) ?? Data()
  }

  static func decodeRate(_ request: Object) -> Double? {
    if let live = number(request["tokens_per_second"]) { return live }
    guard let count = number(request["generated_tokens"]), count > 0,
      let seconds = number(request["elapsed_seconds"]), seconds > 0
    else { return nil }
    let average = count / seconds
    return average.isFinite ? average : nil
  }

  static func models(_ data: Data, for service: ModelService) throws -> [ModelRow] {
    let root = object(data)
    let list = service == .omlx ? (root?["active_models"] as? Object) : root
    guard let rows = list?["models"] as? [Object] else { throw DecodeError.unavailable }
    return try rows.prefix(64).map { row in
      let ollama = service == .ollama
      guard let name = row[ollama ? "name" : "id"] as? String else { throw DecodeError.unavailable }
      var generating = row["generating"] as? [Object] ?? []
      let activities = row["activities"] as? [Object] ?? []
      if generating.isEmpty {
        generating = activities.filter { decodeRate($0) != nil }
      }
      let prefill = row["prefilling"] as? [Object] ?? []
      let speeds = generating.compactMap(decodeRate)
      let state: String
      if ollama {
        state = "Carregado"
      } else if !generating.isEmpty {
        state = "Gerando"
      } else if !prefill.isEmpty {
        state = "Prefill"
      } else if !activities.isEmpty || (number(row["active_requests"]) ?? 0) > 0 {
        state = "Em execução"
      } else if row["is_loading"] as? Bool == true {
        state = "Carregando"
      } else if (number(row["waiting_requests"]) ?? 0) > 0 {
        state = "Na fila"
      } else {
        state = "Ocioso"
      }
      let capabilities = Set(row["capabilities"] as? [String] ?? [])
      let prefillRates = prefill.compactMap { number($0["speed"]) }
      let activeRequests = number(row["active_requests"], 0...1e8).map(Int.init)
      var used: Int?
      if !ollama, generating.count == 1, (activeRequests ?? 1) == 1,
         let counts = generating.first,
         let prompt = number(counts["prompt_tokens"], 0...1e9),
         let generated = number(counts["generated_tokens"], 0...1e9) {
        used = Int(prompt + generated)
      }
      return ModelRow(
        name: String(name.prefix(120)), state: state,
        gib: number(row[ollama ? "size" : "actual_size"]).map { $0 / 1_073_741_824 },
        tokens: ollama || speeds.isEmpty || speeds.count != generating.count
          ? nil : speeds.reduce(0, +),
        waiting: ollama ? nil : number(row["waiting_requests"], 0...1e8).map(Int.init),
        context: ollama ? number(row["context_length"], 0...1e9).map(Int.init) : nil,
        contextUsed: used, expiresAt: ollama ? row["expires_at"] as? String : nil,
        activeRequests: ollama ? nil : activeRequests,
        prefillRate: !prefill.isEmpty && prefillRates.count == prefill.count ? prefillRates.reduce(0, +) : nil,
        embeddingOnly: ollama && capabilities.contains("embedding") && !capabilities.contains("completion"))
    }
  }
}

struct HostViewState {
  let machine: Machine
  init(machine: Machine = .macA) { self.machine = machine }
  var label = L("Sem configuração")
  var reading: Reading?
  var last: Date?
  var rx, tx: Double?
  var download = History(), upload = History()
  var wslMemory: Distro.Memory?
  var collector = CollectorState()
  var tcpMillis: Double?
  var ollamaStatus: String?
  var omlxStatus: String?
  var wslStatus = ""
  var omlxModels: [ModelRow] = []
  var ollamaModels: [ModelRow] = []
  var meter = OllamaMeter()
  private var renewedAt: [String: Date] = [:]
  var cpu = History(), gpu = History(), tokens = History()
  var available = false
  var modelHistory: [String: History] = [:]
  var statistics: SessionStats?

  func status(for service: ModelService) -> String? {
    if service == .omlx { return omlxStatus }
    if service == .ollama { return ollamaStatus }
    return collector.sample?.services[service] == nil ? nil : "Online"
  }

  mutating func record(_ data: Data?, for service: ModelService, at date: Date,
                       failure: String = L("Sem leitura")) {
    guard ModelService.classic.contains(service) else { return }
    guard let data, let rows = try? Decode.models(data, for: service) else {
      let status = data == nil ? nil : failure
      if service == .omlx {
        omlxStatus = status
        clearOMLX(at: date)
      } else {
        meter.disconnect(at: date)
        ollamaModels = []
        ollamaStatus = status
        renewedAt.removeAll()
      }
      return
    }
    if service == .omlx {
      recordModels(rows, at: date)
    } else {
      recordOllama(rows, at: date)
    }
  }

  mutating func recordOllama(_ rows: [ModelRow], at date: Date) {
    // /api/ps exposes lease renewal, not token production. A new or static
    // resident model alone is not evidence of a generation.
    let previous = ollamaModels
    let names = Set(rows.map(\.name))
    renewedAt = renewedAt.filter { names.contains($0.key) && date.timeIntervalSince($0.value) < 15 }
    var updated = rows
    for i in updated.indices {
      let row = updated[i]
      if let expiry = row.expiresAt,
         let old = previous.first(where: { $0.name == row.name })?.expiresAt,
         expiry != old, let end = Self.expiry(expiry), let start = Self.expiry(old),
         end > start, end > date, end.timeIntervalSince(date) < 86400 {
        renewedAt[row.name] = date
      }
      if renewedAt[row.name] != nil { updated[i].state = "Uso recente" }
    }
    ollamaModels = updated
    ollamaStatus = "Online"
  }

  mutating func applyTimings(_ batch: TimingBatch?, at date: Date) {
    guard ollamaStatus == "Online" else { meter.disconnect(at: date); return }
    meter.update(batch, models: ollamaModels, at: date)
    for i in ollamaModels.indices {
      let name = ollamaModels[i].name
      ollamaModels[i].tokens = nil
      if ollamaModels[i].state == "Gerando" { ollamaModels[i].state = "Carregado" }
      if let speed = meter.current[name] {
        ollamaModels[i].tokens = speed
        ollamaModels[i].state = "Gerando"
      } else if meter.mean(name, at: date) != nil {
        ollamaModels[i].state = "Uso recente"
      }
    }
  }

  private static func expiry(_ value: String) -> Date? {
    let iso = ISO8601DateFormatter()
    if value.contains(".") { iso.formatOptions.insert(.withFractionalSeconds) }
    return iso.date(from: value)
  }

  func lastRate(for model: String? = nil, at date: Date) -> Double? {
    let series = model.map { modelHistory[$0] } ?? tokens
    return series?.points.last(where: {
      let age = date.timeIntervalSince($0.time)
      return age >= 0 && age <= 300 && ($0.value ?? 0) > 0
    })?.value
  }

  mutating func recordModels(_ rows: [ModelRow], at date: Date) {
    omlxModels = rows
    omlxStatus = "Online"
    let active = rows.filter { $0.state == "Gerando" }
    let speeds = active.compactMap(\.tokens)
    let unknown = rows.contains { $0.state == "Em execução" }
    tokens.append(!unknown && speeds.count == active.count ? speeds.reduce(0, +) : nil, at: date)
    let names = Set(rows.map(\.name))
    for name in modelHistory.keys where !names.contains(name) {
      guard let end = modelHistory[name]?.points.last else { continue }
      if date.timeIntervalSince(end.time) > 3600 { modelHistory[name] = nil }
      else if end.value != nil { modelHistory[name]?.append(nil, at: date) }
    }
    // Limit retained series when many different models are loaded in one session.
    if modelHistory.count + rows.count > 96 {
      let old = modelHistory.keys.filter { !names.contains($0) }.sorted {
        (modelHistory[$0]?.points.last?.time ?? .distantPast) < (modelHistory[$1]?.points.last?.time ?? .distantPast)
      }
      for name in old.prefix(max(0, old.count + rows.count - 96)) { modelHistory[name] = nil }
    }
    for row in rows {
      let idle = ["Ocioso", "Na fila", "Prefill", "Carregando"].contains(row.state)
      modelHistory[row.name, default: History()].append(idle ? 0 : row.tokens, at: date)
    }
  }

  mutating func clearOMLX(at date: Date) {
    omlxModels = []
    statistics = nil
    for name in modelHistory.keys { modelHistory[name]?.append(nil, at: date) }
    tokens.append(nil, at: date)
  }

  mutating func update(_ row: Reading, at date: Date) {
    (rx, tx) = Reading.rates(row, after: reading, seconds: date.timeIntervalSince(last ?? date))
    download.append(rx, at: date)
    upload.append(tx, at: date)
    reading = row
    last = date
    available = true
    label = "Online"
    cpu.append(row.cpu, at: date)
    gpu.append(row.gpu, at: date)
  }

  mutating func markUnavailable(_ reason: String, at date: Date) {
    available = false
    collector.update(nil, at: date)
    reading = nil
    rx = nil
    tx = nil
    label = reason
    wslStatus = ""
    wslMemory = nil
    record(nil, for: .ollama, at: date)
    record(nil, for: .omlx, at: date)
    download.append(nil, at: date)
    upload.append(nil, at: date)
    cpu.append(nil, at: date)
    gpu.append(nil, at: date)
  }
}

/// A row represents one resident instance. Identical names on different
/// machines or services must retain their own memory and activity.
struct ModelInstance {
  let machine: Machine
  let service: ModelService
  let model: ModelRow

  private var rank: Int {
    switch model.state {
    case "Gerando": return 0
    case "Prefill", "Em execução": return 1
    case "Uso recente", "Carregando", "Na fila": return 2
    default: return 3
    }
  }

  static func list(_ hosts: [HostViewState]) -> [Self] {
    var result: [Self] = []
    for host in hosts {
      let machine = host.machine
      for service in ModelService.allCases {
        let rows = service == .omlx ? host.omlxModels : service == .ollama ? host.ollamaModels
          : host.collector.sample?.services[service] ?? []
        for row in rows { result.append(Self(machine: machine, service: service, model: row)) }
      }
    }
    return result.sorted {
      if $0.rank != $1.rank { return $0.rank < $1.rank }
      let order = $0.model.name.localizedStandardCompare($1.model.name)
      if order != .orderedSame { return order == .orderedAscending }
      if $0.machine != $1.machine { return $0.machine.id < $1.machine.id }
      return $0.service.rawValue < $1.service.rawValue
    }
  }
}

struct ModelOverview {
  let online: Int
  let macs: [Machine]
  let rate: Double?
  let queue: Int?
  let prefill: Double?
  let cache: Double?
  let livePrefill: Bool
  let hasOllama: Bool
  let hasVLLM: Bool

  init(_ hosts: [HostViewState]) {
    online = hosts.reduce(0) { sum, host in
      sum + ModelService.allCases.filter { host.status(for: $0) == "Online" }.count
    }
    let reporting = hosts.filter { $0.omlxStatus == "Online" }
    macs = reporting.map { $0.machine }
    let speeds = reporting.compactMap { $0.tokens.points.last?.value }
    let ollama = hosts.compactMap { $0.ollamaStatus == "Online" ? $0.meter.rate : nil }
    hasOllama = !ollama.isEmpty
    let vllm = hosts.filter { $0.status(for: .vllm) == "Online" }
    hasVLLM = !vllm.isEmpty
    let rates = vllm.compactMap { $0.collector.rate }
    rate = (!reporting.isEmpty || hasOllama || !rates.isEmpty) && speeds.count == reporting.count
      ? speeds.reduce(0, +) + ollama.reduce(0, +) + rates.reduce(0, +) : nil
    let rows = reporting.flatMap { $0.omlxModels }
    let session = SessionStats.combined(reporting.compactMap { $0.statistics })
    let prefilling = rows.compactMap(\.prefillRate)
    livePrefill = !prefilling.isEmpty
    prefill = livePrefill ? prefilling.reduce(0, +) : session.prefill
    cache = session.cache
    let counts = rows.compactMap(\.waiting)
    queue = !reporting.isEmpty && counts.count == rows.count ? counts.reduce(0, +) : nil
  }
}

struct ModelTrace {
  let machine: Machine
  let service: ModelService
  let name: String
  let history: History
  let current: Double?
  var title: String {
    let label = name.isEmpty ? L("Modelo não identificado") : name
    return "\(label) · \(service.title) · \(machine.shortTitle)"
  }

  static func visible(_ hosts: [HostViewState], minutes: Int, at now: Date) -> [Self] {
    let start = now.addingTimeInterval(-Double(minutes * 60))
    var result: [Self] = []
    for host in hosts {
      let machine = host.machine
      for (name, history) in host.collector.history {
        guard history.points.contains(where: { $0.time >= start && ($0.value ?? 0) > 0 }) else { continue }
        result.append(Self(machine: machine, service: .vllm, name: name, history: history,
                           current: host.collector.current[name]))
      }
      for (name, history) in host.meter.history {
        guard history.points.contains(where: { $0.time >= start && ($0.value ?? 0) > 0 }) else { continue }
        result.append(Self(machine: machine, service: .ollama, name: name, history: history,
                           current: host.meter.current[name]))
      }
      for (name, history) in host.modelHistory {
        let loaded = host.omlxModels.contains { $0.name == name }
        if !loaded && !history.points.contains(where: { $0.time >= start && ($0.value ?? 0) > 0 }) {
          continue
        }
        result.append(Self(machine: machine, service: .omlx, name: name, history: history,
                           current: loaded ? history.points.last?.value : nil))
      }
    }
    return result.sorted {
      if $0.name != $1.name { return $0.name < $1.name }
      if $0.machine != $1.machine { return $0.machine.id < $1.machine.id }
      return $0.service.rawValue < $1.service.rawValue
    }
  }
}
