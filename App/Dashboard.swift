import UIKit

final class DashboardController: UIViewController, UIScrollViewDelegate {
  private lazy var monitor = Monitor()
  static let sections = [
    (title: L("Visão geral"), symbol: "square.grid.2x2"), (title: L("Máquinas"), symbol: "server.rack"),
    (title: L("Modelos"), symbol: "cube"), (title: L("Eventos"), symbol: "waveform.path.ecg")
  ]
  weak var systemTabs: DashboardTabs? { didSet { surface.systemBars = systemTabs != nil } }
  private let pages = UISegmentedControl(items: DashboardController.sections.map(\.title))
  private let intervals = [1, 5, 15, 60, 360, 1440]
  private let ranges = UISegmentedControl(items: ["1 min", "5 min", "15 min", "1 h", "6 h", "24 h"])
  private let selector = MachinePicker(dashboard: true)
  private let surface = DashboardSurface(frame: .zero)
  private var scroll: UIScrollView { surface.primary }
  private let detail = column([], gap: 10)
  private var split: Bool { surface.layout?.second != nil }
  private var compact: Bool { surface.layout?.kind == .compact }
  private let board = column([], gap: 10)
  private var night = false
  private var paused = false
  private var active = false
  private var minutes: Int { intervals[max(0, ranges.selectedSegmentIndex)] }
  private func syncRanges() {
    let hours = HistoryFile.hours
    let count = hours == 24 ? 6 : hours == 6 ? 5 : 4
    guard count != ranges.numberOfSegments else { return }
    if ranges.selectedSegmentIndex >= count { ranges.selectedSegmentIndex = 1 }
    while ranges.numberOfSegments > count {
      ranges.removeSegment(at: ranges.numberOfSegments - 1, animated: false)
    }
    while ranges.numberOfSegments < count {
      let i = ranges.numberOfSegments
      ranges.insertSegment(withTitle: "\(intervals[i] / 60) h", at: i, animated: false)
    }
  }
  private var wide: Bool {
    surface.layout?.kind == .tablet
      && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
  }
  private var coverOverview: Bool {
    systemTabs != nil && compact && pages.selectedSegmentIndex == 0
      && scroll.bounds.height < 690 && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
  }
  private var dense: Bool { coverOverview || (wide && (scroll.bounds.width < 965 || scroll.bounds.height < 680)) }
  private var selected: Machine { selector.currentMachine }
  private var filter = MachineCatalog.Filter.all
  private var hosts: [HostViewState] {
    if filter == .all { return monitor.hosts }
    return monitor.hosts.filter { filter.includes($0.machine) }
  }
  private var machines: [Machine] { hosts.map(\.machine) }
  private func hostState(_ m: Machine) -> HostViewState {
    monitor.hosts.first { $0.machine.id == m.id } ?? HostViewState(machine: m)
  }
  private func hasGPUCard(_ m: Machine) -> Bool {
    m.isWindows || (m.isLinux && hostState(m).reading?.sensor != nil)
  }
  private var gpuHost: Machine? {
    if hasGPUCard(selected), hostState(selected).available { return selected }
    return machines.first { hasGPUCard($0) && hostState($0).available } ?? windowsHost ?? machines.first(where: hasGPUCard)
  }
  private var windowsHost: Machine? {
    selected.isWindows ? selected : machines.first(where: \.isWindows)
  }
  private var shownMachines: [Machine] = []
  private var menuOpen = false
  private lazy var menuChanged: (Bool) -> Void = { [weak self] open in
    self?.menuOpen = open
    if !open { self?.schedule() }
  }

  private func syncPicker() {
    if hosts.isEmpty || monitor.machines.count < 7 { filter = .all }
    let current = machines
    guard current != shownMachines else { return }
    shownMachines = current
    selector.update(current)
    navigationState = nil
    refreshBar()
  }

