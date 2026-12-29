import Foundation

struct ContainerSample: Decodable {
  let name: String
  let cpu: Double?
  let memory: String?
}

struct ProcessReading: Decodable {
  enum Sort: CaseIterable { case cpu, gpu, memory }
  let name: String
  let cpu, gpu, memory: Double?
  var gpuIndices: [Int] = []
  var inference: Bool {
    let lower = name.lowercased()
    return ["ollama", "omlx", "vllm", "llama-server", "lm studio", "lmstudio"].contains { lower.contains($0) }
  }
  func value(_ sort: Sort) -> Double? {
    switch sort {
    case .cpu: return cpu
    case .gpu: return gpu
    case .memory: return memory
    }
  }
}

struct CollectorSample {
  var bootSeconds: Double?
  var hardware: HardwareInventory?
  var processes: [ProcessReading]?
  var containers: [ContainerSample]?
  var payloads: [ModelService: Data] = [:]
  var services: [ModelService: [ModelRow]] = [:]
  var counters: [String: Double] = [:]
  let uptime: Double

  static func command(windows: Bool, models: Bool) -> String {
    let options = models ? "" : " --docker-only"
    if windows {
      return #"powershell.exe -NoProfile -NonInteractive -Command "py -3 -I (Join-Path $HOME '.grumpylab\collector.py')"# + options + "\""
    }
    return #"python3 -I "$HOME/.grumpylab/collector.py""# + options
  }

  init?(_ data: Data) {
    guard data.count <= 1_048_576, let root = Decode.object(data),
      Decode.number(root["version"]) == 1, let time = Decode.number(root["uptime"]) else { return nil }
    uptime = time
    hardware = (root["hardware"] as? Decode.Object).flatMap(HardwareInventory.init)
    bootSeconds = Decode.number(root["bootSeconds"], 0...1e10)
    if let rows = root["processes"] as? [Decode.Object], rows.count <= 15 {
      processes = rows.compactMap { row in
        guard let name = row["name"] as? String, Self.valid(name), !name.contains("/"),
              !name.contains("\\") else { return nil }
        var item = ProcessReading(name: name, cpu: Decode.number(row["cpu"], 0...1e6),
                                  gpu: Decode.number(row["gpu"], 0...100), memory: Decode.number(row["memory"]))
        if let indices = row["gpuIndices"] as? [Int], indices.count <= 32,
           indices.allSatisfy({ (0...1023).contains($0) }) {
          item.gpuIndices = Set(indices).sorted()
        }
        return item
      }
    }
    if let rows = root["containers"] as? [Decode.Object], rows.count <= 256,
       let bytes = try? JSONSerialization.data(withJSONObject: rows),
       let decoded = try? JSONDecoder().decode([ContainerSample].self, from: bytes) {
      containers = decoded.filter {
        Self.valid($0.name) && ($0.memory.map { Self.valid($0) && $0.count <= 24 } ?? true)
          && ($0.cpu.map { (0...1e6).contains($0) } ?? true)
      }
    }
    for source in ModelService.classic {
      if let models = root[source.rawValue] as? Decode.Object,
         let bytes = try? JSONSerialization.data(withJSONObject: models),
         (try? Decode.models(bytes, for: source)) != nil { payloads[source] = bytes }
    }
    for source in [ModelService.lmStudio, .vllm] {
      guard let entries = root[source.rawValue] as? [Decode.Object] else { continue }
      var rows: [ModelRow] = []
      for entry in entries.prefix(64) {
        guard let name = entry["name"] as? String, Self.valid(name) else { continue }
        if source == .vllm {
          guard !rows.contains(where: { $0.name == name }) else { continue }
          counters[name] = Decode.number(entry["total"])
        }
        let context = Decode.number(entry["context"], 1...1e9).map(Int.init)
        rows.append(ModelRow(name: name, state: "Carregado", context: context))
      }
      services[source] = rows
    }
  }

  private static func valid(_ s: String) -> Bool {
    !s.isEmpty && s.utf8.count <= 256 && s.rangeOfCharacter(from: .controlCharacters) == nil
  }
}

struct CollectorState {
  private(set) var sample: CollectorSample?
  private var received: Date?
  func hardware(at now: Date) -> HardwareInventory? {
    guard let received, (0...12).contains(now.timeIntervalSince(received)) else { return nil }
    return sample?.hardware
  }
  private(set) var history: [String: History] = [:]
  private(set) var increments: [String: Double] = [:]
  private(set) var current: [String: Double] = [:]
  var rate: Double? {
    guard !current.isEmpty, current.count == sample?.services[.vllm]?.count else { return nil }
    return current.values.reduce(0, +)
  }

  mutating func update(_ next: CollectorSample?, at date: Date) {
    let old = sample
    let elapsed = received.map { date.timeIntervalSince($0) }
    sample = next
    received = next == nil ? nil : date
    increments.removeAll()
    current.removeAll()
    if let old, let next, let elapsed, (0...30).contains(elapsed) {
      let seconds = next.uptime - old.uptime
      if (0.1...30).contains(seconds) {
        for (name, value) in next.counters {
          guard let previous = old.counters[name], value >= previous else { continue }
          increments[name] = value - previous
          current[name] = (value - previous) / seconds
        }
      }
    }
    for name in Set(history.keys).union(current.keys) {
      if current[name] == nil && history[name]?.points.last?.value == nil { continue }
      history[name, default: History()].append(current[name], at: date)
    }
    history = history.filter { date.timeIntervalSince($0.value.points.last?.time ?? date) < 3600 }
    // Bound idle vLLM traces as well as the Ollama and oMLX series.
    if history.count > 96 {
      let idle = history.filter { current[$0.key] == nil }.sorted {
        ($0.value.points.last?.time ?? .distantPast) < ($1.value.points.last?.time ?? .distantPast)
      }
      for entry in idle.prefix(history.count - 96) { history.removeValue(forKey: entry.key) }
    }
    if var rows = next?.services[.vllm] {
      for i in rows.indices {
        rows[i].tokens = current[rows[i].name]
        if (rows[i].tokens ?? 0) > 0 { rows[i].state = "Gerando" }
      }
      sample?.services[.vllm] = rows
    }
  }
}
