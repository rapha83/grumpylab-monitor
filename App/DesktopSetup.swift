import LocalAuthentication
import UIKit

final class DesktopSetup: UIViewController {
  private let machine: Machine
  private let kind: DesktopProtocol
  private let preview: Bool
  private let biometricUnlock: Bool
  private let address = UITextField(), port = UITextField(), user = UITextField(), password = UITextField()
  private let message = label("", 14, .systemOrange)
  private let submit = UIButton(type: .system)
  private let forget = UIButton(type: .system)
  private var initialTarget: DesktopEndpoint?
  private var approval: DesktopCertificate?
  private var probe: WindowsDesktop?
  private var resolving = false
  private var authentication: LAContext?
  private let unlockedAt = ProcessInfo.processInfo.systemUptime
  private var expiry: Timer?
  private var closed = false
  private var profileKey: String { machine.desktopAccount }
  private var certificateKey: String { machine.certificateAccount }
  private var valid: Bool { !closed && !preview && ProcessInfo.processInfo.systemUptime - unlockedAt < 180 }
  private var endpoint: DesktopEndpoint? {
    DesktopEndpoint(machine, address: address.text ?? "", port: port.text ?? "", user: user.text ?? "", allowDNS: true)
  }

  init(_ machine: Machine, preview: Bool, biometricUnlock: Bool) {
    self.machine = machine
    kind = DesktopProtocol(machine)
    self.preview = preview
    self.biometricUnlock = biometricUnlock
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = L("Tela remota")
    view.backgroundColor = Palette.bg
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
    let scroll = UIScrollView()
    scroll.keyboardDismissMode = .interactive
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    let windows = kind == .rdp
    let header = line([glyph("desktopcomputer", Palette.mint, 26),
      column([label(machine.title, 22, .white, .semibold), label(kind.title, 14, Palette.muted)], gap: 3),
      UIView(), label(windows ? "RDP" : "VNC", 13, Palette.mint, .semibold)], gap: 12)
    func field(_ input: UITextField, _ title: String) -> UIStackView {
      input.borderStyle = .roundedRect
      input.accessibilityLabel = title
      input.autocorrectionType = .no
      input.autocapitalizationType = .none
      input.spellCheckingType = .no
      input.smartDashesType = .no
      input.smartQuotesType = .no
      input.returnKeyType = .next
      let minimum = input.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
      minimum.priority = UILayoutPriority(999)
      minimum.isActive = true
      input.addTarget(self, action: #selector(nextField(_:)), for: .editingDidEndOnExit)
      return column([label(title, 13, Palette.muted), input], gap: 4)
    }
    let host = field(address, L("Rede privada ou VPN"))
    let service = field(port, L("Porta"))
    service.widthAnchor.constraint(equalToConstant: 90).isActive = true
    address.keyboardType = .asciiCapable
    address.placeholder = L("IP ou DNS")
    port.keyboardType = .numberPad
    port.text = String(kind.port)
    user.placeholder = windows ? L("Usuário ou domínio\\usuário") : L("Nome curto da conta")
    let account = field(user, machine.isLinux ? L("Conta do Linux") : windows ? L("Conta do Windows") : L("Conta do macOS"))
    account.isHidden = kind == .vnc
    let secret = field(password, machine.isLinux ? (windows ? L("Senha do Linux") : L("Senha VNC")) : windows ? L("Senha do Windows") : L("Senha do Mac"))
    password.isSecureTextEntry = true
    password.textContentType = .password
    password.returnKeyType = .go
    password.placeholder = kind == .vnc ? L("Até 8 bytes") : machine.isLinux ? L("Senha da conta") : windows ? L("Use a senha da conta, não o PIN") : L("Senha de início de sessão")
    let network = line([host, service], gap: 12)
    network.alignment = .bottom
    let fields = surfacePanel([network, account, secret,
      label(L("A senha é solicitada a cada sessão."), 13, Palette.muted)], gap: 12)
    let notice = surfacePanel([
      line([glyph("eye", Palette.mint, 17), label(L("Começa em visualização"), 15, .white, .semibold)]),
      label(machine.isLinux
        ? (windows ? L("Confira o certificado RDP antes de conectar. Ative Controle para enviar cliques e teclas.")
           : L("Use VNC apenas em uma rede confiável ou VPN. A imagem e as teclas não são criptografadas pelo VNC."))
        : windows
        ? L("A sessão RDP pode bloquear a tela local do Windows. Para enviar cliques e teclas, ative Controle depois de conectar.")
        : L("Use apenas em uma rede confiável. A imagem e as teclas do VNC não têm criptografia de ponta a ponta. A tela também fica visível no Mac."),
        14, Palette.muted)
    ])
    submit.configuration = .filled()
    submit.configuration?.baseBackgroundColor = Palette.mint
    submit.configuration?.baseForegroundColor = Palette.bg
    submit.configuration?.imagePadding = 8
    submit.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    submit.addTarget(self, action: #selector(connect), for: .touchUpInside)
    forget.configuration = .plain()
    forget.configuration?.title = L("Remover aprovação do certificado")
    forget.configuration?.baseForegroundColor = Palette.muted
    forget.addTarget(self, action: #selector(forgetPin), for: .touchUpInside)
    message.isHidden = true
    let body = column([header, fields, notice, message, submit, forget], gap: 16)
    scroll.addSubview(body)
    body.translatesAutoresizingMaskIntoConstraints = false
    let frame = scroll.frameLayoutGuide, content = scroll.contentLayoutGuide
    sizeAccessForm(body, in: scroll, maximum: 580)
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      content.widthAnchor.constraint(equalTo: frame.widthAnchor),
      body.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
      body.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
      body.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22)
    ])
    NotificationCenter.default.addObserver(self, selector: #selector(close),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    expiry = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.close() }
    }
    for input in [address, port, user] {
      input.addTarget(self, action: #selector(refresh), for: .editingChanged)
    }
    if preview {
      show(L("A demonstração não abre conexões. Selecione Conexões no painel."))
    } else {
      do {
        let target = try Destination.load(machine)
        let saved = try Vault.read(profileKey).map { try JSONDecoder().decode(DesktopEndpoint.self, from: $0) }
        let previous = saved?.kind == kind ? saved : nil
        address.text = previous?.address ?? target.flatMap { ServerAddress($0.address)?.kind == .publicIP ? nil : $0.address }
        user.text = target?.user
        if let saved, saved.address == address.text, saved.kind == kind {
          user.text = saved.user
          port.text = String(saved.port)
        }
        initialTarget = endpoint
        if windows, let data = try Vault.read(certificateKey) {
          approval = try JSONDecoder().decode(DesktopCertificate.self, from: data)
        }
      } catch {
        show(L("Não foi possível ler as Chaves deste aparelho. Feche e tente novamente."))
        closed = true
      }
    }
    refresh()
  }

  @objc private func nextField(_ field: UITextField) {
    if field === address { port.becomeFirstResponder() }
    else if field === port { user.becomeFirstResponder() }
    else if field === user && password.isEnabled { password.becomeFirstResponder() }
    else { connect() }
  }

  @objc private func refresh() {
    let busy = resolving || !valid || authentication != nil || probe != nil
    let check = kind == .rdp && !(endpoint.map { approval?.matches($0) == true } ?? false)
    for input in [address, port, user] { input.isEnabled = !busy }
    password.isEnabled = !check && !busy
    password.superview?.isHidden = check
    if check { password.text = nil }
    submit.configuration?.title = check ? L("Verificar certificado") : L("Abrir tela")
    submit.configuration?.image = UIImage(systemName: check ? "lock.shield" : "desktopcomputer")
    submit.configuration?.showsActivityIndicator = resolving || probe != nil
    submit.isEnabled = !busy
    forget.isHidden = approval == nil
    forget.isEnabled = !busy
  }

  private func show(_ text: String, ok: Bool = false) {
    message.textColor = ok ? Palette.mint : .systemOrange
    message.text = text
    message.isHidden = false
  }

  @objc private func close() {
    expiry?.invalidate()
    closed = true
    password.text = nil
    authentication?.invalidate()
    probe?.stop()
    probe = nil
    navigationController?.dismiss(animated: UIApplication.shared.applicationState == .active)
  }

  @objc private func forgetPin() {
    let alert = UIAlertController(title: L("Remover a aprovação?"), message: L("Será necessário conferir o certificado RDP novamente."), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    alert.addAction(UIAlertAction(title: L("Remover"), style: .destructive) { [weak self] _ in
      guard let self, self.valid else { return }
      do {
        try Vault.write(nil, to: self.certificateKey)
        self.approval = nil
        self.message.isHidden = true
        self.refresh()
      } catch { self.show(L("Não foi possível remover a aprovação.")) }
    })
    present(alert, animated: true)
  }

  @objc private func connect() {
    guard valid, !resolving, authentication == nil, probe == nil else { return }
    view.endEditing(true)
    guard let target = endpoint else {
      if ServerAddress((address.text ?? "").trimmingCharacters(in: .whitespaces))?.kind == .publicIP {
        show(AccessIssue.privateOnly.title)
      } else {
        show(L("Confira o IP privado ou DNS, a porta e a conta do computador."))
      }
      return
    }
    message.isHidden = true
    resolving = true
    refresh()
    Task { [weak self] in
      do {
        let routes = try await AddressLookup.resolve(target.address, privateOnly: true)
        guard let self, self.valid else { return }
        self.resolving = false
        self.refresh()
        guard self.endpoint == target, let ip = routes.first,
              let route = DesktopEndpoint(self.machine, address: ip, port: String(target.port), user: target.user)
        else { return }
        self.connectResolved(target, via: route)
      } catch {
        guard let self, self.valid else { return }
        self.resolving = false
        self.password.text = nil
        self.refresh()
        self.show((error as? AccessIssue ?? .unavailable).title)
      }
    }
  }

  // The certificate and saved profile follow the name. The transport only
  // receives the exact private numeric address selected for this attempt.
  private func connectResolved(_ target: DesktopEndpoint, via route: DesktopEndpoint) {
    if kind == .rdp && approval?.matches(target) != true {
      probe = WindowsDesktop(route, pin: "") { [weak self] event in
        guard let self, self.valid, self.probe != nil else { return }
        self.probe = nil
        self.refresh()
        switch event {
        case let .certificate(value): self.confirm(value, for: target)
        case let .failed(reason): self.show(reason)
        case .progress, .frame, .patches: break
        }
      }
      refresh()
      probe?.start("")
      return
    }
    guard let secret = password.text, !secret.isEmpty, !secret.utf8.contains(0),
      secret.utf8.count < (kind == .vnc ? 9 : kind == .rdp ? 512 : 64) else {
      show(kind == .vnc ? L("Digite a senha VNC com até 8 bytes.") : kind == .rdp ? L("Digite a senha da conta RDP.") : L("Digite a senha do Mac com até 63 bytes."))
      return
    }
    if biometricUnlock && initialTarget == target && ProcessInfo.processInfo.systemUptime - unlockedAt < 45 {
      open(target, via: route)
      return
    }
    let context = LAContext()
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
      show(L("Ative o código de desbloqueio do aparelho para conectar."))
      return
    }
    authentication = context
    refresh()
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L("Abrir a tela de %@", machine.title)) { [weak self] ok, _ in
      DispatchQueue.main.async {
        guard let self, self.authentication === context, self.valid else { return }
        self.authentication = nil
        self.refresh()
        if ok && self.endpoint == target { self.open(target, via: route) }
        else { self.password.text = nil; self.show(L("Acesso cancelado.")) }
      }
    }
  }

