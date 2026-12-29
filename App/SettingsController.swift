import NIOSSH
import UIKit

final class SettingsController: UIViewController {
  private let mode = UISegmentedControl(items: [L("Demonstração"), L("Conexões")])
  private let hosts = MachinePicker(dashboard: false)
  private var catalog: MachineCatalog?
  private var failedLoad = false
  private var connectionEdited = false
  private let startedInDemo: Bool
  private let ip = UITextField(), port = UITextField(), user = UITextField(), pin = UITextField()
  private let omlx = UITextField(), ollama = UITextField(), token = UITextField()
  private let modelsEnabled = UISwitch()
  private let form = column([], gap: 14)
  private let service = column([])
  private let message = label("", 14, Palette.muted)
  private let distro = UITextField()
  private let tokenLabel = label(L("Chave principal do oMLX"), 14, Palette.muted)
  var retentionChanged: ((Int) -> Void)?
  private let period = UISegmentedControl(items: [L("Desligado"), "1 h", "6 h", "24 h"])
  private let changed: (Bool) -> Void
  private var selected: Machine { hosts.currentMachine }

  init(demo: Bool, onSave: @escaping (Bool) -> Void) {
    startedInDemo = demo
    changed = onSave
    super.init(nibName: nil, bundle: nil)
    mode.selectedSegmentIndex = demo ? 0 : 1
    catalog = try? MachineStore.load()
    if let catalog { hosts.update(catalog.machines) }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = L("Ajustes")
    view.backgroundColor = Palette.bg
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: L("Fechar"), style: .plain, target: self, action: #selector(close))
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: L("Salvar"), style: .done, target: self, action: #selector(save))
    let scroll = UIScrollView()
    scroll.keyboardDismissMode = .interactive
    let awake = UISwitch()
    awake.isOn = ScreenAwake.enabled
    awake.onTintColor = Palette.mint
    awake.accessibilityLabel = L("Manter tela ligada")
    awake.addAction(UIAction { [weak awake] _ in
      if let awake { ScreenAwake.enabled = awake.isOn }
    }, for: .valueChanged)
    let display = surfacePanel([
      line([glyph("sun.max.fill", Palette.mint, 17),
            label(L("Manter tela ligada"), 16, .white, .semibold), UIView(), awake]),
      label(L("Só enquanto o GrumpyLab estiver ativo, inclusive no terminal e na tela remota. Ao sair, vale o bloqueio automático do aparelho. A alteração é imediata."), 13, Palette.muted)
    ])
    period.selectedSegmentIndex = RecentHistory.periods.firstIndex(of: HistoryFile.hours) ?? 3
    let local = surfacePanel([
      line([glyph("clock.arrow.circlepath", Palette.mint, 17), label(L("Histórico local"), 16, .white, .semibold),
            UIView(), single(L("Até 4 MB"), 13, Palette.muted)]),
      period, label(L("Resumos de 5 minutos. Só durante a coleta em primeiro plano. Desligar apaga os resumos salvos."), 13, Palette.muted)
    ])
    let list = column(
      [
        display, local,
        label(L("Fontes"), 17, .white, .semibold),
        mode,
        label(
          L("Demonstração usa dados fictícios. Em Conexões, a configuração e as chaves ficam no Keychain deste aparelho."),
          14, Palette.muted),
        button(L("Senha do terminal")) { [weak self] in
          let lock = UINavigationController(rootViewController: TerminalLock())
          lock.view.tintColor = Palette.mint
          self?.present(lock, animated: true)
        },
        form, message,
      ], gap: 16)
    view.addSubview(scroll)
    scroll.addSubview(list)
    scroll.translatesAutoresizingMaskIntoConstraints = false
    list.translatesAutoresizingMaskIntoConstraints = false
    let area = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      list.topAnchor.constraint(equalTo: area.topAnchor, constant: 18),
      list.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -24),
      list.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 18),
      list.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -18),
      list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36),
    ])
    for field in [ip, port, user, pin, omlx, ollama, token, distro] {
      field.addTarget(self, action: #selector(editConnection), for: .editingChanged)
      field.autocapitalizationType = .none
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.smartQuotesType = .no
      field.smartDashesType = .no
      field.borderStyle = .roundedRect
      field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }
    ip.placeholder = L("IP ou DNS")
    ip.accessibilityLabel = ip.placeholder
    ip.keyboardType = .asciiCapable
    port.placeholder = L("Porta SSH")
    port.keyboardType = .numberPad
    omlx.keyboardType = .numberPad
    ollama.keyboardType = .numberPad
    omlx.placeholder = L("Porta do oMLX")
    ollama.placeholder = L("Porta do Ollama")
    modelsEnabled.addTarget(self, action: #selector(editConnection), for: .valueChanged)
    modelsEnabled.accessibilityLabel = L("Monitorar modelos")
    user.placeholder = L("Usuário SSH do host")
    pin.placeholder = "ssh-ed25519 …"
    token.isSecureTextEntry = true
    token.textContentType = .password
    form.addArrangedSubview(
      button(L("Copiar chave pública deste aparelho")) { [weak self] in self?.copyKey() })
    form.addArrangedSubview(
      label(
        L("Use o endereço IP ou DNS do servidor. Confira a chave pública no próprio servidor."),
        14, Palette.muted))
    let manager = button(L("Gerenciar máquinas"), symbol: "list.bullet.circle") { [weak self] in self?.manage() }
    manager.widthAnchor.constraint(equalToConstant: 44).isActive = true
    form.addArrangedSubview(line([hosts, manager]))
    form.addArrangedSubview(line([ip, port]))
    port.widthAnchor.constraint(equalToConstant: 92).isActive = true
    form.addArrangedSubview(user)
    form.addArrangedSubview(
      column([label(L("Chave pública Ed25519 do servidor"), 14, Palette.muted), pin]))
    form.addArrangedSubview(service)
    distro.placeholder = L("Nome da distro WSL · opcional")
    form.addArrangedSubview(distro)
    [line([label(L("Monitorar modelos"), 15), UIView(), modelsEnabled]),
     label(L("O coletor local detecta serviços de IA neste computador. As portas e a chave abaixo servem apenas para acesso direto pelo túnel SSH."), 13, Palette.muted),
     line([omlx, ollama], even: true), tokenLabel, token]
      .forEach(service.addArrangedSubview)
    form.addArrangedSubview(
      label(
        L("Salve a máquina atual antes de configurar outra. A troca de máquina descarta alterações não salvas."),
        13, Palette.muted))
    form.addArrangedSubview(button(L("Esquecer esta máquina")) { [weak self] in self?.forget() })
    mode.addTarget(self, action: #selector(changeMode), for: .valueChanged)
    hosts.addTarget(self, action: #selector(loadHost), for: .valueChanged)
    changeMode()
    loadHost()
  }

  private func manage() {
    guard let catalog else { showError(AccessIssue.keychain.title); return }
    let manager = MachineManager(catalog) { [weak self] next, id in
      guard let self else { return }
      let prior = self.selected.id
      self.catalog = next
      self.hosts.update(next.machines, selecting: id)
      if self.selected.id != prior { self.loadHost() }
      if !self.startedInDemo { self.changed(false) }
    }
    navigationController?.pushViewController(manager, animated: true)
  }

  @objc private func close() { dismiss(animated: true) }
  @objc private func changeMode() { form.isHidden = mode.selectedSegmentIndex == 0 }
  @objc private func editConnection() { connectionEdited = true }
  @objc private func loadHost() {
    connectionEdited = false
    message.text = ""
    service.isHidden = selected.isWindows
    distro.isHidden = !selected.isWindows
    let d: Destination?
    do {
      guard catalog != nil else { throw AccessIssue.keychain }
      d = try Destination.load(selected)
      failedLoad = false
    } catch {
      d = nil
      failedLoad = true
      message.text = L("Não foi possível ler a configuração. Feche os ajustes e tente novamente.")
    }
    distro.text = d?.distro
    ip.text = d?.address
    port.text = String(d?.port ?? 22)
    user.text = d?.user
    pin.text = d?.hostKey
    modelsEnabled.isOn = d?.modelsEnabled ?? true
    omlx.text = d?.omlxPort.map(String.init)
    ollama.text = d?.ollamaPort.map(String.init)
    token.text = d?.token
  }
  private func copyKey() {
    do {
      let raw = String(openSSHPublicKey: try Vault.identity().publicKey)
      UIPasteboard.general.setItems(
        [["public.utf8-plain-text": raw]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(180)])
      message.text = L("Chave pública copiada por três minutos.")
      let info = UIAlertController(
        title: L("Chave pública copiada"),
        message: L("Somente a parte pública foi copiada. A chave privada continua neste aparelho."),
        preferredStyle: .alert)
      info.addAction(UIAlertAction(title: "OK", style: .default))
      present(info, animated: true)
    } catch { showError(L("Não foi possível acessar o Keychain.")) }
  }
  private func showError(_ text: String) {
    let alert = UIAlertController(title: L("Confira os dados"), message: text, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    present(alert, animated: true)
  }
  @objc private func save() {
    let demo = mode.selectedSegmentIndex == 0
    let hours = RecentHistory.periods[period.selectedSegmentIndex]
    // Preserve the original record byte for byte unless the connection itself changed.
    // Switching sources and saving preferences must not rewrite an old profile.
    if !connectionEdited {
      if !demo && (failedLoad || catalog == nil || (try? MachineStore.load()) != catalog) {
        showError(L("Configuração indisponível. Feche os ajustes e tente novamente."))
        return
      }
      if hours != HistoryFile.hours { retentionChanged?(hours) }
      if demo != startedInDemo { changed(demo) }
      close()
      return
    }
    if !demo {
      guard !failedLoad, let catalog, (try? MachineStore.load()) == catalog else {
        showError(L("Configuração indisponível. Feche os ajustes e tente novamente."))
        return
      }
      func text(_ f: UITextField) -> String {
        (f.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if [ip, user, pin, omlx, ollama, token, distro].allSatisfy({ text($0).isEmpty }),
        (try? Destination.load(selected)) == nil {
        // A terminal profile may be used without registering a monitoring key.
        retentionChanged?(hours)
        changed(false)
        close()
        return
      }
      let mac = !selected.isWindows
      let omlxPort = mac ? Int(text(omlx)) : nil
      let ollamaPort = mac ? Int(text(ollama)) : nil
      if mac && ((!text(omlx).isEmpty && omlxPort == nil) || (!text(ollama).isEmpty && ollamaPort == nil)
        || (omlxPort != nil && omlxPort == ollamaPort)) {
        showError(L("Confira as portas. Cada serviço deve usar uma porta diferente."))
        return
      }
      let secret = mac && !text(token).isEmpty ? text(token) : nil
      if secret != nil && omlxPort == nil {
        showError(L("Para usar a chave diretamente, informe a porta do oMLX."))
        return
      }
      let destination = Destination(
        address: text(ip), user: text(user), port: Int(text(port)) ?? 0,
        hostKey: text(pin), omlxPort: omlxPort, ollamaPort: ollamaPort,
        monitorModels: mac ? modelsEnabled.isOn : nil, token: secret,
        distro: selected.isWindows && !text(distro).isEmpty ? text(distro) : nil)
      do {
        if let old = try Destination.load(selected), let secret, secret == old.token,
          old.hostKey != destination.hostKey || old.address != destination.address
            || old.omlxPort != omlxPort || old.port != destination.port || old.user != destination.user
        {
          showError(
            L("O destino mudou. Limpe a chave do oMLX e salve o novo destino antes de informar a chave novamente.")
          )
          return
        }
        try destination.save(selected)
      } catch {
        showError(
          L("Confira o IP ou DNS, as portas, o usuário, a distro e a chave pública Ed25519 do servidor.")
        )
        return
      }
    }
    retentionChanged?(hours)
    changed(demo)
    close()
  }
  private func forget() {
    guard !failedLoad else { showError(AccessIssue.keychain.title); return }
    let m = selected
    let confirm = UIAlertController(
      title: L("Esquecer %@?", m.title),
      message: L("Remove a configuração e o token desta máquina no aparelho."), preferredStyle: .alert)
    confirm.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    confirm.addAction(
      UIAlertAction(title: L("Esquecer"), style: .destructive) { [weak self] _ in
        guard let self else { return }
        do {
          try Vault.write(nil, to: Destination.key(m))
          self.changed(self.mode.selectedSegmentIndex == 0)
          self.close()
        } catch { self.showError(L("Falha no Keychain.")) }
      })
    present(confirm, animated: true)
  }
}
