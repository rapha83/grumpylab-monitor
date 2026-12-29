import Foundation

@MainActor
final class Monitor {
  var changed: (() -> Void)?
  private(set) var revision: UInt64 = 0
  private func publish() {
    revision &+= 1
    changed?()
  }
  private(set) var hosts: [HostViewState] = []
  private(set) var machines: [Machine] = []
  private var catalogUnavailable = false

  private var archive = RecentHistory()
  private var demoHistory = RecentHistory()
  var history: RecentHistory { demo ? demoHistory : archive }
  private var historyReady = false
  private var savedPeriod: Date?
  private var generation: [String: GenerationTracker] = [:]
  private var incidents: [String: Int] = [:]

  init() {
    reloadMachines()
    HistoryFile.read { [weak self] cache in
      guard let self else { return }
      if cache.hours == HistoryFile.hours { self.archive = cache }
      self.historyReady = true
      self.restoreAlerts()
      if self.active && !self.demo { self.start() }
      self.publish()
    }
  }

  private func restoreAlerts() {
    guard !demo else { return }
    archive.trim(at: Date(), hours: HistoryFile.hours)
    let known = Dictionary(uniqueKeysWithValues: machines.map { ($0.id, $0) })
    for incident in archive.incidents {
      guard let machine = known[incident.machine] else { continue }
      let change = incident.change
      if let rules = machine.alerts {
        trackers[machine.id, default: AlertTracker()].restore(change, rules: rules)
      }
      if incident.metric == .connection {
        if incident.recovery { offline.remove(machine.id) } else { offline.insert(machine.id) }
      }
      events.insert(Event(date: incident.time, text: machine.title + " · " + change.message, change: change), at: 0)
    }
    events = Array(events.prefix(80))
  }

  private var offline = Set<String>()
  private func connectionEvent(_ machine: Machine, at date: Date, recovered: Bool) {
    guard machine.alerts?.enabled != true || machine.alerts?.connection != true else { return }
    let change: AlertChange = recovered ? .recovered(.connection)
      : .opened(ActiveAlert(metric: .connection, since: date, limit: nil))
    archive.incident(PastIncident(machine: machine.id, time: date, change: change))
    log(machine.title + " · " + change.message)
  }

  func setRetention(_ hours: Int) {
    guard RecentHistory.periods.contains(hours), hours != HistoryFile.hours else { return }
    HistoryFile.hours = hours
    if hours == 0 || archive.hours == 0 { archive = RecentHistory() }
    archive.trim(at: Date(), hours: hours)
    if !demo {
      let cutoff = Date().addingTimeInterval(-Double(max(1, hours)) * 3600)
      events.removeAll { $0.date < cutoff || (hours == 0 && $0.change != nil) }
    }
    HistoryFile.save(archive)
  }

  private func saveIfNeeded(_ date: Date) {
    let period = RecentHistory.floorDate(date, seconds: 300)
    if let savedPeriod, savedPeriod != period {
      events.removeAll { date.timeIntervalSince($0.date) > Double(max(1, archive.hours)) * 3600 }
      if archive.hours > 0 { HistoryFile.save(archive) }
    }
    savedPeriod = period
  }

  private func recordModels(_ i: Int, _ services: [ModelService]) {
    let host = hosts[i]
    let id = host.machine.id
    let date = Date()
    for service in services {
      let values = generation[id, default: GenerationTracker()].measure(host, service: service, at: date)
      if values.isEmpty { continue }
      archive.record(id, at: date) { summary in
        for (key, value) in values where summary.models.count < 96 || summary.models[key] != nil {
          summary.models[key, default: Generation()].merge(value)
        }
      }
    }
  }

  private func sensor(_ index: Int, link: SSHLink, row: Reading) {
    let date = Date()
    let host = hosts[index]
    var row = row
    // Manual SSH keeps the original fixed command. Its updated collector
    // supplies the inventory separately. The paired service includes it inline.
    if row.hardware == nil { row.applyHardware(host.collector.hardware(at: date)) }
    let id = host.machine.id
    if offline.remove(id) != nil { connectionEvent(host.machine, at: date, recovered: true) }
    incidents[id] = 0
    hosts[index].update(row, at: date)
    hosts[index].tcpMillis = link.tcpMillis
    archive.sample(id, at: date, row: row, rx: hosts[index].rx, tx: hosts[index].tx,
                   connected: !host.available)
    observe(.reading(row), on: host.machine)
    saveIfNeeded(date)
  }

  private func missed(_ machine: Machine, transport: Bool) {
    let id = machine.id
    generation[id] = nil
    guard transport else { incidents[id] = 0; return }
    incidents[id, default: 0] += 1
    let now = Date()
    let outage = incidents[id] == 3 && offline.insert(id).inserted
    if outage { connectionEvent(machine, at: now, recovered: false) }
    archive.sample(id, at: now, row: nil, outage: outage)
    saveIfNeeded(now)
  }

