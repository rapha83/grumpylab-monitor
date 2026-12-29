import UIKit

final class MachineManager: UITableViewController {
  private var catalog: MachineCatalog
  private let changed: (MachineCatalog, String?) -> Void

  init(_ catalog: MachineCatalog, changed: @escaping (MachineCatalog, String?) -> Void) {
    self.catalog = catalog
    self.changed = changed
    super.init(style: .plain)
    title = L("Máquinas")
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.backgroundColor = Palette.bg
    tableView.separatorStyle = .none
    tableView.contentInset.top = 12
    tableView.allowsSelectionDuringEditing = true
    tableView.setEditing(true, animated: false)
    navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addMachine))
  }

  @objc private func addMachine() {
    let options = UIAlertController(title: L("Adicionar máquina"), message: nil, preferredStyle: .actionSheet)
    options.addAction(UIAlertAction(title: L("Escanear QR Code"), style: .default) { [weak self] _ in
      guard let self else { return }
      let scanner = PairingController(catalog: self.catalog) { [weak self] next, id in
        guard let self else { return }
        self.catalog = next
        self.tableView.reloadData()
        self.changed(next, id)
        if let row = next.machines.firstIndex(where: { $0.id == id }) {
          self.tableView.scrollToRow(at: IndexPath(row: row, section: 0), at: .bottom, animated: false)
        }
      }
      self.navigationController?.pushViewController(scanner, animated: true)
    })
    options.addAction(UIAlertAction(title: L("Configurar manualmente"), style: .default) { [weak self] _ in
      self?.edit(nil)
    })
    options.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    options.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
    present(options, animated: true)
  }

  private func edit(_ item: Machine?) {
    let editor = MachineEditor(item, save: { [weak self] machine in
      guard let self else { return false }
      return self.commit(select: machine.id) { try $0.save(machine) }
    }, archive: { [weak self] machine in
      guard let self else { return false }
      return self.commit { try $0.archive(machine.id) }
    })
    navigationController?.pushViewController(editor, animated: true)
  }

  @discardableResult
  private func commit(select: String? = nil, _ edit: (inout MachineCatalog) throws -> Void) -> Bool {
    do {
      var next = catalog
      try edit(&next)
      try MachineStore.commit(next, replacing: catalog)
      catalog = next
      changed(next, select)
      if select != nil || navigationController?.topViewController !== self { tableView.reloadData() }
      return true
    } catch {
      let text: String
      switch error {
      case MachineCatalog.Issue.lastMachine: text = L("Adicione outra máquina antes de remover a última.")
      case MachineCatalog.Issue.duplicateName: text = L("Esse nome está em uso. Confira também as máquinas removidas.")
      case MachineCatalog.Issue.invalid: text = L("Use um nome e um grupo de até 32 caracteres.")
      default: text = L("Não foi possível salvar no Keychain. Feche os ajustes e tente novamente.")
      }
      let alert = UIAlertController(title: L("Máquinas"), message: text, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "OK", style: .default))
      navigationController?.topViewController?.present(alert, animated: true)
      return false
    }
  }

  override func numberOfSections(in tableView: UITableView) -> Int { catalog.archived.isEmpty ? 1 : 2 }
  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? catalog.machines.count : catalog.archived.count
  }
  override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    section == 0 ? nil : L("Removidas · toque para restaurar")
  }
  override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
    section == 0 ? L("Toque para editar. Arraste para reordenar.") : nil
  }
  override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    let active = path.section == 0
    let m = (active ? catalog.machines : catalog.archived)[path.row]
    let subtitle = [m.isLinux ? "Linux" : m.isWindows ? "Windows" : "macOS", m.group].filter { !$0.isEmpty }.joined(separator: " · ")
    let heading = column([single(m.title, 17, .white, .semibold), single(subtitle, 13, Palette.muted)], gap: 3)
    let row = line([computer(m, online: false, small: false), heading, UIView()], gap: 10)
    if m.favorite { row.addArrangedSubview(glyph("star.fill", Palette.mint, 15)) }
    if !active { row.addArrangedSubview(glyph("arrow.uturn.backward", Palette.mint, 16)) }
    cell.backgroundColor = .clear
    cell.showsReorderControl = active
    cell.accessibilityLabel = [m.title, subtitle, m.favorite ? L("Favorito") : ""].joined(separator: " ")
    cell.accessibilityTraits.insert(.button)
    let card = surfacePanel([row])
    card.translatesAutoresizingMaskIntoConstraints = false
    cell.contentView.addSubview(card)
    NSLayoutConstraint.activate([
      card.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 6),
      card.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -6),
      card.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 18),
      card.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: active ? 0 : -18)
    ])
    return cell
  }
  override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    tableView.deselectRow(at: path, animated: true)
    if path.section == 0 {
      edit(catalog.machines[path.row])
    } else {
      let m = catalog.archived[path.row]
      commit(select: m.id) { try $0.restore(m.id) }
    }
  }
  override func tableView(_ tableView: UITableView, editingStyleForRowAt path: IndexPath) -> UITableViewCell.EditingStyle { .none }
  override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt path: IndexPath) -> Bool { false }
  override func tableView(_ tableView: UITableView, canMoveRowAt path: IndexPath) -> Bool { path.section == 0 }
  override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
                          toProposedIndexPath destination: IndexPath) -> IndexPath {
    destination.section == 0 ? destination : IndexPath(row: catalog.machines.count - 1, section: 0)
  }
  override func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
    if !commit({ try $0.move(from: source.row, to: destination.row) }) {
      DispatchQueue.main.async { tableView.reloadData() }
    }
  }
}