  private func confirm(_ value: String, for target: DesktopEndpoint) {
    let cert = DesktopCertificate(address: target.address, port: target.port, sha256: value)
    guard cert.matches(target) else { show(L("Certificado inválido.")); return }
    // An optional reference is placed in the sandbox over a trusted local USB pairing.
    // It is never sufficient to approve a certificate or to replace a saved pin.
    let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("desktop-reference.json")
    let reference = try? JSONDecoder().decode(DesktopCertificate.self, from: Data(contentsOf: url))
    let matched = reference?.matches(target) == true
    if matched && reference?.sha256 != value {
      show(L("O certificado difere da referência local. Confira o servidor RDP antes de conectar."))
      return
    }
    let text = matched ? L("Confere com o certificado verificado no servidor.")
      : L("Compare a impressão digital SHA-256 com a do servidor RDP antes de aprovar.")
    let rows = stride(from: 0, to: 64, by: 16).map { String(value.dropFirst($0).prefix(16)).uppercased() }
    let alert = UIAlertController(title: L("Certificado RDP"), message: text + "\n\n" + rows.joined(separator: "\n"), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    alert.addAction(UIAlertAction(title: L("Aprovar"), style: .default) { [weak self] _ in
      guard let self, self.valid, self.endpoint == target else { return }
      do {
        try Vault.write(JSONEncoder().encode(cert), to: self.certificateKey)
        if matched { try? FileManager.default.removeItem(at: url) }
        self.approval = cert
        self.refresh()
        self.show(L("Certificado aprovado neste aparelho."), ok: true)
      } catch { self.show(L("Não foi possível salvar a aprovação.")) }
    })
    present(alert, animated: true)
  }

  private func open(_ target: DesktopEndpoint, via route: DesktopEndpoint) {
    guard valid, let secret = password.text, !secret.isEmpty else { return }
    if kind == .rdp && approval?.matches(target) != true { return }
    let pin = kind == .rdp ? (approval?.sha256 ?? "") : ""
    password.text = nil
    expiry?.invalidate()
    closed = true
    NotificationCenter.default.removeObserver(self)
    let viewer = DesktopScreen(machine, endpoint: target, route: route, pin: pin, password: secret)
    navigationController?.setViewControllers([viewer], animated: false)
  }
}