  private func reloadMachines() {
    do {
      machines = demo ? Machine.legacy : try MachineStore.load().machines
      catalogUnavailable = false
    } catch {
      // Never save a fallback on top of an unavailable catalog or open a stale destination.
      machines = Machine.legacy
      catalogUnavailable = true
    }
    hosts = machines.map { HostViewState(machine: $0) }
    if catalogUnavailable {
      for i in hosts.indices { hosts[i].label = AccessIssue.keychain.title }
    }
  }
  struct Event {
    let date: Date
    let text: String
    let change: AlertChange?
  }
  private(set) var events: [Event] = []
  private var trackers: [String: AlertTracker] = [:]

  var alerts: [(Machine, ActiveAlert)] {
    machines.flatMap { machine in
      AlertMetric.allCases.compactMap { metric in
        trackers[machine.id]?.active[metric].map { (machine, $0) }
      }
    }.sorted { $0.1.since > $1.1.since }
  }

  private func observe(_ sample: AlertTracker.Sample, on machine: Machine) {
    guard let rules = machine.alerts, rules.enabled else { return }
    let now = Date()
    for change in trackers[machine.id, default: AlertTracker()].observe(sample, rules: rules, at: now) {
      if !demo { archive.incident(PastIncident(machine: machine.id, time: now, change: change)) }
      log(machine.title + " · " + change.message, change: change)
    }
  }
  private var tasks: [Task<Void, Never>] = []
  private var links: [SSHLink] = []
  private(set) var demo = !UserDefaults.standard.bool(forKey: "realSources")
  private var active = false

  func configure(demo: Bool) {
    halt()
    self.demo = demo
    UserDefaults.standard.set(!demo, forKey: "realSources")
    reloadMachines()
    events.removeAll()
    trackers.removeAll()
    offline.removeAll()
    demoHistory = RecentHistory()
    restoreAlerts()
    if active { start() }
    publish()
  }

  func setActive(_ value: Bool) {
    guard value != active else { return }
    active = value
    if value { start() } else { halt() }
  }

  private func halt() {
    if !demo && historyReady {
      archive.pause()
      HistoryFile.save(archive)
    }
    generation.removeAll()
    incidents.removeAll()
    for id in Array(trackers.keys) { trackers[id]?.pause() }
    tasks.forEach { $0.cancel() }
    tasks.removeAll()
    links.forEach { $0.close() }
    links.removeAll()
  }

