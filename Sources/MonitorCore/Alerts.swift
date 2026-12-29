import Foundation

enum AlertMetric: String, CaseIterable, Codable {
  case connection, cpu, gpu, memory, disk

  var title: String {
    switch self {
    case .connection: return L("Inacessível")
    case .cpu: return "CPU"
    case .gpu: return "GPU"
    case .memory: return L("Memória")
    case .disk: return L("Disco")
    }
  }

  var temperature: Bool { self == .cpu || self == .gpu }
  var range: ClosedRange<Int> { temperature ? 40...120 : 10...100 }
  var suffix: String { temperature ? " °C" : "%" }

  func value(_ row: Reading) -> Double? {
    let result: Double?
    switch self {
    case .connection: return nil
    case .cpu: result = row.cpuC
    case .gpu: result = row.gpuC
    case .memory:
      guard let total = row.capacity, total.isFinite, total > 0, let used = row.ram else { return nil }
      result = used / total * 100
    case .disk: result = row.disk
    }
    guard let result, result.isFinite, (temperature ? 1...150 : 0...100).contains(result) else { return nil }
    return result
  }
}

struct AlertRules: Codable, Hashable {
  var enabled = false
  var connection = true
  struct Rule: Codable, Hashable {
    var enabled = true
    var limit: Int
  }
  var cpu = Rule(limit: 90)
  var gpu = Rule(limit: 85)
  var memory = Rule(limit: 90)
  var disk = Rule(limit: 90)

  static let sensors: [(AlertMetric, WritableKeyPath<Self, Rule>)] = [
    (.cpu, \.cpu), (.gpu, \.gpu), (.memory, \.memory), (.disk, \.disk)
  ]
  var valid: Bool {
    Self.sensors.allSatisfy { metric, path in metric.range.contains(self[keyPath: path].limit) }
  }
}

struct ActiveAlert: Equatable {
  let metric: AlertMetric
  let since: Date
  let limit: Int?
  var value: Double?
  var stale = false

  var description: String {
    guard let value else { return L("Inacessível após 3 falhas") }
    let digits = value.rounded() == value ? 0 : 1
    let text = String(format: "%.*f", digits, value)
      .replacingOccurrences(of: ".", with: AppLanguage.decimalSeparator)
    let measurement = metric.title + " " + text + metric.suffix
    return stale ? L("Última medição %@", measurement) : measurement
  }
  var threshold: String? { limit.map { L("Limite %@", String($0) + metric.suffix) } }
}

enum AlertChange: Equatable {
  case opened(ActiveAlert), recovered(AlertMetric)
  var message: String {
    switch self {
    case .opened(let alert): return [alert.description, alert.threshold].compactMap { $0 }.joined(separator: " · ")
    case .recovered(let metric):
      return metric == .connection ? L("Conexão restabelecida") : L("%@ voltou ao normal", metric.title)
    }
  }
}

/// Only scheduled hardware samples count. Model polling and WSL queries are independent.
struct AlertTracker {
  enum Sample { case reading(Reading), unreachable, unknown }
  private(set) var active: [AlertMetric: ActiveAlert] = [:]
  private var streak: [AlertMetric: Int] = [:]

  mutating func restore(_ change: AlertChange, rules: AlertRules) {
    guard rules.enabled else { return }
    switch change {
    case .recovered(let key): clear(key)
    case .opened(var alert):
      if alert.metric == .connection {
        guard rules.connection else { return }
      } else {
        guard let (_, path) = AlertRules.sensors.first(where: { $0.0 == alert.metric }),
              rules[keyPath: path].enabled, rules[keyPath: path].limit == alert.limit else { return }
      }
      alert.stale = true
      active[alert.metric] = alert
    }
  }

  mutating func pause() {
    streak.removeAll()
    for key in Array(active.keys) { active[key]?.stale = true }
  }

  mutating func observe(_ sample: Sample, rules: AlertRules, at now: Date) -> [AlertChange] {
    guard rules.enabled else { self = Self(); return [] }
    var changes: [AlertChange] = []
    if !rules.connection { clear(.connection) }
    if case .reading(let row) = sample {
      streak[.connection] = nil
      if active.removeValue(forKey: .connection) != nil { changes.append(.recovered(.connection)) }
      for (metric, path) in AlertRules.sensors {
        let rule = rules[keyPath: path]
        guard rule.enabled else { clear(metric); continue }
        guard let value = metric.value(row) else {
          streak[metric] = nil
          active[metric]?.stale = true
          continue
        }
        let open = active[metric] != nil
        active[metric]?.value = value
        active[metric]?.stale = false
        // A dead band prevents repeated alerts near a boundary.
        let limit = Double(rule.limit)
        let transition = open ? value <= limit - (metric.temperature ? 3 : 2) : value >= limit
        guard transition else { streak[metric] = nil; continue }
        streak[metric, default: 0] += 1
        guard streak[metric] == 2 else { continue }
        clear(metric)
        if open {
          changes.append(.recovered(metric))
        } else {
          let alert = ActiveAlert(metric: metric, since: now, limit: rule.limit, value: value)
          active[metric] = alert
          changes.append(.opened(alert))
        }
      }
    } else {
      for (metric, _) in AlertRules.sensors {
        streak[metric] = nil
        active[metric]?.stale = true
      }
      if case .unreachable = sample, rules.connection, active[.connection] == nil {
        streak[.connection, default: 0] += 1
        if streak[.connection] == 3 {
          let alert = ActiveAlert(metric: .connection, since: now, limit: nil)
          active[.connection] = alert
          changes.append(.opened(alert))
        }
      } else {
        streak[.connection] = nil
      }
    }
    return changes
  }

  private mutating func clear(_ metric: AlertMetric) {
    active[metric] = nil
    streak[metric] = nil
  }
}