  private func filterButton() -> UIButton {
    let control = MachineMenuButton(type: .system)
    control.configuration = .plain()
    control.configuration?.baseForegroundColor = Palette.mint
    control.configuration?.image = UIImage(systemName: filter == .all
      ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
    control.accessibilityLabel = L("Filtrar máquinas")
    control.presentationChanged = menuChanged
    var choices: [(String, MachineCatalog.Filter)] = [(L("Todas"), .all)]
    if monitor.machines.contains(where: \.favorite) { choices.append((L("Favoritas"), .favorites)) }
    let groups = Set(monitor.machines.map(\.group)).sorted()
    for group in groups where !group.isEmpty { choices.append((group, .group(group))) }
    control.menu = UIMenu(children: choices.map { title, option in
      UIAction(title: title, state: option == filter ? .on : .off) { [weak self] _ in
        guard let self else { return }
        self.filter = option
        self.scroll.contentOffset = .zero
        self.surface.detail.contentOffset = .zero
        self.render()
      }
    })
    control.showsMenuAsPrimaryAction = true
    return control
  }

  private func rows(_ views: [UIView], gap: CGFloat = 10) -> UIView {
    if views.count <= 3 { return line(views, even: true, gap: gap) }
    var result: [UIView] = []
    var start = 0
    while start < views.count {
      let count = views.count - start == 4 ? 2 : min(3, views.count - start)
      result.append(line(Array(views[start..<(start + count)]), even: true, gap: gap))
      start += count
    }
    return column(result, gap: gap)
  }

  // A presented UIMenu belongs to its UIButton. Keep the header mounted as data changes.
  private struct NavigationState: Equatable {
    let size: CGSize
    let page: Int
    let paused, docked, wide, dense, split: Bool
    let text: UIContentSizeCategory
  }
  private var navigationState: NavigationState?
  private var navigationRows = 0

  // A live reading must not remove UISegmentedControl from its window while
  // UIKit is animating the selection. Only rebuild this row for layout changes.
  private struct PeriodLayout: Equatable {
    let size: CGSize
    let wide, dense: Bool
    let text: UIContentSizeCategory
    let count: Int
  }
  private var periodLayout: PeriodLayout?
  private weak var periodRow: UIStackView?
  private weak var periodMetadata: UIStackView?
  private weak var headerClock: UILabel?
  private var pending: DispatchWorkItem?
  private var visible = false
  private var lastRender = -Double.infinity
  private var nightTimer: Timer?
  private var rotation = FanMotion()
  private var traceColors: [String: Int] = [:]

  private var tabIndex = 0
  private var needsContent = true

  func attach(to tabs: DashboardTabs, sharing owner: DashboardController, page: Int) {
    systemTabs = tabs
    tabIndex = page
    if self !== owner { monitor = owner.monitor }
  }

  func discardContent() {
    guard isViewLoaded else { return }
    machineCards.removeAll()
    updateAnalysis = nil
    pending?.cancel()
    pending = nil
    board.arrangedSubviews.forEach { $0.removeFromSuperview() }
    detail.arrangedSubviews.forEach { $0.removeFromSuperview() }
    needsContent = true
  }

  func resume(from previous: DashboardController) {
    previous.nightTimer?.invalidate()
    previous.pending?.cancel()
    previous.pending = nil
    active = previous.active
    let wasNight = night
    night = false
    if selectedGPU != previous.selectedGPU {
      selectedGPU = previous.selectedGPU
      needsContent = true
    }
    let refreshActions = paused != previous.paused || wasNight || filter != previous.filter
    paused = previous.paused
    filter = previous.filter
    loadViewIfNeeded()
    let old = selected
    syncPicker()
    selector.select(previous.selected)
    syncRanges()
    let interval = min(previous.ranges.selectedSegmentIndex, ranges.numberOfSegments - 1)
    needsContent = needsContent || refreshActions || old != selected || ranges.selectedSegmentIndex != interval
    ranges.selectedSegmentIndex = interval
    if refreshActions { refreshBar() }
    scroll.setContentOffset(.zero, animated: false)
    surface.detail.setContentOffset(.zero, animated: false)
  }

  override func loadView() { view = surface }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Palette.bg
    surface.changed = { [weak self] in self?.schedule() }
    for (pane, content) in [(surface.primary, board), (surface.detail, detail)] {
      pane.delegate = self
      content.translatesAutoresizingMaskIntoConstraints = false
      pane.addSubview(content)
      let area = pane.contentLayoutGuide
      NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 12),
        content.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -12),
        content.topAnchor.constraint(equalTo: area.topAnchor, constant: 6),
        content.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -12),
        content.widthAnchor.constraint(equalTo: pane.frameLayoutGuide.widthAnchor, constant: -24),
      ])
    }
    pages.selectedSegmentIndex = tabIndex
    surface.overview = tabIndex == 0
    ranges.selectedSegmentIndex = 1
    selector.menuChanged = menuChanged
    selector.addTarget(self, action: #selector(change(_:)), for: .valueChanged)
    syncPicker()
    for c in [pages, ranges] {
      c.selectedSegmentTintColor = UIColor(red: 0.20, green: 0.225, blue: 0.26, alpha: 1)
      c.setTitleTextAttributes(
        [.font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: Palette.muted],
        for: .normal)
      c.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
      c.addTarget(self, action: #selector(change(_:)), for: .valueChanged)
      c.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
    }
    if tabIndex == 0 {
      monitor.changed = { [weak self] in
        guard let self else { return }
        (self.systemTabs?.current ?? self).schedule(sample: true)
      }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(render),
      name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(render),
      name: UIContentSizeCategory.didChangeNotification, object: nil)
  }

  func setActive(_ value: Bool) {
    active = value
    monitor.setActive(value && !paused)
    updateNightTimer()
    if value { schedule(sample: true) }
  }

  private func updateNightTimer() {
    nightTimer?.invalidate()
    if active && night {
      nightTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
        if self?.night == true { self?.render() }
      }
    }
  }

  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    surface.layoutIfNeeded()
    if needsContent || renderedLayout != surface.layout || renderedText != traitCollection.preferredContentSizeCategory {
      visible = true
      UIView.performWithoutAnimation { render() }
      visible = false
    }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    visible = true
    schedule(sample: true)
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    visible = false
    pending?.cancel()
    pending = nil
  }

  // On the cover screen these pages show just one machine or the event list.
  // Ignore unrelated model polling and other hosts' readings, but keep global
  // online counts and status changes live. Split layouts show more than one host.
  private struct Snapshot: Equatable {
    let layout: PanelLayout?
    let available: Int
    let id: String
    let label: String
    let sample, attempt, event: Date?
    let collector: Double?
    let wsl: String
    let events: Int
  }
  private var renderedSample: Snapshot?
  private var renderedRevision: UInt64?
  private var renderedLayout: PanelLayout?
  private var renderedText: UIContentSizeCategory?
  private var deferredRefresh = false
  private var periodInteractionUntil: CFTimeInterval = 0
  private func sampleIdentity() -> Snapshot? {
    guard compact, !split, !night else { return nil }
    let available = hosts.filter(\.available).count
    switch pages.selectedSegmentIndex {
    case 1:
      let host = hostState(selected)
      return Snapshot(layout: surface.layout, available: available, id: selected.id, label: host.label,
                      sample: host.last, attempt: host.cpu.points.last?.time, event: nil,
                      collector: host.collector.sample?.uptime, wsl: host.wslStatus, events: 0)
    case 3 where monitor.alerts.isEmpty:
      return Snapshot(layout: surface.layout, available: available, id: "", label: "",
                      sample: nil, attempt: nil, event: monitor.events.first?.date,
                      collector: nil, wsl: "", events: monitor.events.count)
    default: return nil
    }
  }
  private var needsSampleRefresh: Bool {
    if needsContent || renderedLayout != surface.layout || renderedText != traitCollection.preferredContentSizeCategory { return true }
    guard renderedRevision != monitor.revision else { return false }
    guard let renderedSample else { return true }
    return sampleIdentity() != renderedSample
  }

  private func schedule(sample: Bool = false) {
    guard visible, pending == nil else { return }
    if sample && !needsSampleRefresh { return }
    // Keep all samples. Coalesce independent host updates before rebuilding UIKit.
    let now = CACurrentMediaTime()
    let delay = sample ? max(0.08, lastRender + 0.60 - now, periodInteractionUntil - now) : 0.08
    let work = DispatchWorkItem { [weak self] in
      self?.pending = nil
      guard let self, self.active, self.visible else { return }
      if sample && (self.ranges.isTracking || CACurrentMediaTime() < self.periodInteractionUntil) {
        self.schedule(sample: true)
        return
      }
      if [self.scroll, self.surface.detail].contains(where: { $0.isTracking || $0.isDecelerating }) {
        self.deferredRefresh = true
        return
      }
      if !sample || self.needsSampleRefresh { self.render() }
    }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
    if !decelerate && deferredRefresh { schedule() }
  }

  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
    if deferredRefresh { schedule() }
  }

  // Leave the picker, navigation controls and scroll view mounted when switching
  // machines. Reuse only unmodified cards from the same layout and time window.
  private struct MachineCard {
    let sample: Snapshot
    let created: CFTimeInterval
    let content: UIView
  }
  private var machineCards: [String: MachineCard] = [:]
  private weak var mountedCard: UIView?

  private func machineContent() -> UIView {
    let host = selected
    var items = [accessActions(host), group([hostPanel(host), historyPanel(host)])]
    if hasGPUCard(host) {
      items.append(group([gpuPanel(host), detailsPanel(host)]))
    } else {
      items.append(detailsPanel(host))
    }
    return column(items + diagnostics(), gap: board.spacing)
  }

  private func mountMachine(_ sample: Snapshot) {
    let time = CACurrentMediaTime()
    let view: UIView
    if let entry = machineCards[sample.id], entry.sample == sample, time - entry.created < 5 {
      view = entry.content
    } else {
      view = machineContent()
      if machines.count <= 3 && (hostState(selected).collector.sample?.containers?.count ?? 0) <= 32 {
        machineCards[sample.id] = MachineCard(sample: sample, created: time, content: view)
      }
    }
    if mountedCard !== view {
      mountedCard?.removeFromSuperview()
      add(view)
      mountedCard = view
    }
    renderedSample = sample
    renderedRevision = monitor.revision
  }

  private weak var analysisView: UIView?
  private var updateAnalysis: ((DashboardController) -> Bool)?

  private func changePeriod() {
    // Hidden machine cards still refer to the old interval. The visible one
    // stays mounted and receives its new series in place.
    machineCards.removeAll()
    func refresh(_ view: UIView) -> Bool {
      if let plot = view as? Plot { return plot.changePeriod?(self, plot) ?? false }
      guard let stack = view as? UIStackView else { return true }
      return stack.arrangedSubviews.allSatisfy(refresh)
    }
    guard refresh(board), refresh(detail) else { render(); return }
    if updateAnalysis?(self) == false {
      // A model can appear only in the longer window. Replace just the
      // historical table, including transitions to or from an empty list.
      analysisView?.removeFromSuperview()
      if let table = analysisPanel() {
        let pane = split && surface.layout?.kind != .tabletop ? detail : board
        pane.addArrangedSubview(table)
      }
    }
  }

  @objc private func change(_ control: UIControl) {
    if control === ranges {
      // Let UIKit finish the control animation before the next live refresh.
      periodInteractionUntil = CACurrentMediaTime() + 0.45
      changePeriod()
      return
    }
    if control === selector, pages.selectedSegmentIndex == 1, compact, !split,
       mountedCard?.superview === board, let next = sampleIdentity(),
       next.available == renderedSample?.available, renderedLayout == surface.layout {
      UIView.performWithoutAnimation { mountMachine(next) }
      return
    }
    if control == pages {
      scroll.setContentOffset(.zero, animated: false)
      surface.overview = pages.selectedSegmentIndex == 0
      surface.layoutIfNeeded()
    }
    surface.detail.setContentOffset(.zero, animated: false)
    render()
  }

  private func showSettings() {
    let controller = SettingsController(demo: monitor.demo) { [weak self] demo in
      guard let self else { return }
      self.paused = false
      self.filter = .all
      self.systemTabs?.discardInactivePages()
      self.monitor.configure(demo: demo)
      self.syncPicker()
      self.monitor.setActive(self.active)
      self.render()
    }
    controller.retentionChanged = { [weak self] hours in
      self?.systemTabs?.discardInactivePages()
      self?.monitor.setRetention(hours)
      self?.render()
    }
    present(UINavigationController(rootViewController: controller), animated: true)
  }

  private func togglePause() {
    paused.toggle()
    monitor.setActive(active && !paused)
    refreshBar()
    render()
  }

  private func terminalMenu() -> UIMenu {
    UIMenu(title: L("Abrir terminal SSH"), children: machines.map { machine in
      UIAction(title: machine.title, image: UIImage(systemName: "terminal")) { [weak self] _ in
        self?.openTerminal(machine)
      }
    })
  }

  private func desktopMenu() -> UIMenu {
    UIMenu(title: L("Tela remota"), image: UIImage(systemName: "desktopcomputer"), children: machines.map { machine in
      UIAction(title: machine.title, image: UIImage(systemName: "desktopcomputer")) { [weak self] _ in
        self?.openTerminal(machine, desktop: true)
      }
    })
  }

  private func openTerminal(_ machine: Machine, desktop: Bool = false) {
    let setup = TerminalLock(machine: machine, preview: monitor.demo, desktop: desktop)
    let navigation = UINavigationController(rootViewController: setup)
    navigation.view.tintColor = Palette.mint
    navigation.modalPresentationStyle = .fullScreen
    present(navigation, animated: true)
  }

  func refreshBar() {
    guard systemTabs != nil else { return }
    let item = navigationItem
    let pause = UIBarButtonItem(primaryAction: UIAction(title: paused ? L("Retomar") : L("Pausar"),
      image: UIImage(systemName: paused ? "play.fill" : "pause.fill")) { [weak self] _ in self?.togglePause() })
    let terminal = UIBarButtonItem(title: "Terminal", image: UIImage(systemName: "terminal"),
      primaryAction: nil, menu: terminalMenu())
    let desktop = UIBarButtonItem(title: L("Tela remota"), image: UIImage(systemName: "desktopcomputer"),
      primaryAction: nil, menu: desktopMenu())
    let more = UIBarButtonItem(title: L("Mais"), image: UIImage(systemName: "ellipsis.circle"),
      primaryAction: nil, menu: UIMenu(children: [
        UIAction(title: L("Configurar"), image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in self?.showSettings() },
        UIAction(title: self.night ? L("Voltar ao painel") : L("Modo noturno"), image: UIImage(systemName: "moon")) {
          [weak self] _ in guard let self else { return }
          self.setNight(!self.night)
        },
      ]))
    #if compiler(>=6.4)
    if #available(iOS 27.1, macCatalyst 27.1, *) {
      item.verticalBarCompressionBehavior = .prefersTabBar
      for action in [desktop, terminal, pause, more] { action.axisBehavior = .verticalPreferred }
      desktop.visibilityPriority = .high
      terminal.visibilityPriority = .high
      pause.visibilityPriority = .low
    }
    #endif
    item.rightBarButtonItems = [desktop, terminal, pause, more]
  }

  private func accessActions(_ machine: Machine) -> UIView {
    line([accessButton(machine, desktop: false), accessButton(machine, desktop: true)], even: true)
  }

  private func accessButton(_ machine: Machine, desktop: Bool) -> UIView {
    var config = UIButton.Configuration.tinted()
    config.title = desktop ? L("Tela") : "Terminal"
    config.image = UIImage(systemName: desktop ? "desktopcomputer" : "terminal")
    config.imagePadding = 8
    config.baseForegroundColor = Palette.mint
    config.cornerStyle = .medium
    let control = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
      self?.openTerminal(machine, desktop: desktop)
    })
    control.titleLabel?.adjustsFontSizeToFitWidth = true
    control.accessibilityLabel = (desktop ? L("Tela remota de ") : L("Terminal de ")) + machine.title
    control.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return control
  }

  private func setNight(_ enabled: Bool) {
    night = enabled
    updateNightTimer()
    surface.detail.contentOffset = .zero
    refreshBar()
    scroll.setContentOffset(.zero, animated: false)
    render()
  }

  private func add(_ item: UIView) { board.addArrangedSubview(item) }
  private func group(_ views: [UIView]) -> UIView {
    wide ? rows(views) : column(views, gap: coverOverview ? 6 : 10)
  }

  @objc private func render() {
    guard isViewLoaded, visible, !menuOpen else { return }
    syncRanges()
    // Retain the native indicator, hit testing and VoiceOver behavior.
    let speed: Float = UIAccessibility.isReduceMotionEnabled ? 1 : 2
    if ranges.layer.speed != speed { ranges.layer.speed = speed }
    pending?.cancel()
    pending = nil
    machineCards.removeAll()
    mountedCard = nil
    updateAnalysis = nil
    needsContent = false
    lastRender = CACurrentMediaTime()
    syncPicker()
    deferredRefresh = false
    renderedLayout = surface.layout
    renderedText = traitCollection.preferredContentSizeCategory
    renderedRevision = monitor.revision
    renderedSample = sampleIdentity()
    let available = hosts.filter(\.available).count
    let source = monitor.demo ? L("Simulação") : L("Conexões")
    let docked = systemTabs == nil && compact && surface.tabBar.frame.height > 0
    surface.tabBar.isHidden = night || !docked
    let next = night || systemTabs != nil ? nil : NavigationState(
      size: scroll.bounds.size, page: pages.selectedSegmentIndex, paused: paused,
      docked: docked, wide: wide, dense: dense, split: split, text: traitCollection.preferredContentSizeCategory)
    let rebuildHeader = navigationState != next
    if rebuildHeader {
      navigationRows = 0
      navigationState = next
      surface.tabBar.subviews.forEach { $0.removeFromSuperview() }
    }
    let layout = PeriodLayout(size: scroll.bounds.size, wide: wide, dense: dense,
                              text: traitCollection.preferredContentSizeCategory, count: ranges.numberOfSegments)
    let keepPeriod = !night && !rebuildHeader && surface.layout?.kind != .tabletop
      && periodLayout == layout && periodRow?.superview === board && periodMetadata != nil
    if !keepPeriod {
      periodRow = nil
      periodMetadata = nil
      periodLayout = nil
    }
    board.arrangedSubviews.dropFirst(navigationRows + (keepPeriod ? 1 : 0)).forEach { $0.removeFromSuperview() }
    detail.arrangedSubviews.forEach { $0.removeFromSuperview() }
    board.spacing = dense ? 7 : 10
    if surface.layout?.kind == .tabletop {
      renderDesk(available: available, source: source)
      return
    }
    if night {
      let time = label(
        Date().formatted(date: .omitted, time: .shortened), 65, Palette.muted, .medium)
      time.textAlignment = .center
      let spacer = UIView()
      spacer.heightAnchor.constraint(equalToConstant: max(12, scroll.bounds.height * 0.16))
        .isActive =
        true
      add(spacer)
      add(time)
      let heading = label(source + (paused ? L(" · Pausado") : ""), 14, Palette.muted)
      heading.textAlignment = .center
      add(heading)
      add(
        group(
          machines.map { m in
            let h = hostState(m)
            let l = label("\(m.title) · \(h.label)", 16, h.available ? Palette.mint : .systemOrange)
            l.textAlignment = .center
            return l
          }))
      add(button(L("Voltar ao painel")) { [weak self] in self?.setNight(false) })
      return
    }
    if rebuildHeader && next != nil {
      addCustomNavigation(docked: docked)
      navigationRows = board.arrangedSubviews.count
    }
    headerClock?.text = stamp(Date())
    let latest = hosts.compactMap(\.last).max()
    let online = status(
      paused ? L("Pausado") : "\(available)/\(machines.count) online",
      paused ? .systemOrange : available > 0 ? Palette.mint : Palette.muted)
    let services = ModelOverview(hosts).online
    var meta: [UIView] = [online]
    if wide {
      meta.append(
        single(
          onlyWindows
            ? (windowsHost.flatMap { hostState($0).wslMemory } != nil ? L("WSL ativo") : L("WSL · sem leitura"))
            : services == 1 ? L("1 serviço online") : L("%@ serviços online", services), 12, Palette.muted)
      )
      if let latest { meta.append(single(L("Atualizado às ") + stamp(latest), 12, Palette.muted)) }
    }
    let mode = UIButton(type: .system)
    mode.tintColor = Palette.muted
    mode.setTitle("  " + source + "  ﹀", for: .normal)
    mode.titleLabel?.font = .systemFont(ofSize: 12)
    mode.setImage(
      UIImage(
        systemName: "slider.horizontal.3",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 11)), for: .normal)
    mode.addAction(UIAction { [weak self] _ in self?.showSettings() }, for: .touchUpInside)
    meta.append(wide ? mode : single(source, 12, Palette.muted))
    meta.append(UIView())
    if wide && !dense { meta.append(single(L("Histórico"), 12, Palette.muted)) }
    updatePeriodRow(meta, layout: layout)
    if monitor.machines.count >= 7 { add(filterButton()) }
    if pages.selectedSegmentIndex == 0, let banner = alertBanner() { add(banner) }
    if available == 0 && !monitor.demo {
      add(button(L("Configurar máquinas")) { [weak self] in self?.showSettings() })
    }
    if split {
      switch pages.selectedSegmentIndex {
      case 0, 1:
        add(summary())
        add(activityPanel())
        detail.addArrangedSubview(hostPanel(selected))
        detail.addArrangedSubview(accessActions(selected))
        if hasGPUCard(selected) { detail.addArrangedSubview(gpuPanel(selected)) }
        detail.addArrangedSubview(historyPanel(selected))
        detail.addArrangedSubview(
          pages.selectedSegmentIndex == 1 ? detailsPanel(selected) : modelsPanel())
        if pages.selectedSegmentIndex == 1 { diagnostics().forEach { detail.addArrangedSubview($0) } }
      case 2:
        add(modelsPanel())
        detail.addArrangedSubview(tokenPanel())
        if let analysis = analysisPanel() { detail.addArrangedSubview(analysis) }
      default:
        add(eventsPanel())
        detail.addArrangedSubview(summary())
      }
      return
    }
    switch pages.selectedSegmentIndex {
    case 0:
      if onlyWindows, let windowsHost {
        windowsOverview(windowsHost)
        return
      }
      if compact {
        let overview = ModelOverview(hosts)
        let gpu = gpuHost ?? selected
        let tokens = overview.rate
        let summary = line([
          single("Σ  " + number(tokens, " tok/s"), 13, Palette.muted), UIView(),
          single(L("Fila  ") + (overview.queue.map(String.init) ?? "—"), 13, Palette.muted), UIView(),
          single((hostState(gpu).reading?.devices.first.map { _ in
            let cards = hostState(gpu).reading?.devices ?? []
            return cards.count > 1 ? "\(cards.count) GPUs" : titleForGPU(gpu, cards)
          } ?? gpu.gpuName?.replacingOccurrences(of: "GeForce ", with: "") ?? "GPU")
            + "  " + number(hostState(gpu).reading?.gpuC, " °C"), 13, Palette.muted),
        ])
        add(summary)
      }
      add(group(machines.map(hostPanel)))
      let activity = activityPanel()
      if let gpuHost {
        let gpu = gpuPanel(gpuHost)
        if wide {
          let pair = line([activity, gpu], gap: 10)
          pair.alignment = .fill
          activity.widthAnchor.constraint(equalTo: gpu.widthAnchor, multiplier: 1.47).isActive = true
          add(pair)
        } else {
          add(activity)
          add(gpu)
        }
      } else {
        add(activity)
      }
      add(modelsPanel())
      let footer = single(
        monitor.demo
          ? L("Dados simulados · Atualização a cada 2 s") : L("Conexões · Histórico da sessão"), 12,
        Palette.muted)
      add(line([footer, UIView(), link(L("Eventos recentes")) { [weak self] in self?.open(3) }]))
    case 1:
      if compact, let sample = renderedSample {
        add(selector)
        mountMachine(sample)
        return
      }
      if wide {
        let action = accessActions(selected)
        action.widthAnchor.constraint(equalToConstant: 266).isActive = true
        add(line([selector, action]))
      } else {
        add(selector)
        add(accessActions(selected))
      }
      add(group([hostPanel(selected), historyPanel(selected)]))
      if hasGPUCard(selected) {
        add(group([gpuPanel(selected), detailsPanel(selected)]))
      } else {
        add(detailsPanel(selected))
      }
      diagnostics().forEach { add($0) }
    case 2:
      add(modelsPanel())
      add(tokenPanel())
      if let analysis = analysisPanel() { add(analysis) }
    default: add(eventsPanel())
    }
  }

  private func updatePeriodRow(_ meta: [UIView], layout: PeriodLayout) {
    if let metadata = periodMetadata {
      // In the single-line layout the selector is the last item in this stack.
      metadata.arrangedSubviews.filter { $0 !== ranges }.forEach { $0.removeFromSuperview() }
      for (index, item) in meta.enumerated() { metadata.insertArrangedSubview(item, at: index) }
      return
    }
    let condensed = wide && scroll.bounds.width >= 760 && scroll.bounds.width < 965
    for index in 0..<ranges.numberOfSegments {
      let target: CGFloat = condensed ? (index < 3 ? 48 : 39) : 0
      if ranges.widthForSegment(at: index) != target { ranges.setWidth(target, forSegmentAt: index) }
    }
    let stacked = scroll.bounds.width < (wide ? 760 : 630)
      || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    let metadata = line(meta, gap: stacked ? 8 : (wide ? 13 : 7))
    let row: UIStackView
    if stacked {
      row = column([metadata, ranges], gap: 4)
    } else {
      metadata.addArrangedSubview(ranges)
      row = metadata
    }
    add(row)
    periodMetadata = metadata
    periodRow = row
    periodLayout = layout
  }

  private func addCustomNavigation(docked: Bool) {
    let brandTitle = single("GrumpyLab", scroll.bounds.width < 350 ? 16 : 20, .white, .semibold)
    brandTitle.minimumScaleFactor = 0.5
    // Reserve a complete word even on portrait tablets with all five controls.
    let titleWidth = brandTitle.widthAnchor.constraint(greaterThanOrEqualToConstant: wide ? 95 : 78)
    titleWidth.priority = UILayoutPriority(999)
    titleWidth.isActive = true
    brandTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let logo = brandMark()
    logo.setContentCompressionResistancePriority(.required, for: .horizontal)
    let identity = line([logo, brandTitle], gap: wide && dense ? 5 : 8)
    let terminal = button("Terminal", symbol: "terminal") {}
    terminal.menu = terminalMenu()
    terminal.showsMenuAsPrimaryAction = true
    let desktop = button(L("Tela remota"), symbol: "desktopcomputer") {}
    desktop.menu = desktopMenu()
    desktop.showsMenuAsPrimaryAction = true
    let compact = !wide && scroll.bounds.width < 410
    if compact {
      terminal.menu = UIMenu(children: [desktopMenu(), terminalMenu()])
      terminal.setImage(UIImage(systemName: "desktopcomputer"), for: .normal)
      terminal.accessibilityLabel = L("Tela e terminal")
    }
    let controls = (compact ? [terminal] : [desktop, terminal]) + [
      button(paused ? L("Retomar") : L("Pausar"), symbol: paused ? "play.fill" : "pause.fill") { [weak self] in
        self?.togglePause()
      },
      button(L("Modo noturno"), symbol: "moon") { [weak self] in self?.setNight(true) },
      button(L("Configurar"), symbol: "slider.horizontal.3") { [weak self] in self?.showSettings() },
    ]

    for c in controls {
      c.configuration?.baseForegroundColor = Palette.muted
      c.configuration?.preferredSymbolConfigurationForImage = .init(pointSize: 15)
    }
    if wide {
      let nav = tabs(bottom: false)
      let time = single(stamp(Date()), 13, .white, .semibold)
      headerClock = time
      time.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
      let left = UIView()
      let right = UIView()
      let header = line([identity, left, nav, right] + (dense ? [] : [time]) + controls, gap: 3)
      left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
      add(column([header, rule()], gap: 0))
      board.setCustomSpacing(dense ? 2 : 4, after: board.arrangedSubviews.last!)
    } else {
      let header = line([identity, UIView()] + (scroll.bounds.width < 345 ? [controls[0]] + Array(controls.suffix(2)) : controls), gap: 3)
      add(column([header, rule()], gap: 2))
      if docked {
        let nav = column([rule(), tabs(bottom: true)], gap: 0)
        nav.frame = surface.tabBar.bounds
        nav.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.tabBar.addSubview(nav)
      } else if split {
        let navigation = tabs(bottom: true)
        navigation.heightAnchor.constraint(equalToConstant: 49).isActive = true
        add(navigation)
      } else {
        pages.setTitle(scroll.bounds.width < 375 ? L("Geral") : L("Visão geral"), forSegmentAt: 0)
        pages.setTitle(scroll.bounds.width < 375 ? "Hosts" : L("Máquinas"), forSegmentAt: 1)
        add(pages)
      }
    }
  }

  private func open(_ page: Int, machine: Machine? = nil) {
    if let machine { selector.select(machine) }
    if let systemTabs { systemTabs.showPage(page) } else { selectPage(page) }
  }

  func selectPage(_ page: Int) {
    if night { night = false }
    pages.selectedSegmentIndex = page
    change(pages)
  }

  private func tabs(bottom: Bool) -> UIView {
    let icons = Self.sections.map(\.symbol)
    let items = (0..<4).map { i -> UIView in
      let active = pages.selectedSegmentIndex == i
      let tint = active ? Palette.mint : Palette.muted
      var config = UIButton.Configuration.plain()
      config.titleLineBreakMode = .byTruncatingTail
      config.baseForegroundColor = active && !bottom ? .white : tint
      let pad: CGFloat = bottom ? 1 : dense ? 2 : 5
      config.contentInsets = .init(top: 3, leading: pad, bottom: 3, trailing: pad)
      if bottom || scroll.bounds.width >= 820 {
        config.image = UIImage(
          systemName: icons[i],
          withConfiguration: UIImage.SymbolConfiguration(pointSize: bottom ? 17 : 13))?
          .withTintColor(tint, renderingMode: .alwaysOriginal)
        config.imagePlacement = bottom ? .top : .leading
        config.imagePadding = bottom || dense ? 4 : 6
      }
      let name = Self.sections[i].title
      var title = AttributedString(name)
      title.font = UIFont.systemFont(ofSize: bottom ? 11.5 : 14, weight: .medium)
      config.attributedTitle = title
      let btn = UIButton(
        configuration: config, primaryAction: UIAction { [weak self] _ in self?.open(i) })
      if active { btn.accessibilityTraits.insert(.selected) }
      btn.titleLabel?.adjustsFontSizeToFitWidth = true
      btn.titleLabel?.minimumScaleFactor = 0.8
      btn.titleLabel?.numberOfLines = 1
      if bottom { return btn }
      btn.heightAnchor.constraint(greaterThanOrEqualToConstant: dense ? 36 : 40).isActive = true
      let withIcon = scroll.bounds.width >= 820
      let widths: [CGFloat] = withIcon
        ? (scroll.bounds.width < 860 ? [111, 99, 90, 85] : [116, 108, 99, 95])
        : [90, 84, 75, 72]
      btn.widthAnchor.constraint(greaterThanOrEqualToConstant: widths[i]).isActive = true
      return column([btn, rule(color: active ? Palette.mint : .clear, thickness: 2)], gap: 0)
    }
    return line(items, even: bottom, gap: bottom ? 0 : 4)
  }

  private func link(_ title: String, action: @escaping () -> Void) -> UIButton {
    let b = UIButton(type: .system)
    b.setTitle(title + "  ›", for: .normal)
    b.setTitleColor(Palette.muted, for: .normal)
    b.titleLabel?.font = .systemFont(ofSize: 13)
    b.addAction(UIAction { _ in action() }, for: .touchUpInside)
    b.accessibilityLabel = title
    return b
  }

  private func panel(_ views: [UIView], gap: CGFloat = 7) -> UIStackView {
    let card = surfacePanel(views, gap: gap)
    let h: CGFloat = dense ? 10 : 14
    let v: CGFloat = dense ? 7 : 11
    card.directionalLayoutMargins = .init(top: v, leading: h, bottom: v, trailing: h)
    return card
  }

  private func alertBanner() -> UIView? {
    let alerts = monitor.alerts
    guard let (machine, alert) = alerts.first else { return nil }
    let count = alerts.count == 1 ? L("1 alerta") : L("%@ alertas", alerts.count)
    let title = machine.shortTitle + " · " + alert.description
    let strip = panel([line([glyph("exclamationmark.triangle.fill", .systemOrange, 15),
                             label(title, 14, .white, .semibold), UIView(), link(count) { [weak self] in self?.open(3) }])])
    let touch = UITapGestureRecognizer(target: self, action: #selector(showAlerts))
    strip.addGestureRecognizer(touch)
    strip.isAccessibilityElement = true
    strip.accessibilityTraits = .button
    strip.accessibilityLabel = count + " · " + title
    return strip
  }

  @objc private func showAlerts() { open(3) }

  private func eventsPanel() -> UIView {
    let alerts = monitor.alerts
    var views: [UIView] = []
    if !alerts.isEmpty {
      views.append(line([glyph("exclamationmark.triangle.fill", .systemOrange),
        label(L("Alertas ativos"), 17, .white, .semibold), UIView(), single(String(alerts.count), 15, .systemOrange)]))
      for (machine, alert) in alerts {
        views.append(rule())
        let name = label(machine.title + " · " + alert.description, 15, .white, .semibold)
        let row = line([name, UIView()])
        if let limit = alert.threshold { row.addArrangedSubview(label(limit, 13, Palette.muted)) }
        views.append(row)
        views.append(label(L("Desde %@", stamp(alert.since)), 13, Palette.muted))
      }
      views.append(rule())
    }
    views.append(label(L("Eventos da sessão"), 17, .white, .semibold))
    if monitor.events.isEmpty { views.append(label(L("Sem eventos"))) }
    for event in monitor.events {
      let text = label(event.date.formatted(date: .omitted, time: .standard) + "   " + event.text, 14,
                       event.change == nil ? Palette.muted : .white)
      switch event.change {
      case .opened: views.append(line([glyph("exclamationmark.circle", .systemOrange), text]))
      case .recovered: views.append(line([glyph("checkmark.circle", Palette.mint), text]))
      case nil: views.append(text)
      }
    }
    return surfacePanel(views, gap: 13)
  }

  private func summary() -> UIView {
    column(machines.map { hostPanel($0, summary: true) }, gap: 8)
  }

  private func hostPanel(_ m: Machine) -> UIView { hostPanel(m, summary: false) }

  private func hostPanel(_ m: Machine, summary: Bool) -> UIView {
    let h = hostState(m)
    let r = h.reading
    let narrow = dense || summary || scroll.bounds.width < 360
    let memoryText = r?.capacity.map { " · \(number($0)) GiB" } ?? ""
    let caption = r?.hardware?.cpu.map { $0 + memoryText }
      ?? (m.isWindows ? "Windows · WSL 2" : m.chip + memoryText)
    let heading = column(
      [
        single(m.title, narrow ? 15 : 17, .white, .semibold),
        single(caption, narrow ? 11 : 12, Palette.muted),
      ], gap: 2)
    let state = status(
      h.label,
      h.available ? Palette.mint : h.label == L("Sem configuração") ? Palette.muted : .systemOrange)
    let header = line(
      [computer(m, online: h.available, small: narrow), heading, UIView(), state],
      gap: narrow ? 5 : 9)
    if compact && pages.selectedSegmentIndex == 0 {
      header.addArrangedSubview(glyph("chevron.right", Palette.muted, 10))
    }
    let memory = ratio(r?.ram, r?.capacity)
    let used = r?.ram == nil ? "—" : number(r?.ram) + " / " + number(r?.capacity) + " GiB"
    let cpu = Plot(
      [(h.cpu, Palette.mint)], minutes: min(5, minutes), unit: "%", height: narrow ? 14 : 18,
      smallChart: true, end: h.last ?? Date())
    cpu.changePeriod = { owner, chart in
      let latest = owner.hostState(m)
      chart.update([(latest.cpu, Palette.mint)], minutes: min(5, owner.minutes), end: latest.last ?? Date())
      return true
    }
    let count = r?.devices.count ?? 0
    let percent = r?.fanPercent != nil || (m.isWindows && r?.fans.isEmpty != false)
    let fans = percent ? number(r?.fanPercent, "%") : number(r?.fans.max())
    let readings = [
      metric(count > 1 ? "GPU ×\(count)" : "GPU", number(r?.gpu, "%"), color: Palette.mint, size: narrow ? 14 : 15),
      metric(L("Pot. GPU"), number(r?.gpuW, " W"), size: narrow ? 14 : 15),
      metric("Temp.", number(r?.gpuC, " °C"), size: narrow ? 14 : 15),
      metric(percent ? "Fan" : L("RPM máx."), fans, size: narrow ? 14 : 15),
    ]
    var views: [UIView] = [
      header, readout("CPU", cpu, number(r?.cpu, "%"), dense: narrow),
      readout(L("Memória"), Meter(memory, Palette.blue), used, dense: narrow),
    ]
    if !summary {
      views.append(
        readout(L("Disco"), Meter(r?.disk, Palette.lilac), number(r?.disk, "%"), dense: narrow))
    }
    views.append(metrics(readings))
    if !summary && !coverOverview {
      let pad = UIView()
      let middle = UIView()
      let net = line(
        [
          glyph("wifi", Palette.muted, 11), pad,
          glyph("arrow.down", Palette.blue, 11), single(rate(h.rx), 12, .white, .medium),
          middle, glyph("arrow.up", Palette.lilac, 11), single(rate(h.tx), 12, .white, .medium),
        ], gap: 5)
      pad.widthAnchor.constraint(equalTo: middle.widthAnchor).isActive = true
      views += [rule(), net]
    }
    if m.isWindows && !monitor.demo && !h.wslStatus.isEmpty && !summary && !coverOverview
      && (!onlyWindows || !wide || pages.selectedSegmentIndex != 0)
    {
      views.append(single(wslLabel(h), 12, Palette.muted))
    }
    if !h.available, let last = h.last {
      views.append(single(L("Última leitura ") + stamp(last), 12, Palette.muted))
    }
    let card = panel(views, gap: narrow ? 4 : 7)
    if summary && selected == m { card.layer.borderColor = Palette.mint.cgColor }
    if pages.selectedSegmentIndex == 0 || summary {
      let action = UIButton(type: .custom)
      action.accessibilityLabel =
        L("%@, %@, CPU %@, memória %@, disco %@, GPU %@, %@, %@, ventoinha %@ %@, entrada %@, saída %@, %@", m.title, h.label, number(r?.cpu,"%"), used, number(r?.disk,"%"), number(r?.gpu,"%"), number(r?.gpuW," W"), number(r?.gpuC," °C"), fans, percent ? "":"RPM", rate(h.rx), rate(h.tx), m.isWindows ? wslLabel(h):"")
      if summary && selected == m { action.accessibilityTraits.insert(.selected) }
      for v in views { v.accessibilityElementsHidden = true }
      action.addAction(
        UIAction { [weak self] _ in
          guard let self else { return }
          if self.split && self.pages.selectedSegmentIndex != 3 {
            self.selector.select(m)
            self.change(self.selector)
          } else {
            self.open(1, machine: m)
          }
        }, for: .touchUpInside)
      action.translatesAutoresizingMaskIntoConstraints = false
      card.addSubview(action)
      NSLayoutConstraint.activate([
        action.leadingAnchor.constraint(equalTo: card.leadingAnchor),
        action.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        action.topAnchor.constraint(equalTo: card.topAnchor),
        action.bottomAnchor.constraint(equalTo: card.bottomAnchor),
      ])
    }
    return card
  }

  private func rate(_ n: Double?) -> String {
    guard let n else { return "—" }
    return n > 0 && n < 0.1 ? number(n * 1000, " kB/s", digits: 1) : number(n, " MB/s", digits: 1)
  }

  private func ratio(_ amount: Double?, _ total: Double?) -> Double? {
    guard let amount, let total, total > 0 else { return nil }
    return amount * 100 / total
  }

  private func wslLabel(_ h: HostViewState) -> String {
    "WSL · " + (h.wslStatus.isEmpty ? "—" : h.wslStatus.replacingOccurrences(of: ".", with: AppLanguage.decimalSeparator))
  }

  // Selection is local to this dashboard and never changes the monitored host.
  private var selectedGPU: [String: String] = [:]

  private func titleForGPU(_ target: Machine, _ cards: [GPUDevice]) -> String {
    if let first = cards.first {
      if cards.count == 1 { return first.name }
      if cards.allSatisfy({ $0.name == first.name }) { return "\(cards.count) × " + first.name }
      return "\(cards.count) GPUs"
    }
    let sensor = hostState(target).reading?.sensor
    return target.gpuName ?? (sensor == "amdgpu" ? L("GPU AMD") :
      sensor == "nvidia-smi" || monitor.demo ? L("GPU NVIDIA") : "GPU")
  }

  private func gpuPanel(_ target: Machine) -> UIView {
    let devices = hostState(target).reading?.devices ?? []
    let stack = panel([], gap: devices.count > 1 ? 6 : 5)
    stack.distribution = .equalSpacing
    var picker: UIControl?
    if devices.count > 1 {
      let current = devices.firstIndex { $0.id == selectedGPU[target.id] }.map { $0 + 1 } ?? 0
      let titles = [L("Todas")] + devices.map { "GPU \($0.index)" }
      if devices.count <= 3 && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
        let segments = UISegmentedControl(items: titles)
        segments.selectedSegmentIndex = current
        segments.selectedSegmentTintColor = UIColor(red: 0.20, green: 0.225, blue: 0.26, alpha: 1)
        segments.addAction(UIAction { [weak self, weak segments, weak stack] _ in
          guard let self, let segments, let stack else { return }
          let index = segments.selectedSegmentIndex
          guard titles.indices.contains(index) else { return }
          self.selectedGPU[target.id] = index == 0 ? nil : devices[index - 1].id
          self.periodInteractionUntil = CACurrentMediaTime() + 0.35
          // Keep the native selector mounted during its animation.
          self.fillGPU(stack, target: target, picker: segments)
        }, for: .valueChanged)
        picker = segments
      } else {
        let menu = MachineMenuButton(type: .system)
        var config = UIButton.Configuration.tinted()
        config.title = current == 0 ? L("Todas") + " · \(devices.count) GPUs" : titles[current]
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = 8
        config.baseForegroundColor = Palette.mint
        menu.configuration = config
        menu.presentationChanged = menuChanged
        menu.menu = UIMenu(children: titles.indices.map { i in
          let text = i == 0 ? titles[i] : titles[i] + " · " + devices[i - 1].name
          return UIAction(title: text, state: current == i ? .on : .off) { [weak self] _ in
            self?.selectedGPU[target.id] = i == 0 ? nil : devices[i - 1].id
            self?.schedule()
          }
        })
        menu.showsMenuAsPrimaryAction = true
        picker = menu
      }
      picker?.accessibilityLabel = L("Selecionar GPU")
    }
    fillGPU(stack, target: target, picker: picker)
    return stack
  }

  private func fillGPU(_ stack: UIStackView, target: Machine, picker: UIControl?) {
    var r = hostState(target).reading
    let devices = r?.devices ?? []
    let many = devices.count > 1
    let selection = many ? devices.first { $0.id == selectedGPU[target.id] } : nil
    let visible = selection.map { [$0] } ?? devices
    let combined = many && selection == nil
    if let selection { r?.selectGPU(selection) }
    stack.arrangedSubviews.filter { $0 !== picker }.forEach { $0.removeFromSuperview() }
    let title = single(titleForGPU(target, visible), dense ? 16 : 17, .white, .semibold)
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let heading = line([
      title, UIView(), link(target.title) { [weak self] in self?.open(1, machine: target) },
    ])
    stack.insertArrangedSubview(heading, at: 0)
    if let picker, picker.superview !== stack { stack.addArrangedSubview(picker) }
    let usage = column([
      single(combined ? L("Uso médio") : L("Uso da GPU"), 12, Palette.muted),
      single(number(r?.gpu, "%"), dense ? 29 : 34, .white, .semibold)
    ], gap: 2)
    let art = graphicsCard(
      fan: r?.fanPercent, temperature: r?.gpuC, paused: paused, motion: &rotation,
      small: dense || scroll.bounds.width < 345)
    let fan = r?.fanPercent.map { number($0, "%") } ?? number(r?.fans.max(), " RPM")
    let sensors = metrics([
      metric(combined ? L("Temp. máx.") : L("Temperatura"), number(r?.gpuC, " °C", digits: monitor.demo ? 0 : 1), size: 17),
      metric(L("Potência"), number(r?.gpuW, " W", digits: monitor.demo ? 0 : 1), size: 17),
      metric(combined ? L("Fan máx.") : L("Ventoinha"), fan, size: 17)
    ])
    let vram = (r?.vram == nil && r?.vramMax == nil) ? "—" :
      number(r?.vram, digits: 1) + " / " + number(r?.vramMax) + " GiB"
    let memory = line([single(L("Memória de vídeo"), 12, Palette.muted), UIView(),
                       single(vram, 14, .white, .bold)])
    [line([usage, UIView(), art]), sensors, memory,
     Meter(ratio(r?.vram, r?.vramMax), Palette.blue, segmented: true)].forEach(stack.addArrangedSubview)
    guard many else { return }
    if r?.hardware?.truncated == true {
      stack.addArrangedSubview(label(L("Primeiras 32 GPUs · totais indisponíveis"), 12, Palette.muted))
    }
    stack.addArrangedSubview(rule())
    let colors: [UIColor] = [Palette.mint, Palette.lilac, Palette.blue, .systemOrange, .systemPink, .systemYellow]
    let palette = visible.map { gpu -> UIColor in
      let i = devices.firstIndex { $0.id == gpu.id } ?? 0
      return i < colors.count ? colors[i] :
        UIColor(hue: (CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 1, alpha: 1)
    }
    let period = single(periodTitle, 12, Palette.muted)
    let legends = zip(visible, palette).map { card, color in
      single("GPU \(card.index)  " + number(card.load, "%"), 13, color, .medium)
    }
    for start in stride(from: 0, to: legends.count, by: 2) {
      var row: [UIView] = Array(legends.dropFirst(start).prefix(2))
      row.append(UIView())
      if start == 0 { row.append(period) }
      stack.addArrangedSubview(line(row))
    }
    let ids = visible.map(\.id)
    func series(_ owner: DashboardController, end: Date) -> [(History, UIColor)] {
      let history = owner.monitor.history
      return zip(ids, palette).map { id, color in
        (history.series(target.id, minutes: owner.minutes, end: end) { $0.deviceLoads?[id]?.mean }, color)
      }
    }
    let end = historyEnd
    let chartHeight: CGFloat = wide && pages.selectedSegmentIndex == 1 && devices.count > 3 ? 142 : 84
    let graph = Plot(series(self, end: end), minutes: minutes, unit: "%", height: chartHeight, end: end)
    graph.accessibilityValue = legends.compactMap(\.text).joined(separator: ", ")
    graph.changePeriod = { owner, chart in
      let end = owner.historyEnd
      chart.update(series(owner, end: end), minutes: owner.minutes, end: end)
      period.text = owner.periodTitle
      return true
    }
    stack.addArrangedSubview(graph)
  }

  private var processOrder = ProcessReading.Sort.cpu
  private var healthIndex = 1
  private var periodTitle: String { minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" }
  private var historyEnd: Date {
    paused ? (hosts.compactMap(\.last).max() ?? Date()) : Date()
  }

  private func duration(_ seconds: Double?) -> String {
    guard let seconds, seconds.isFinite, (0...1e10).contains(seconds) else { return "—" }
    let s = Int(seconds)
    if s >= 86400 { return "\(s / 86400)d \(s / 3600 % 24)h" }
    if s >= 3600 { return "\(s / 3600)h \(s / 60 % 60)m" }
    return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s"
  }

  private func diagnostics() -> [UIView] {
    let host = hostState(selected)
    let end = historyEnd
    let id = selected.id
    let history = monitor.history
    let data = history.summary(id, minutes: minutes, end: end)
    let connected = history.blocks.reversed().lazy.compactMap { $0.hosts[id]?.connected }.first
    let uptime = host.collector.sample?.bootSeconds
    let picker = UISegmentedControl(items: [L("Memória"), L("Temperatura"), L("Potência")])
    picker.selectedSegmentIndex = healthIndex
    picker.addAction(UIAction { [weak self, weak picker] _ in
      guard let self, let picker else { return }
      self.healthIndex = picker.selectedSegmentIndex
      self.render()
    }, for: .valueChanged)
    let charts: [(Gauge, Gauge, String, String, String)] = [
      (.ram, .disk, "RAM", L("Disco"), "%"), (.cpuC, .gpuC, "CPU", "GPU", " °C"),
      (.systemW, .gpuW, L("Sistema"), "GPU", " W")
    ]
    let (a, b, first, second, unit) = charts[healthIndex]
    func sensor(_ key: Gauge) -> History {
      history.series(id, minutes: minutes, end: end) { $0[key].mean }
    }
    func current(_ key: Gauge) -> String {
      number(host.reading.flatMap { key.read($0, rx: nil, tx: nil) }, unit)
    }
    var refreshStats: [(HostSummary) -> Void] = []
    func stats(_ name: String, _ gauge: Gauge, _ color: UIColor, _ suffix: String) -> UIView {
      let low = single(""), mean = single(""), high = single("")
      let apply: (HostSummary) -> Void = { sample in
        let s = sample[gauge]
        low.text = number(s.count > 0 ? s.low : nil, suffix)
        mean.text = number(s.mean, suffix)
        mean.textColor = suffix == "%" && (s.mean ?? 0) >= 90 ? .systemOrange : .white
        high.text = number(s.count > 0 ? s.high : nil, suffix)
      }
      apply(data)
      refreshStats.append(apply)
      return line([single(name, 14, color), low, mean, high], even: true)
    }
    let period = single(periodTitle, 13, Palette.muted)
    let available = single(number(data.available, "%", digits: 1), 15, Palette.mint, .bold)
    let last = connected.map { stamp($0) } ?? "—"
    let note = label("", 13, Palette.muted)
    func connection(_ summary: HostSummary) -> String {
      let count = summary.outages == 1 ? L("1 interrupção") : L("%@ interrupções", summary.outages)
      return L("Última conexão") + "  " + last + "   ·   " + count
    }
    note.text = connection(data)
    let plot = Plot([(sensor(a), Palette.mint), (sensor(b), Palette.lilac)], minutes: minutes,
                    unit: unit.trimmingCharacters(in: .whitespaces), height: 95, end: end)
    var rows: [UIView] = [
      line([glyph("waveform.path.ecg", Palette.mint), label(L("Saúde"), 17, .white, .semibold),
            UIView(), period]),
      metrics([column([single(L("Disponível"), 12, Palette.muted), available], gap: 2),
               metric("Uptime", duration(uptime)), metric("TCP", number(host.tcpMillis, " ms"))]),
      note,
      rule(), picker,
      line([single(first + "  " + current(a), 14, Palette.mint),
            single(second + "  " + current(b), 14, Palette.lilac), UIView()]),
      plot,
      line([single(L("Sensor"), 12, Palette.muted), single(L("Mín."), 12, Palette.muted),
            single(L("Média"), 12, Palette.muted), single(L("Pico"), 12, Palette.muted)], even: true),
      stats(first, a, Palette.mint, unit), stats(second, b, Palette.lilac, unit)
    ]
    if healthIndex == 0 {
      rows += [stats("CPU", .cpu, Palette.mint, "%"), stats("GPU", .gpu, Palette.lilac, "%")]
    }
    plot.changePeriod = { [refreshStats] owner, chart in
      let end = owner.historyEnd
      let h = owner.monitor.history
      let summary = h.summary(id, minutes: owner.minutes, end: end)
      let left = h.series(id, minutes: owner.minutes, end: end) { $0[a].mean }
      let right = h.series(id, minutes: owner.minutes, end: end) { $0[b].mean }
      chart.update([(left, Palette.mint), (right, Palette.lilac)], minutes: owner.minutes, end: end)
      period.text = owner.periodTitle
      available.text = number(summary.available, "%", digits: 1)
      note.text = connection(summary)
      refreshStats.forEach { $0(summary) }
      return true
    }
    var panels: [UIView] = [surfacePanel(rows)]
    if let list = host.collector.sample?.processes, !list.isEmpty {
      panels.append(processPanel(list))
    }
    return panels
  }

  private func processPanel(_ list: [ProcessReading]) -> UIView {
    let columns: [(ProcessReading.Sort, String)] = [(.cpu, "CPU"), (.gpu, "GPU"), (.memory, "RAM")]
    let buttons = columns.map { key, title -> UIButton in
      let button = UIButton(type: .system)
      button.setTitle(title, for: .normal)
      button.tintColor = processOrder == key ? Palette.mint : Palette.muted
      button.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
      if processOrder == key { button.accessibilityTraits.insert(.selected) }
      button.addAction(UIAction { [weak self] _ in
        self?.processOrder = key
        self?.render()
      }, for: .touchUpInside)
      return button
    }
    func row(_ name: UILabel, _ cells: [UIView]) -> UIView {
      let values = line(cells, even: true, gap: 3)
      let result = line([name, values], gap: 4)
      values.widthAnchor.constraint(equalTo: result.widthAnchor, multiplier: 0.64).isActive = true
      return result
    }
    var rows: [UIView] = [
      line([glyph("cpu", Palette.mint), label(L("Processos"), 17, .white, .semibold),
            UIView(), single(L("Agora"), 13, Palette.muted)]),
      row(single(L("Processo"), 12, Palette.muted), buttons)
    ]
    let sorted = list.sorted { ($0.value(processOrder) ?? -1) > ($1.value(processOrder) ?? -1) }
    for item in sorted.prefix(5) {
      let gib = (item.memory ?? 0) >= 1073741824
      let memory = number(item.memory.map { $0 / (gib ? 1073741824 : 1048576) },
                          gib ? " GiB" : " MiB", digits: gib ? 1 : 0)
      let cells: [UIView] = [number(item.cpu, "%"), number(item.gpu, "%"), memory].enumerated().map { i, value -> UIView in
        let amount = single(value, 14)
        amount.textAlignment = .center
        if i == 1, !item.gpuIndices.isEmpty {
          let devices = label("GPU " + item.gpuIndices.map(String.init).joined(separator: ", "), 11, Palette.muted)
          devices.textAlignment = .center
          return column([amount, devices], gap: 2)
        }
        return amount
      }
      rows += [rule(), row(single(item.name, 14, item.inference ? Palette.mint : .white), cells)]
    }
    return surfacePanel(rows)
  }

  private struct ModelKey: Equatable {
    let machine: Machine
    let model: ModelID
  }

  private func modelStats() -> [(ModelKey, Generation)] {
    let end = historyEnd
    var entries: [(ModelKey, Generation)] = []
    for machine in machines {
      let summary = monitor.history.summary(machine.id, minutes: minutes, end: end)
      for (id, value) in summary.models { entries.append((ModelKey(machine: machine, model: id), value)) }
    }
    func order(_ key: ModelKey) -> (String, String, String, String) {
      (key.model.name, key.model.service.title, key.machine.title, key.machine.id)
    }
    return entries.sorted { order($0.0) < order($1.0) }
  }

  private func analysisPanel() -> UIView? {
    let period = single(periodTitle, 13, Palette.muted)
    var rows: [UIView] = [
      line([glyph("chart.bar", Palette.mint), label(L("Desempenho por modelo"), 17, .white, .semibold),
            UIView(), period])
    ]
    let entries = modelStats()
    var bindings: [(Generation) -> Void] = []
    for (entry, value) in entries {
      let key = entry.model
      let name = key.name.isEmpty ? L("Modelo não identificado") : key.name
      let service = key.service.title + " · " + entry.machine.shortTitle
      let total = single("", 14, Palette.mint)
      let heading = single(name, 15, .white, .semibold)
      heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      let compactRow = !wide || split || scroll.bounds.width < 570
      let title = line([heading, UIView(), total])
      let source = single(service, 13, Palette.muted)
      rows += [rule()]
      if compactRow { rows += [title, source] }
      else { title.insertArrangedSubview(source, at: 1); rows.append(title) }
      let names = [L("Média"), L("Pico"), L("Gerando"), L("Ocioso"), L("GPU est.")]
      let labels = names.map { _ in single("", 15, .white, .bold) }
      let columns = zip(names, labels).map { column([single($0, 12, Palette.muted), $1], gap: 2) }
      let apply: (Generation) -> Void = { [weak self] value in
        total.text = (value.estimated ? "≈ " : "") + number(value.tokens, " tokens")
        labels[0].text = number(value.speed.mean, " tok/s")
        labels[1].text = number(value.speed.count > 0 ? value.speed.high : nil, " tok/s")
        labels[2].text = self?.duration(value.generating > 0 ? value.generating : nil)
        labels[3].text = self?.duration(value.idle > 0 ? value.idle : nil)
        labels[4].text = number(value.partialEnergy ? nil : value.wattHours, " Wh", digits: 2)
      }
      apply(value)
      bindings.append(apply)
      rows += compactRow ? [metrics(Array(columns.prefix(2))), metrics(Array(columns.dropFirst(2)))] : [metrics(columns)]
    }
    let keys = entries.map { $0.0 }
    updateAnalysis = { [bindings] owner in
      let next = owner.modelStats()
      guard keys == next.map({ $0.0 }) else { return false }
      period.text = owner.periodTitle
      for (apply, entry) in zip(bindings, next) { apply(entry.1) }
      return true
    }
    let card = entries.isEmpty ? nil : surfacePanel(rows)
    analysisView = card
    return card
  }

  private func usage(_ host: HostViewState, end: Date) -> [(History, UIColor)] {
    let h = monitor.history
    let id = host.machine.id
    return [(h.series(id, minutes: minutes, end: end, live: host.cpu) { $0[.cpu].mean }, Palette.mint),
            (h.series(id, minutes: minutes, end: end, live: host.gpu) { $0[.gpu].mean }, Palette.lilac)]
  }

  private func detailsPanel(_ m: Machine) -> UIView {
    let h = hostState(m)
    let r = h.reading
    var views: [UIView] = [label(m.title + " · " + (r?.hardware?.cpu ?? m.chip), 17, .white, .semibold)]
    if let hardware = r?.hardware {
      if let n = hardware.threads {
        views.append(label(L("%@ processadores lógicos", n), 14, Palette.muted))
      }
      for card in hardware.cards {
        views.append(rule())
        views.append(line([single("GPU \(card.index)", 13, Palette.mint, .semibold),
                           label(card.name, 14, .white, .medium)]))
        views.append(label(number(card.load, "%") + "   ·   " + number(card.temperature, " °C")
                           + "   ·   " + number(card.watts, " W"), 13, Palette.muted))
      }
    }
    if let last = h.last {
      views.append(
        label(
          L("Última leitura ") + last.formatted(date: .omitted, time: .standard), 13, Palette.muted))
    }
    if !m.isWindows {
      views.append(
        label(
          L("Potência do sistema  %@   ·   GPU  %@", number(r?.systemW," W",digits:1), number(r?.gpuW," W",digits:1))
        ))
      views.append(label(L("Temperatura da CPU  ") + number(r?.cpuC, " °C")))
      if let fans = r?.fans, !fans.isEmpty {
        for (n, rpm) in fans.enumerated() {
          views.append(label(L("Ventoinha %@   %@", n+1, number(rpm," RPM"))))
        }
      } else {
        views.append(label(L("Ventoinhas sem leitura"), 14, Palette.muted))
      }
      views.append(label(L("Fonte da GPU  ·  ") + (r?.sensor ?? "—"), 13, Palette.muted))
      if !m.isLinux && h.available && r?.systemW == nil {
        views.append(
          label(
            L("Potência, temperatura e RPM dependem dos sensores do Mac e do macmon disponível no host."),
            13, Palette.muted))
      }
    } else {
      views.append(label(wslLabel(h)))
    }
    if m.localCollector == true {
      let sample = h.collector.sample
      let rows = sample?.containers
      let status = rows.map { $0.count == 1 ? L("1 ativo") : L("%@ ativos", $0.count) }
        ?? (sample == nil ? L("Coletor sem leitura") : L("Indisponível"))
      views.append(rule())
      views.append(line([glyph("cube", Palette.mint, 16), label("Docker", 17, .white, .semibold),
                         UIView(), single(status, 13, Palette.muted)]))
      for row in rows ?? [] {
        let name = single(row.name, 14)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        views.append(line([name, UIView(), single("CPU  " + number(row.cpu, "%", digits: 1), 13, Palette.mint),
                           single(row.memory ?? "—", 13, Palette.lilac)], gap: 14))
      }
    }
    let result = surfacePanel(views)
    if wide, (r?.devices.count ?? 0) > 1 { result.distribution = .equalSpacing }
    return result
  }

  private var onlyWindows: Bool {
    guard !monitor.demo, let win = windowsHost else { return false }
    return hostState(win).last != nil && hosts.allSatisfy {
      $0.machine.id == win.id || $0.label == L("Sem configuração")
    }
  }

  private func windowsOverview(_ win: Machine) {
    let h = hostState(win)
    let r = h.reading
    let chart = historyPanel(win)
    let card = hostPanel(win)
    let graphic = gpuPanel(win)
    let net = networkPanel(h)
    if wide {
      add(group([card, graphic]))
      add(group([chart, net]))
    } else {
      add(card)
      add(graphic)
      add(chart)
      add(net)
    }
    let wsl = h.wslMemory
    func memory(_ name: String, _ used: Double?, _ capacity: Double?, _ color: UIColor) -> UIView {
      let value =
        used == nil ? "—" : number(used, digits: 1) + " / " + number(capacity, " GiB", digits: 1)
      return column(
        [
          line([single(name, 14), UIView(), single(value, 14, .white, .semibold)]),
          Meter(ratio(used, capacity), color),
        ], gap: 6)
    }
    let memoryPanel = panel(
      [
        line([
          single(L("Memória"), 17, .white, .semibold), UIView(),
          single(L("Windows e WSL 2"), 12, Palette.muted),
        ]),
        memory("Windows", r?.ram, r?.capacity, Palette.blue),
        memory("WSL", wsl?.used, wsl?.total, Palette.lilac),
        single(
          wsl == nil ? wslLabel(h) : L("A memória do WSL já faz parte do uso do Windows."), 12,
          Palette.muted),
      ], gap: 11)
    var others: [UIView] = [line([
      single(L("Outras máquinas"), 17, .white, .semibold), UIView(),
      link(L("Configurar")) { [weak self] in self?.showSettings() },
    ])]
    for item in hosts where item.machine.id != win.id {
      if others.count > 1 { others.append(rule()) }
      others.append(line([
        computer(item.machine, online: false, small: true), single(item.machine.title, 15, .white, .semibold),
        UIView(), single(item.label, 13, Palette.muted),
      ]))
    }
    add(others.count == 1 ? memoryPanel : group([memoryPanel, panel(others)]))
    if h.meter.available { add(tokenPanel()) }
    if !ModelInstance.list([h]).isEmpty { add(modelsPanel()) }
  }

  private func networkPanel(_ h: HostViewState) -> UIView {
    let end = historyEnd
    let rx = monitor.history.series(h.machine.id, minutes: minutes, end: end, live: h.download) { $0[.rx].mean }
    let tx = monitor.history.series(h.machine.id, minutes: minutes, end: end, live: h.upload) { $0[.tx].mean }
    let peak =
      [rx, tx].flatMap { $0.recent(minutes, at: end).compactMap(\.value) }.max() ?? 0
    let kilo = peak < 1
    let plot = Plot(
      [(rx, Palette.blue), (tx, Palette.lilac)], minutes: minutes,
      unit: kilo ? "kB/s" : "MB/s", height: dense ? 90 : 115, end: end, multiplier: kilo ? 1000 : 1)
    let machine = h.machine
    plot.changePeriod = { owner, chart in
      let host = owner.hostState(machine)
      let end = owner.historyEnd
      let history = owner.monitor.history
      let rx = history.series(machine.id, minutes: owner.minutes, end: end, live: host.download) { $0[.rx].mean }
      let tx = history.series(machine.id, minutes: owner.minutes, end: end, live: host.upload) { $0[.tx].mean }
      let peak = [rx, tx].flatMap { $0.recent(owner.minutes, at: end).compactMap(\.value) }.max() ?? 0
      chart.update([(rx, Palette.blue), (tx, Palette.lilac)], minutes: owner.minutes, end: end,
                   unit: peak < 1 ? "kB/s" : "MB/s", multiplier: peak < 1 ? 1000 : 1)
      return true
    }
    let heading = line([
      single(L("Rede do Windows"), 17, .white, .semibold), UIView(),
      single(L("Todas as interfaces"), 12, Palette.muted),
    ])
    let rates = line(
      [
        single("↓  " + rate(h.rx), 16, Palette.blue, .semibold),
        single("↑  " + rate(h.tx), 16, Palette.lilac, .semibold),
      ], gap: 20)
    return panel([heading, rates, plot], gap: 10)
  }

  private func activityPanel() -> UIView {
    let sources = ModelOverview(hosts)
    if !monitor.demo && sources.macs.isEmpty && !sources.hasOllama && !sources.hasVLLM,
      let host = machines.reversed().first(where: { hostState($0).available })
    {
      return historyPanel(host)
    }
    return tokenPanel()
  }

  private func historyPanel(_ m: Machine) -> UIView {
    let h = hostState(m)
    let title = line([
      single(L("Uso de CPU e GPU"), 17, .white, .semibold), UIView(),
      single(m.title, 13, Palette.muted),
    ])
    let captions = line(
      [
        single("CPU  " + number(h.reading?.cpu, "%"), 16, Palette.mint, .semibold),
        single("GPU  " + number(h.reading?.gpu, "%"), 16, Palette.lilac, .semibold),
      ], gap: 20)
    let end = historyEnd
    let plot = Plot(usage(h, end: end), minutes: minutes, unit: "%",
                    height: dense ? 90 : 115, end: end)
    plot.changePeriod = { owner, chart in
      let end = owner.historyEnd
      chart.update(owner.usage(owner.hostState(m), end: end), minutes: owner.minutes, end: end)
      return true
    }
    return panel([title, captions, plot], gap: 10)
  }

  private func renderDesk(available: Int, source: String) {
    let online = paused ? L("Pausado") : "\(available)/\(machines.count) online"
    let tint: UIColor = paused || available < machines.count ? .systemOrange : Palette.mint
    let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    let cards: [UIView] = machines.map { machine in
      let host = hostState(machine)
      let reading = host.reading
      let chosen = selected == machine && !night
      var style = UIButton.Configuration.tinted()
      style.baseForegroundColor = !host.available ? .systemOrange : chosen ? Palette.mint : Palette.muted
      style.title = machine.shortTitle + (chosen ? "  ✓" : "")
      style.subtitle = host.available
        ? "GPU " + number(reading?.gpu, "%") + " · " + number(reading?.gpuC, " °C") + "\n" + number(reading?.gpuW, " W")
        : host.label
      style.titleAlignment = .center
      style.titlePadding = 4
      let card = UIButton(configuration: style, primaryAction: UIAction { [weak self] _ in
        guard let self else { return }
        self.selector.select(machine)
        self.change(self.selector)
        self.scroll.contentOffset = .zero
      })
      card.subtitleLabel?.numberOfLines = 0
      card.subtitleLabel?.textAlignment = .center
      card.isUserInteractionEnabled = !night
      card.heightAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true
      return card
    }
    let deskCards = large ? column(cards) : rows(cards, gap: 8)
    if night {
      let watts = hosts.filter(\.available).compactMap { $0.reading?.gpuW }
      let clock = single(Date().formatted(date: .omitted, time: .shortened), 56, Palette.muted, .medium)
      clock.textAlignment = .center
      add(clock)
      add(line([status(online, tint), single(number(ModelOverview(hosts).rate, " tok/s", digits: 1), 21, Palette.muted),
                single("GPU · " + number(watts.isEmpty ? nil : watts.reduce(0, +), " W"), 18, Palette.muted)], even: true))
      detail.addArrangedSubview(deskCards)
      detail.addArrangedSubview(button(L("Voltar ao painel")) { [weak self] in self?.setNight(false) })
      return
    }
    let page = pages.selectedSegmentIndex
    switch page {
    case 1: add(historyPanel(selected))
    case 3: add(eventsPanel())
    default:
      if page == 0, let banner = alertBanner() { add(banner) }
      add(tokenPanel())
    }
    for i in 0..<ranges.numberOfSegments { ranges.setWidth(0, forSegmentAt: i) }
    let actions = accessActions(selected)
    let compactBase = large || scroll.bounds.width < 560
    let tools = compactBase ? column([ranges, actions]) : line([ranges, actions], even: true)
    let settings = button(L("Ajustes"), symbol: "slider.horizontal.3") { [weak self] in self?.showSettings() }
    let footer = line([status(online, tint), single(source, 13, Palette.muted), UIView(), settings])
    let base = column([deskCards, tools], gap: 6)
    if monitor.machines.count >= 7 { footer.insertArrangedSubview(filterButton(), at: 2) }
    if page == 0 {
      let host = hostState(selected)
      let r = host.available ? host.reading : nil
      let cpu = single("CPU  " + number(r?.cpu, "%"), 14, Palette.mint, .semibold)
      let gpu = single("GPU  " + number(r?.gpu, "%"), 14, Palette.lilac, .semibold)
      let ram = single("RAM  " + number(ratio(r?.ram, r?.capacity), "%"), 14, .white)
      let name = single(selected.shortTitle, 14, .white, .semibold)
      let traffic = single("↓ " + rate(host.available ? host.rx : nil) + "   ↑ " + rate(host.available ? host.tx : nil), 13, Palette.muted)
      let heading = line([name, cpu, gpu, ram], gap: 14)
      if compactBase {
        base.addArrangedSubview(heading)
        base.addArrangedSubview(traffic)
      } else {
        heading.addArrangedSubview(UIView())
        heading.addArrangedSubview(traffic)
        base.addArrangedSubview(heading)
      }
      let graph = Plot(usage(host, end: historyEnd),
        minutes: minutes, unit: "%", height: 32, flexible: true, smallChart: true,
        end: paused ? host.last ?? Date() : Date())
      graph.changePeriod = { owner, chart in
        let end = owner.historyEnd
        chart.update(owner.usage(owner.hostState(owner.selected), end: end), minutes: owner.minutes, end: end)
        return true
      }
      graph.isAccessibilityElement = true
      graph.accessibilityLabel = L("Histórico de CPU e GPU de ") + selected.title
      base.addArrangedSubview(graph)
      fitDeskPane(base, in: surface.detail)
    }
    base.addArrangedSubview(footer)
    detail.addArrangedSubview(base)
    switch page {
    case 1:
      add(hostPanel(selected))
      if hasGPUCard(selected) { add(gpuPanel(selected)) }
      add(detailsPanel(selected))
      diagnostics().forEach { add($0) }
    case 2:
      add(modelsPanel())
      if let analysis = analysisPanel() { add(analysis) }
    case 3: add(summary())
    default: break
    }
  }

  // The plot absorbs spare space. Allow scrolling when labels or controls need more room.
  private func fitDeskPane(_ stack: UIStackView, in pane: UIScrollView) {
    let preferred = stack.heightAnchor.constraint(equalToConstant: max(0, pane.bounds.height - 18))
    preferred.priority = UILayoutPriority(700)
    preferred.isActive = true
  }

  private func tokenPanel(reusing existing: UIStackView? = nil) -> UIView {
    let overview = ModelOverview(hosts)
    let now = Date()
    let end = paused ? (hosts.flatMap { [$0.tokens.points.last?.time, $0.last] }.compactMap { $0 }.max() ?? now) : now
    let lines = monitor.history.traces(hosts, minutes: minutes, at: end)
    let names = [overview.macs.isEmpty ? nil : "oMLX", overview.hasOllama ? "Ollama" : nil,
                 overview.hasVLLM ? "vLLM" : nil].compactMap { $0 }
    let historic = Set(lines.map { $0.service.title }).subtracting(names)
    let sources = (names + historic.sorted()).joined(separator: " + ")
    let title = line([
      single(L("Geração de tokens"), dense ? 16 : 17, .white, .semibold), UIView(),
      glyph("waveform", Palette.muted, 12), single(sources, 12, Palette.muted),
    ], gap: 5)
    let speed = overview.rate
    let total = single(number(speed, digits: (speed ?? 0) > 0 ? 1 : 0), dense ? 25 : 29, .white, .semibold)
    total.accessibilityLabel = L("Soma das taxas ao vivo, ") + number(speed, L(" tokens por segundo"), digits: 1)
    let summary = line([
      glyph("sum", Palette.mint, 15), total, single("tok/s", 14, Palette.muted),
      single(L("Fila"), 12, Palette.muted), single(overview.queue.map(String.init) ?? "—", 14, .white, .medium)
    ], gap: 6)
    let stats = line([
      single(overview.livePrefill ? "Prefill" : L("Prefill méd."), 12, Palette.muted),
      single(number(overview.prefill, " tok/s"), 13, .white, .medium),
      single("Cache", 12, Palette.muted), single(number(overview.cache, "%", digits: 1), 13, .white, .medium),
    ], gap: 5)
    var rows: [UIView] = [title, summary]
    let desk = surface.layout?.kind == .tabletop
    if wide && !dense || desk && scroll.bounds.width >= 560 {
      summary.addArrangedSubview(UIView())
      summary.addArrangedSubview(stats)
    } else {
      summary.addArrangedSubview(UIView())
      stats.addArrangedSubview(UIView())
      rows.append(stats)
    }
    var traces: [(History, UIColor)] = []
    var legends: [UIView] = []
    let colors: [UIColor] = [Palette.mint, Palette.lilac, Palette.blue, .systemOrange, .systemPink, .systemYellow, .systemTeal]
    let visible = Set(lines.map(\.title))
    traceColors = traceColors.filter { visible.contains($0.key) }
    for trace in lines {
      let index = traceColors[trace.title] ?? (0...lines.count).first { !traceColors.values.contains($0) } ?? 0
      traceColors[trace.title] = index
      let color = index < colors.count ? colors[index] :
        UIColor(hue: (CGFloat(index) * 0.618).truncatingRemainder(dividingBy: 1), saturation: 0.56, brightness: 1, alpha: 1)
      traces.append((trace.history, color))
      let host = hostState(trace.machine)
      var value = number(trace.current, " tok/s", digits: 1)
      if trace.service == .ollama && trace.current == nil, let mean = host.meter.mean(trace.name, at: now) {
        value = L("Média ") + number(mean, " tok/s", digits: 1)
      } else if (trace.current ?? 0) == 0, trace.service == .omlx, let last = host.lastRate(for: trace.name, at: now) {
        value = L("Últ. ") + number(last, " tok/s", digits: 1)
      }
      let key = single(trace.title, 12, Palette.muted)
      key.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      let amount = single(value, 12, .white, .semibold)
      let entry = line([glyph("minus", color, 12), key, UIView(), amount], gap: 4)
      entry.isAccessibilityElement = true
      entry.accessibilityLabel = trace.title + ", " + value
      legends.append(entry)
    }
    let fillDesk = desk && pages.selectedSegmentIndex == 0
    let height = desk ? (fillDesk ? 82 : 112) : max(dense ? 85 : 103, CGFloat(24 + 16 * min(lines.count, 12)))
    let paired = wide && !split && pages.selectedSegmentIndex == 0
      && (gpuHost.flatMap { hostState($0).reading?.devices.count } ?? 0) > 1
    let plot = Plot(traces, minutes: minutes, unit: "tok/s", height: height, flexible: fillDesk || paired, end: end)
    plot.accessibilityValue = lines.map { $0.title + " " + number($0.current, " tok/s", digits: 1) }.joined(separator: ", ")
    let keys = lines.map { ModelKey(machine: $0.machine, model: ModelID(service: $0.service, name: $0.name)) }
    let palette = traces.map { $0.1 }
    plot.changePeriod = { owner, chart in
      let end = owner.historyEnd
      let next = owner.monitor.history.traces(owner.hosts, minutes: owner.minutes, at: end)
      guard keys == next.map({ ModelKey(machine: $0.machine, model: ModelID(service: $0.service, name: $0.name)) })
      else {
        guard let stack = chart.superview as? UIStackView else { return false }
        _ = owner.tokenPanel(reusing: stack)
        return true
      }
      chart.update(zip(next, palette).map { ($0.history, $1) }, minutes: owner.minutes, end: end)
      return true
    }
    rows.append(plot)
    if legends.isEmpty {
      rows.append(single(L("Aguardando modelos com métricas de geração"), 12, Palette.muted))
    } else if desk && scroll.bounds.width >= 620 {
      for start in stride(from: 0, to: legends.count, by: 2) {
        rows.append(line(Array(legends.dropFirst(start).prefix(2)), even: true, gap: 14))
      }
    } else if wide, !dense, legends.count == 2, lines.allSatisfy({ $0.title.count < 28 }) {
      rows.append(line(legends, even: true, gap: 15))
    } else {
      rows.append(column(legends, gap: 3))
    }
    if pages.selectedSegmentIndex == 2 && !monitor.demo {
      rows.append(label(L("Σ soma as taxas ao vivo. A média final do Ollama é marcada no gráfico. Fila, prefill e cache vêm do oMLX. O prefill médio e o cache consideram a sessão dos servidores."), 12, Palette.muted))
    }
    if let existing {
      existing.arrangedSubviews.forEach { $0.removeFromSuperview() }
      rows.forEach { existing.addArrangedSubview($0) }
      return existing
    }
    let card = panel(rows, gap: dense || desk ? 4 : 6)
    if fillDesk { fitDeskPane(card, in: scroll) }
    return card
  }

  private func contextText(_ model: ModelRow) -> String {
    guard let context = model.context else { return model.contextUsed.map { L("%@ em uso", $0) } ?? "—" }
    func short(_ n: Int) -> String { n >= 1024 && n % 1024 == 0 ? "\(n/1024)k" : String(n) }
    if let used = model.contextUsed { return short(used) + " / " + short(context) }
    return short(context) + L(" máx.")
  }

  private func modelsPanel() -> UIView {
    let list = ModelInstance.list(hosts)
    let n = list.count
    let heading = line([
      single(L("Modelos"), 17, .white, .semibold),
      single(n == 1 ? L("1 carregado") : L("%@ carregados", n), 13, Palette.muted), UIView(),
    ])
    if pages.selectedSegmentIndex != 2 {
      heading.addArrangedSubview(link(L("Ver detalhes")) { [weak self] in self?.open(2) })
    }
    let headers = [L("Modelo"), L("Serviço"), L("Máquina"), L("Estado"), L("Memória"), L("Contexto"), "tok/s", L("Fila")]
    func grid(_ columns: [UIView]) -> UIView {
      let row = line(columns, gap: 0)
      for (idx, fraction) in [0.29, 0.095, 0.10, 0.12, 0.105, 0.105, 0.122].enumerated() {
        columns[idx].widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: CGFloat(fraction))
          .isActive = true
      }
      for c in columns.dropFirst(4) { (c as? UILabel)?.textAlignment = .right }
      return row
    }
    var views: [UIView] = [heading]
    if wide && n > 0 { views.append(grid(headers.map { single($0, 12, Palette.muted) })) }
    if list.isEmpty {
      let ready = ModelOverview(hosts).online > 0
      views += [rule(), label(ready ? L("Nenhum modelo carregado") : L("Aguardando leitura dos serviços"), 13, Palette.muted)]
    }
    for item in list {
      let model = item.model
      let icon = modelMark(model, service: item.service)
      let name = pages.selectedSegmentIndex == 2
        ? label(model.name, 14, .white, .semibold) : single(model.name, 14, .white, .semibold)
      let identity = line([icon, name], gap: 8)
      if wide {
        identity.isLayoutMarginsRelativeArrangement = true
        identity.directionalLayoutMargins = .init(top: 0, leading: 0, bottom: 0, trailing: 12)
      }
      let service = single(item.service.title, 13, Palette.muted)
      let machine = single(item.machine.shortTitle, 13, Palette.muted)
      let busy = ["Gerando", "Em execução", "Prefill", "Uso recente"].contains(model.state)
      let state = status(L(model.state), busy ? Palette.mint : Palette.blue)
      let rateText: String
      if item.service == .omlx, model.state == "Ocioso",
         let last = hostState(item.machine).lastRate(for: model.name, at: Date()) {
        rateText = L("Últ. ") + number(last, digits: 1)
      } else if item.service == .ollama, model.tokens == nil,
          let last = hostState(item.machine).meter.mean(model.name, at: Date()) {
        rateText = L("Méd. ") + number(last, digits: 1)
      } else {
        rateText = number(model.tokens, digits: monitor.demo ? 0 : 1)
      }
      let data = [number(model.gib, " GiB", digits: 1), contextText(model), rateText,
                  model.waiting.map(String.init) ?? "—"]
      views.append(rule())
      if wide {
        views.append(grid([identity, service, machine, state] + data.map { single($0, 13) }))
      } else {
        views.append(identity)
        views.append(line([service, machine, UIView(), state]))
        views.append(metrics(zip(headers.dropFirst(4), data).map { metric($0, $1, size: 13) }))
      }
    }
    if pages.selectedSegmentIndex == 2, list.contains(where: { $0.service == .ollama }) {
      views += [rule(), label(L("Ollama usa as métricas disponíveis no log local. Um traço indica que não há medição atribuível a este modelo."), 12, Palette.muted)]
    }
    let card = panel(views, gap: dense ? 4 : 7)
    card.directionalLayoutMargins.top = dense ? 2 : 5
    return card
  }
}