private final class MachineEditor: UIViewController {
  private let original: Machine?
  private let save: (Machine) -> Bool
  private let archive: (Machine) -> Bool
  private let name = UITextField(), group = UITextField()
  private let system = UISegmentedControl(items: ["macOS", "Windows", "Linux"])
  private let icons = UISegmentedControl()
  private var platform: Machine.Platform { Machine.Platform.allCases[system.selectedSegmentIndex] }
  private var choices: [Machine.Icon] { Machine.Icon.options(for: platform) }
  private let remote = UISegmentedControl(items: ["VNC", "RDP"])
  private let collector = UISwitch()
  private lazy var alerts = original?.alerts ?? AlertRules()
  private lazy var remoteRow = line([label(L("Tela remota"), 16), UIView(), remote])
  private let favorite = UISwitch()
  private let art = line([])

  init(_ machine: Machine?, save: @escaping (Machine) -> Bool, archive: @escaping (Machine) -> Bool) {
    original = machine
    self.save = save
    self.archive = archive
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Palette.bg
    title = original == nil ? L("Nova máquina") : L("Editar máquina")
    navigationItem.rightBarButtonItem = UIBarButtonItem(title: L("Salvar"), style: .done, target: self, action: #selector(submit))
    name.placeholder = L("Nome")
    name.text = original?.title
    group.placeholder = L("Grupo · opcional")
    group.text = original?.group
    for field in [name, group] {
      field.borderStyle = .roundedRect
      field.autocorrectionType = .no
      field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }
    system.selectedSegmentIndex = Machine.Platform.allCases.firstIndex(of: original?.platform ?? .macOS) ?? 0
    system.isEnabled = original == nil
    updateIcons(selecting: original?.icon)
    system.addAction(UIAction { [weak self] _ in
      guard let self else { return }
      self.updateIcons()
      self.refreshIcon()
    }, for: .valueChanged)
    icons.addTarget(self, action: #selector(refreshIcon), for: .valueChanged)
    refreshIcon()
    favorite.onTintColor = Palette.mint
    favorite.isOn = original?.favorite ?? false
    favorite.accessibilityLabel = L("Favorito")
    let scroll = UIScrollView()
    scroll.keyboardDismissMode = .interactive
    let list = column([line([art, name], gap: 12), label(L("Sistema"), 15), system,
                       label(L("Ícone"), 15), icons, group,
                       surfacePanel([line([label(L("Favorito"), 16), UIView(), favorite])])], gap: 14)
    remote.selectedSegmentIndex = original?.linuxRDP == true ? 1 : 0
    remote.accessibilityLabel = L("Tela remota")
    collector.onTintColor = Palette.mint
    collector.isOn = original?.localCollector == true
    collector.accessibilityLabel = L("Coletor local")
    list.addArrangedSubview(remoteRow)
    list.addArrangedSubview(surfacePanel([
      line([label(L("Coletor local"), 16), UIView(), collector]),
      label(L("Consulta Docker e serviços de IA pelo SSH. Requer o coletor instalado no computador."), 13, Palette.muted)
    ]))
    list.addArrangedSubview(alertPanel())
    if original != nil {
      let remove = button(L("Remover do painel")) { [weak self] in self?.confirmRemoval() }
      remove.configuration?.baseForegroundColor = .systemRed
      list.addArrangedSubview(remove)
    } else {
      list.addArrangedSubview(label(L("Depois de salvar, configure a conexão em Ajustes."), 14, Palette.muted))
    }
    scroll.translatesAutoresizingMaskIntoConstraints = false
    list.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    scroll.addSubview(list)
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      list.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 18),
      list.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -18),
      list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 18),
      list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -18),
      list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36)
    ])
  }
  private func alertPanel() -> UIView {
    let details = column([], gap: 9)
    let master = UISwitch()
    master.isOn = alerts.enabled
    master.accessibilityLabel = L("Alertas locais")
    master.onTintColor = Palette.mint
    details.isHidden = !master.isOn
    master.addAction(UIAction { [weak self, weak details, weak master] _ in
      guard let master else { return }
      self?.alerts.enabled = master.isOn
      details?.isHidden = !master.isOn
    }, for: .valueChanged)

    let offline = UISwitch()
    offline.onTintColor = Palette.mint
    offline.isOn = alerts.connection
    offline.accessibilityLabel = L("Inacessível") + " · " + L("3 falhas")
    offline.addAction(UIAction { [weak self, weak offline] _ in
      self?.alerts.connection = offline?.isOn == true
    }, for: .valueChanged)
    details.addArrangedSubview(rule())
    details.addArrangedSubview(line([label(L("Inacessível"), 15), UIView(),
                                     single(L("3 falhas"), 15, Palette.mint, .semibold), offline]))
    for (metric, path) in AlertRules.sensors {
      let current = alerts[keyPath: path]
      let toggle = UISwitch()
      toggle.onTintColor = Palette.mint
      toggle.isOn = current.enabled
      toggle.accessibilityLabel = metric.title
      let step = UIStepper()
      step.minimumValue = Double(metric.range.lowerBound)
      step.maximumValue = Double(metric.range.upperBound)
      step.value = Double(current.limit)
      step.isEnabled = toggle.isOn
      step.accessibilityLabel = L("Limite %@", metric.title)
      let value = single(String(current.limit) + metric.suffix, 15, Palette.mint, .semibold)
      step.accessibilityValue = value.text
      step.addAction(UIAction { [weak self, weak step, weak value] _ in
        guard let step else { return }
        self?.alerts[keyPath: path].limit = Int(step.value)
        value?.text = String(Int(step.value)) + metric.suffix
        step.accessibilityValue = value?.text
      }, for: .valueChanged)
      toggle.addAction(UIAction { [weak self, weak step, weak toggle] _ in
        guard let toggle else { return }
        self?.alerts[keyPath: path].enabled = toggle.isOn
        step?.isEnabled = toggle.isOn
      }, for: .valueChanged)
      let title = label(metric.title, 15)
      details.addArrangedSubview(rule())
      let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
      details.addArrangedSubview(large
        ? column([line([title, UIView(), toggle]), line([value, UIView(), step])])
        : line([title, UIView(), value, step, toggle]))
    }
    return surfacePanel([
      line([glyph("bell", Palette.mint, 17), label(L("Alertas locais"), 16, .white, .semibold), UIView(), master]),
      label(L("Só com o app aberto e a coleta ativa. Os avisos e as recuperações aparecem em Eventos."), 13, Palette.muted),
      details
    ])
  }

  private func updateIcons(selecting saved: Machine.Icon? = nil) {
    icons.removeAllSegments()
    for (index, choice) in choices.enumerated() {
      icons.insertSegment(withTitle: choice.title, at: index, animated: false)
    }
    icons.selectedSegmentIndex = choices.firstIndex(of: saved ?? .preferred(for: platform)) ?? 0
  }
  @objc private func refreshIcon() {
    remoteRow.isHidden = platform != .linux
    art.arrangedSubviews.forEach { $0.removeFromSuperview() }
    var m = original ?? .macA
    m.icon = choices[icons.selectedSegmentIndex]
    art.addArrangedSubview(computer(m, online: false, small: false))
  }
  @objc private func submit() {
    let title = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    var m = original ?? Machine.new(platform, title: title)
    if title != m.title { m.shortLabel = nil }
    m.title = title
    m.icon = choices[icons.selectedSegmentIndex]
    m.group = (group.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    m.favorite = favorite.isOn
    m.localCollector = collector.isOn ? true : nil
    m.alerts = alerts == AlertRules() ? nil : alerts
    m.linuxRDP = m.isLinux && remote.selectedSegmentIndex == 1 ? true : nil
    if save(m) { navigationController?.popViewController(animated: true) }
  }
  private func confirmRemoval() {
    guard let original else { return }
    let alert = UIAlertController(title: L("Remover %@ do painel?", original.title),
      message: L("A coleta será interrompida. Os acessos e as chaves serão mantidos para restauração neste aparelho."), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    alert.addAction(UIAlertAction(title: L("Remover"), style: .destructive) { [weak self] _ in
      guard let self, self.archive(original) else { return }
      self.navigationController?.popViewController(animated: true)
    })
    present(alert, animated: true)
  }
}
