import LocalAuthentication
import NIOSSH
import UIKit

/// Separate from SettingsController so no monitoring secrets enter a shell session.
final class TerminalSetup: UIViewController {
  private let machine: Machine
  private let preview: Bool
  private let biometricUnlock: Bool
  private var approval: TerminalApproval<TerminalProfile>?
  private let address = UITextField(), port = UITextField(), user = UITextField()
  private let hostKey = UITextField(), distro = UITextField()
  private let shell = UISegmentedControl(items: ["PowerShell", "WSL"])
  private let message = label("", 14, Palette.muted)
  private var authentication: LAContext?
  private let unlockedAt = ProcessInfo.processInfo.systemUptime
  private var valid: Bool { ProcessInfo.processInfo.systemUptime - unlockedAt < 180 }
  private var expiry: Timer?

  init(_ machine: Machine, preview: Bool, biometricUnlock: Bool) {
    self.biometricUnlock = biometricUnlock
    self.preview = preview
    self.machine = machine
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Palette.bg
    expiry = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.navigationController?.topViewController === self else { return }
        self.close()
      }
    }
    title = "Terminal"
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .close, target: self, action: #selector(close))
    let scroll = UIScrollView()
    scroll.keyboardDismissMode = .interactive
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    let name = label(machine.title, 22, .white, .semibold)
    let header = line([glyph("terminal", Palette.mint, 22), name, UIView()])
    let body = column([
      header, label(L("Conexão SSH interativa"), 14, Palette.muted),
    ], gap: 10)
    if machine.isLinux {
      shell.removeAllSegments()
      for (index, option) in TerminalPlan.LinuxShell.allCases.enumerated() {
        shell.insertSegment(withTitle: L(option.rawValue), at: index, animated: false)
      }
    }
    if machine.isWindows || machine.isLinux {
      shell.selectedSegmentIndex = 0
      shell.addTarget(self, action: #selector(changeShell), for: .valueChanged)
      shell.heightAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
      body.addArrangedSubview(shell)
    }
    func field(_ input: UITextField, _ hint: String) {
      input.placeholder = hint
      input.accessibilityLabel = hint
      input.autocapitalizationType = .none
      input.autocorrectionType = .no
      input.smartDashesType = .no
      input.smartQuotesType = .no
      input.spellCheckingType = .no
      input.borderStyle = .roundedRect
      input.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }
    field(address, L("IP ou DNS"))
    address.keyboardType = .asciiCapable
    field(user, L("Usuário do terminal"))
    field(port, L("Porta SSH"))
    field(hostKey, "ssh-ed25519 …")
    field(distro, L("Distribuição WSL"))
    port.text = "22"
    port.keyboardType = .numberPad
    port.widthAnchor.constraint(equalToConstant: 86).isActive = true
    hostKey.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    let profile = surfacePanel([
      label(L("Servidor"), 16, .white, .semibold),
      line([address, port]), user, distro,
      label(L("Chave pública Ed25519 do servidor"), 13, Palette.muted), hostKey,
      label(L("Confira a chave no próprio computador. Use uma conta com permissão de terminal. O coletor de métricas continua restrito."), 13, Palette.muted)
    ], gap: 8)
    changeShell()
    let copy = button(L("Copiar chave pública do terminal")) { [weak self] in self?.copyKey() }
    let device = surfacePanel([
      label(L("Chave deste aparelho"), 16, .white, .semibold),
      label(L("Autorize esta chave pública em %@. A chave privada fica no Keychain deste aparelho.", machine.title), 13, Palette.muted),
      copy
    ], gap: 6)
    let connect = UIButton(type: .system)
    var config = UIButton.Configuration.filled()
    config.image = UIImage(systemName: "lock.shield")
    config.title = L("Conectar")
    config.imagePadding = 8
    config.baseBackgroundColor = Palette.mint
    config.baseForegroundColor = Palette.bg
    connect.configuration = config
    connect.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    connect.addAction(UIAction { [weak self] _ in self?.connect() }, for: .touchUpInside)
    let save = button(L("Salvar perfil")) { [weak self] in self?.save() }
    let forget = button(L("Esquecer acesso")) { [weak self] in self?.forget() }
    forget.configuration?.baseForegroundColor = .systemRed
    message.accessibilityTraits = .staticText
    for row in [profile, device, message, connect, line([save, UIView(), forget])] {
      body.addArrangedSubview(row)
    }
    scroll.addSubview(body)
    body.translatesAutoresizingMaskIntoConstraints = false
    let frame = scroll.frameLayoutGuide
    let content = scroll.contentLayoutGuide
    sizeAccessForm(body, in: scroll, maximum: 580)
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      body.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
      body.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
      content.widthAnchor.constraint(equalTo: frame.widthAnchor),
      body.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
    ])
    NotificationCenter.default.addObserver(self, selector: #selector(close),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    if preview {
      for control in [address, user, port, hostKey, distro] { control.isEnabled = false }
      for action in [copy, save, forget, connect] { action.isEnabled = false }
      let notice = label(L("Demonstração · Para configurar o terminal, selecione Conexões nas fontes do painel."), 14, Palette.mint)
      body.insertArrangedSubview(notice, at: 1)
      return
    }
    do {
      if let profile = try TerminalProfile.load(machine) {
        if biometricUnlock {
          approval = TerminalApproval(machine, saved: profile, at: unlockedAt)
          message.text = L("Identidade confirmada. Escolha o ambiente e toque em Conectar.")
        }
        address.text = profile.address
        user.text = profile.user
        port.text = String(profile.port)
        hostKey.text = profile.hostKey
        distro.text = profile.distribution
      }
    } catch { show(L("Não foi possível abrir o perfil local.")) }
  }

  @objc private func changeShell() { distro.isHidden = !machine.isWindows || shell.selectedSegmentIndex != 1 }
  @objc private func close() {
    approval = nil
    expiry?.invalidate()
    authentication?.invalidate()
    authentication = nil
    navigationController?.dismiss(animated: UIApplication.shared.applicationState == .active)
  }
  private func show(_ text: String) {
    message.text = text
    UIAccessibility.post(notification: .announcement, argument: text)
  }
  private func authorize(_ reason: String, action: @escaping (TerminalSetup) throws -> Void) {
    guard !preview, authentication == nil else { return }
    approval = nil
    guard valid else { close(); return }
    view.endEditing(true)
    let context = LAContext()
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
      show(L("Configure um código de desbloqueio neste aparelho para usar o terminal."))
      return
    }
    authentication = context
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] ok, _ in
      DispatchQueue.main.async {
        guard let self, self.authentication === context, self.viewIfLoaded?.window != nil else { return }
        self.authentication = nil
        guard self.valid else { self.close(); return }
        guard ok else { self.show(L("Autenticação cancelada.")); return }
        do { try action(self) } catch let issue as AccessIssue {
          self.show(issue == .unauthorized ? L("Copie e autorize a chave pública do terminal primeiro.") : issue.title)
        } catch { self.show(L("Não foi possível acessar o perfil local.")) }
      }
    }
  }

  private func copyKey() {
    authorize(L("Obter a chave pública do terminal de %@", machine.title)) { screen in
      let key = try TerminalProfile.identity(for: screen.machine, create: true)
      let publicKey = String(openSSHPublicKey: key.publicKey)
      UIPasteboard.general.setItems([["public.utf8-plain-text": publicKey]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(180)])
      screen.show(L("Chave pública copiada neste aparelho por três minutos."))
    }
  }

  private func readForm() -> TerminalProfile? {
    func text(_ field: UITextField) -> String {
      (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let name = text(distro)
    let profile = TerminalProfile(address: text(address), port: Int(text(port)) ?? 0,
      user: text(user), hostKey: text(hostKey), distribution: name.isEmpty ? nil : name)
    if !distro.isHidden && name.isEmpty {
      show(L("Informe a distribuição WSL que deseja abrir."))
      return nil
    }
    do { try profile.validate(for: machine); return profile }
    catch { show(L("Confira o IP ou DNS, a porta, o usuário, a chave do servidor e a distribuição, se usada.")); return nil }
  }

  private func save() {
    guard let profile = readForm() else { return }
    authorize(L("Salvar o perfil de terminal de %@", machine.title)) { screen in
      try profile.save(screen.machine)
      screen.show(L("Perfil salvo apenas neste aparelho."))
    }
  }

  private func connect() {
    guard let profile = readForm(), let plan = TerminalPlan(machine: machine,
      useWSL: !distro.isHidden, distribution: profile.distribution,
      linuxShell: machine.isLinux ? TerminalPlan.LinuxShell.allCases[shell.selectedSegmentIndex] : .login) else { return }
    guard !preview, authentication == nil, valid else { return }
    if approval?.consume(machine, connecting: profile, at: ProcessInfo.processInfo.systemUptime) == true {
      do { try start(plan, profile) }
      catch { show(L("Confira a chave local e autorize a chave pública no servidor.")) }
      return
    }
    authorize(L("Abrir o terminal de %@ em %@", machine.title, plan.title)) { screen in
      try screen.start(plan, profile)
    }
  }

  private func start(_ plan: TerminalPlan, _ profile: TerminalProfile) throws {
    let key = try TerminalProfile.identity(for: machine)
    let terminal = TerminalScreen(machine: machine, plan: plan, profile: profile, identity: key)
    expiry?.invalidate()
    navigationController?.setViewControllers([terminal], animated: false)
  }

  private func forget() {
    let alert = UIAlertController(title: L("Esquecer o terminal de %@?", machine.title),
      message: L("Apaga o perfil e a chave privada do terminal neste aparelho. Remova também a chave pública no servidor. A coleta continua funcionando."), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    alert.addAction(UIAlertAction(title: L("Esquecer"), style: .destructive) { [weak self] _ in
      guard let self else { return }
      self.authorize(L("Apagar a chave do terminal de %@", self.machine.title)) { screen in
        try Vault.write(nil, to: TerminalProfile.keyAccount(screen.machine))
        try Vault.write(nil, to: TerminalProfile.account(screen.machine))
        screen.close()
      }
    })
    present(alert, animated: true)
  }
}