  private func start() {
    if demo {
      if hosts[0].cpu.points.isEmpty {
        let now = Date()
        for n in stride(from: 1800, through: 1, by: -1) {
          simulate(now.addingTimeInterval(Double(-2 * n)))
        }
        log(L("Demonstração iniciada. Leituras fictícias."))
      }
      simulate(Date())
      publish()
      tasks.append(
        Task { [weak self] in
          while !Task.isCancelled {
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            self?.simulate(Date())
            self?.publish()
          }
        })
      return
    }
    guard historyReady else { return }
    archive.trim(at: Date(), hours: HistoryFile.hours)
    events.removeAll { $0.date < Date().addingTimeInterval(-Double(max(1, archive.hours)) * 3600) }
    if catalogUnavailable { reloadMachines() }
    guard !catalogUnavailable else { publish(); return }
    for (index, m) in machines.enumerated() {
      hosts[index].meter.resetBaseline(at: Date())
      do {
        guard let destination = try Destination.load(m) else { continue }
        let link = SSHLink(machine: m, destination: destination)
        links.append(link)
        if m.localCollector == true {
          // The optional Docker query must never block the native sensor cadence.
          tasks.append(Task { [weak self] in
            while !Task.isCancelled {
              let sample = await link.collect()
              guard !Task.isCancelled, !link.isClosed else { return }
              if self?.hosts[index].available == true {
                self?.hosts[index].collector.update(sample, at: Date())
                self?.recordModels(index, [.vllm])
                self?.publish()
              }
              do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            }
          })
        }
        hosts[index].markUnavailable(L("Conectando"), at: Date())
        tasks.append(
          Task { [weak self] in
            var failures = 0
            var cadence = SampleCadence()
            var interval = m.isWindows ? 3 : 5
            var blockedServices = Set<ModelService>()
            while !Task.isCancelled {
              do {
                let row = try await link.snapshot()
                try Task.checkCancellation()
                guard let self else { return }
                if !self.hosts[index].available && !self.offline.contains(m.id) { self.log(m.title + L(" · SSH conectado")) }
                self.sensor(index, link: link, row: row)
                self.publish()
                failures = 0
                if m.isWindows {
                  let local = self.hosts[index].collector.sample?.payloads
                  let data = link.batch?.payloads[.ollama] ?? local?[.ollama]
                  if m.localCollector == true {
                    self.hosts[index].record(local?[.omlx], for: .omlx, at: Date())
                  }
                  self.hosts[index].record(data, for: .ollama, at: Date())
                  self.hosts[index].applyTimings(link.batch?.timings, at: Date())
                  self.recordModels(index, ModelService.classic)
                  self.publish()
                  await self.readWSL(link, at: index)
                } else if link.destination.modelsEnabled {
                  await self.readModels(link, at: index, blocked: &blockedServices)
                }
                try Task.checkCancellation()
                interval = cadence.delay(self.hosts[index])
                if link.supportsActivity {
                  // Only collectors advertising this capability accept a fixed activity request.
                  // Keep the sensor cadence independent of short generations.
                  let nextSample = ProcessInfo.processInfo.systemUptime + Double(interval)
                  while interval < 10 && ProcessInfo.processInfo.systemUptime + 0.6 < nextSample {
                    try await Task.sleep(nanoseconds: 600_000_000)
                    try Task.checkCancellation()
                    await self.readModels(link, at: index, blocked: &blockedServices, refresh: true)
                    try Task.checkCancellation()
                    if !ModelService.classic.contains(where: { self.hosts[index].status(for: $0) == "Online" }) { break }
                  }
                  let remaining = max(0, nextSample - ProcessInfo.processInfo.systemUptime)
                  try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                  continue
                }
              } catch {
                guard !Task.isCancelled, let self else { return }
                failures += 1
                let issue = error as? AccessIssue
                let blocked = issue == .wrongHost || issue == .unauthorized || issue == .keychain
                let label: String
                if blocked {
                  label = issue?.title ?? L("Revise o acesso")
                } else if let issue, [.dns, .refused, .connectTimeout, .noRoute].contains(issue) {
                  label = issue.title
                } else if error is DecodeError {
                  label = L("Sem métricas")
                } else {
                  label = failures >= 3 ? L("Inacessível") : L("Leitura atrasada")
                }
                let transportFailure = !blocked && !(error is DecodeError) && issue != .tooLarge
                self.missed(m, transport: transportFailure)
                self.observe(transportFailure ? .unreachable : .unknown, on: m)
                let reported = self.offline.contains(m.id)
                if self.hosts[index].label != label && !(transportFailure && reported) {
                  self.log(m.title + " · " + label)
                }
                self.hosts[index].markUnavailable(label, at: Date())
                self.publish()
                if blocked {
                  link.close()
                  return
                }
              }
              let delay = failures == 0 ? interval : min(60, 2 << min(failures, 5))
              do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000) } catch {
                return
              }
            }
          })
      } catch { hosts[index].label = L("Revise o acesso") }
    }
    publish()
  }

  private func readWSL(_ link: SSHLink, at i: Int) async {
    do {
      let status = try await link.wsl()
      try Task.checkCancellation()
      hosts[i].wslStatus = status.0
      hosts[i].wslMemory = status.1
    } catch {
      guard !Task.isCancelled else { return }
      hosts[i].wslMemory = nil
      hosts[i].wslStatus = (error as? AccessIssue) == .unauthorized ? L("Autorização recusada") : L("Sem leitura")
    }
    publish()
  }

  private func readModels(_ link: SSHLink, at i: Int, blocked: inout Set<ModelService>, refresh: Bool = false) async {
    let batch: ModelBatch?
    if refresh { batch = try? await link.activity() } else { batch = link.batch }
    guard !Task.isCancelled else { return }
    let previousMac = hosts[i].omlxModels
    let previousOllama = hosts[i].ollamaModels
    var needsRefresh = !refresh
    if !refresh { hosts[i].statistics = batch?.statistics }
    for source in ModelService.classic {
      guard !Task.isCancelled else { return }
      let before = hosts[i].status(for: source)
      var data: Data?
      if let original = link.batch {
        // Never fall back to forwarding when a restricted collector is present.
        data = batch?.payloads[source]
        if batch == nil, original.payloads[source] != nil { data = Data() }
      } else if let local = hosts[i].collector.sample?.payloads[source] {
        data = local
      } else if link.destination.port(for: source) != nil {
        if blocked.contains(source) { continue }
        do {
          data = try await link.directModels(source)
        } catch {
          if (error as? AccessIssue) == .unauthorized { blocked.insert(source) }
          data = Data()
        }
      }
      guard !Task.isCancelled else { return }
      if data == nil && before == nil { continue }
      hosts[i].record(data, for: source, at: Date(),
                      failure: blocked.contains(source) ? L("Autorização recusada") : L("Sem leitura"))
      let after = hosts[i].status(for: source)
      if before != after { needsRefresh = true }
      if before != after, let after {
        log("\(link.machine.title) · \(source.title) · \(after)")
      }
    }
    hosts[i].applyTimings(batch?.timings, at: Date())
    recordModels(i, ModelService.classic)
    // The regular sensor refresh advances idle charts and expiry labels.
    if needsRefresh || previousMac != hosts[i].omlxModels || previousOllama != hosts[i].ollamaModels
      || !hosts[i].meter.current.isEmpty || hosts[i].omlxModels.contains(where: { ($0.tokens ?? 0) > 0 }) {
      publish()
    }
  }

  private func log(_ text: String, change: AlertChange? = nil) {
    events.insert(Event(date: Date(), text: text, change: change), at: 0)
    if events.count > 80 { events.removeLast() }
  }

  private func simulate(_ date: Date) {
    let t = date.timeIntervalSinceReferenceDate
    func demoLoad(_ id: Int, base: Double) -> Double {
      let x = floor(t / 6) + Double(id * 17)
      let seed = sin(x * 91.135 + 20.05) * 8273
      let noise = (seed - floor(seed) - 0.5) * 0.27
      let phase = Int(x / 10) % 11
      let factor = phase == 2 ? 0.38 : phase == 6 ? 0.66 : phase == 4 ? 1.16 : 1
      let wave = sin(x / 12) * 0.13 + sin(x / 3) * 0.10 + cos(x) * 0.06
      return (base * (1 + wave + noise) * factor).rounded()
    }
    for i in hosts.indices {
      let x = t + Double(i) * 37
      let a = sin(x / 13) + 0.35 * cos(x / 2.6) + 0.7 * sin(x / 114) + 0.25 * sin(x * 3.18)
      let g = [70.0, 25, 76][i] + 9 * a
      var row = Reading()
      row.sensor = L("Simulação")
      row.gpu = g
      row.cpu = demoLoad(i, base: [36.0, 19, 54][i])
      row.systemW = i == 2 ? nil : (i == 0 ? 91 : 36) + 6 * a
      row.gpuW = [43.0, 9, 213][i] + [4.0, 2, 14][i] * a
      row.gpuC = [63.0, 47, 69][i] + 4 * a
      row.cpuC = i == 2 ? nil : 55 + 4 * a
      row.fans = i == 0 ? [1270 + 70 * a, 1320 + 80 * a] : i == 1 ? [1500 + 85 * a] : []
      row.fanPercent = i == 2 ? 54 + 7 * a : nil
      row.vram = i == 2 ? 11.6 : nil
      row.vramMax = i == 2 ? 24 : nil
      row.capacity = [96, 48, 80][i]
      row.ram = [86.0, 32, 41][i] + a
      row.disk = [57, 43, 69][i]
      hosts[i].update(row, at: date)
      hosts[i].rx = [36.9, 7.8, 14.5][i] + a
      hosts[i].tx = [9.1, 12.7, 6.3][i] + a
      demoHistory.sample(hosts[i].machine.id, at: date, row: row, rx: hosts[i].rx, tx: hosts[i].tx,
                         connected: hosts[i].cpu.points.count == 1)
    }
    let burst = sin(t / 29) + 0.45 * cos(t / 9)
    let speed = demoLoad(3, base: 41)
    let other = demoLoad(4, base: 18)
    hosts[0].statistics = SessionStats(prompt: 10000, cached: 9100 + 200 * burst, averagePrefill: 1245 + 38 * burst)
    hosts[0].recordModels(
      [
        ModelRow(
          name: L("Modelo A"), state: "Gerando", gib: 21.6, tokens: speed, waiting: 1, context: 32768,
          contextUsed: 18432),
        ModelRow(
          name: L("Modelo B"), state: "Gerando", gib: 8.2, tokens: other, waiting: 1,
          context: 16384, contextUsed: 6144),
      ], at: date)
    for model in hosts[0].omlxModels {
      guard let rate = model.tokens else { continue }
      demoHistory.record(hosts[0].machine.id, at: date) { host in
        let key = ModelID(service: .omlx, name: model.name)
        var value = Generation(tokens: rate * 2, estimated: true, generating: 2)
        value.speed.add(rate)
        host.models[key, default: Generation()].merge(value)
      }
    }
    hosts[1].recordOllama([ModelRow(name: L("Modelo C"), state: "Carregado", gib: 2.1, context: 32768)], at: date)
    if date.timeIntervalSinceNow > -3 {
      let sample = """
      {"version":1,"uptime":1,"bootSeconds":\(266400 + Int(t) % 3600),"processes":[
        {"name":"ollama","cpu":52,"gpu":64,"memory":8697308774},
        {"name":"oMLX","cpu":23,"memory":6657199308},
        {"name":"worker","cpu":8,"memory":308281344}]}
      """
      hosts[0].collector.update(CollectorSample(Data(sample.utf8)), at: date)
      hosts[0].tcpMillis = 4
    }
    hosts[2].wslStatus = "RAM · 12 / 24 GiB"
  }
}
