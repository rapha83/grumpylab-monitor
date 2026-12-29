import LocalAuthentication
import Security
import UIKit

/// Serialize password operations, including failed attempts, away from the UI.
private actor TerminalCredentials {
  static let shared = TerminalCredentials()
  private let account = "terminal.password.v1"

  private func load() throws -> TerminalPassword? {
    guard let data = try Vault.read(account) else { return nil }
    return try JSONDecoder().decode(TerminalPassword.self, from: data)
  }

  private func save(_ record: TerminalPassword) throws {
    try Vault.write(JSONEncoder().encode(record), to: account)
  }

  func submit(current: String?, new: String?, confirmation: String) throws {
    if var record = try load() {
      guard let current else { throw PasswordIssue.unavailable }
      do { try record.verify(current, at: Date()) }
      catch {
        try save(record)
        throw error
      }
      if new == nil { try save(record); return }
    } else if current != nil || new == nil {
      // Never turn verification into enrollment if a Keychain item disappears.
      throw PasswordIssue.unavailable
    }
    guard let new else { throw PasswordIssue.unavailable }
    try save(TerminalPassword(new: new, confirmation: confirmation))
    TerminalBiometry.remove()
  }
}


private enum BiometricIssue: Error {
  case invalidated, denied
}

/// Receipt for the biometric set enrolled by the owner. The credential record only
/// stores its identifier. The SSH key and the local password are never copied here.
private enum TerminalBiometry {
  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: Bundle.main.bundleIdentifier ?? "lab.grumpy.monitor",
     kSecAttrAccount as String: "terminal.biometry.v1"]
  }

  static func remove() {
    SecItemDelete(query as CFDictionary)
  }

  static func enroll(_ id: UUID) throws {
    guard let access = SecAccessControlCreateWithFlags(nil,
      kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
    else { throw BiometricIssue.denied }
    var item = query
    item[kSecAttrAccessControl as String] = access
    item[kSecValueData as String] = Data(id.uuidString.utf8)
    remove()
    guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw BiometricIssue.denied }
  }

  static func verify(_ id: UUID, using context: LAContext) throws {
    var item = query
    item[kSecReturnData as String] = true
    item[kSecUseAuthenticationContext as String] = context
    var object: CFTypeRef?
    let status = SecItemCopyMatching(item as CFDictionary, &object)
    if status == errSecItemNotFound { throw BiometricIssue.invalidated }
    guard status == errSecSuccess, let value = object as? Data,
      value == Data(id.uuidString.utf8) else { throw BiometricIssue.denied }
  }
}

private extension TerminalCredentials {
  func status() throws -> (exists: Bool, enabled: Bool) {
    let record = try load()
    return (record != nil, record?.biometricID != nil)
  }

  func unlock(using context: LAContext) throws {
    guard var record = try load(), let id = record.biometricID else { throw BiometricIssue.invalidated }
    do { try TerminalBiometry.verify(id, using: context) }
    catch BiometricIssue.invalidated {
      record.biometricID = nil
      try save(record)
      throw BiometricIssue.invalidated
    }
    guard try load()?.biometricID == id else { throw BiometricIssue.invalidated }
  }

  func setBiometry(_ enabled: Bool, password: String, context: LAContext) async throws {
    try submit(current: password, new: nil, confirmation: "")
    guard var record = try load() else { throw PasswordIssue.unavailable }
    if !enabled {
      record.biometricID = nil
      try save(record)
      TerminalBiometry.remove()
      return
    }
    guard let before = try Vault.read(account),
      try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
        localizedReason: L("Ativar a biometria para abrir o terminal e a tela remota neste aparelho.")),
      try Vault.read(account) == before else { throw BiometricIssue.denied }
    let id = UUID()
    try TerminalBiometry.enroll(id)
    record.biometricID = id
    do { try save(record) } catch { TerminalBiometry.remove(); throw error }
  }
}

/// Both entry points and password management use the same device-local gate.
final class TerminalLock: UIViewController {
  private let machine: Machine?
  private let preview: Bool
  private let desktop: Bool
  private let current = UITextField(), password = UITextField(), confirmation = UITextField()
  private let heading = label("", 22, .white, .semibold)
  private let detail = label("", 14, Palette.muted)
  private let message = label("", 14, .systemOrange)
  private let submit = UIButton(type: .system)
  private var authentication: LAContext?
  private var enabled = false
  private let biometric = UIButton(type: .system)
  private let bioHint = label("", 13, Palette.muted)
  private var configured = false
  private var cancelled = false
  private var editingPassword: Bool { machine == nil || !configured }

  init(machine: Machine? = nil, preview: Bool = false, desktop: Bool = false) {
    self.desktop = desktop
    self.machine = machine
    self.preview = preview
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Palette.bg
    title = desktop ? L("Tela remota") : L("Senha do terminal")
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
    let scroll = UIScrollView()
    scroll.keyboardDismissMode = .interactive
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    let icon = glyph("lock.shield.fill", Palette.mint, 28)
    let header = line([icon, heading], gap: 12)
    for (field, text) in [(current, L("Senha atual")), (password, L("Nova senha")), (confirmation, L("Confirme a senha"))] {
      field.placeholder = text
      field.accessibilityLabel = text
      field.isSecureTextEntry = true
      field.autocapitalizationType = .none
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.smartDashesType = .no
      field.smartQuotesType = .no
      field.borderStyle = .roundedRect
      field.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
      field.addTarget(self, action: #selector(advance(_:)), for: .editingDidEndOnExit)
      field.isHidden = true
    }
    submit.configuration = .filled()
    submit.configuration?.baseBackgroundColor = Palette.mint
    submit.configuration?.baseForegroundColor = Palette.bg
    submit.configuration?.imagePadding = 8
    submit.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    submit.addTarget(self, action: #selector(confirm), for: .touchUpInside)
    submit.isEnabled = false
    biometric.configuration = .tinted()
    biometric.configuration?.baseForegroundColor = Palette.mint
    biometric.configuration?.imagePadding = 10
    biometric.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    biometric.addTarget(self, action: #selector(useBiometry), for: .touchUpInside)
    biometric.isHidden = true
    bioHint.isHidden = true
    let stack = surfacePanel([header, detail, current, message, biometric, bioHint,
                              password, confirmation, submit], gap: 14)
    stack.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(stack)
    sizeAccessForm(stack, in: scroll, maximum: 520)
    let content = scroll.contentLayoutGuide
    let safe = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: safe.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
      stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
      stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 28),
      stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
    ])
    NotificationCenter.default.addObserver(self, selector: #selector(close),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    Task { [weak self] in
      do {
        let status = try await TerminalCredentials.shared.status()
        self?.enabled = status.enabled
        self?.configure(status.exists)
      } catch {
        self?.heading.text = L("Acesso bloqueado")
        self?.submit.isHidden = true
        self?.message.text = L("Não foi possível acessar as Chaves deste aparelho. Feche e tente novamente.")
      }
    }
  }

  private func configure(_ exists: Bool) {
    configured = exists
    heading.text = editingPassword ? (exists ? L("Alterar senha") : L("Criar senha local")) : machine?.title
    detail.text = editingPassword
      ? L("Use de 8 a 128 caracteres. Esta senha protege o terminal e a tela remota neste aparelho. Ela não é enviada aos computadores.")
      : L("Digite a senha local do GrumpyLab.") + (preview ? L(" A demonstração não abre conexões.") : "")
    current.isHidden = !exists
    current.placeholder = editingPassword ? L("Senha atual") : L("Senha local")
    current.accessibilityLabel = current.placeholder
    current.returnKeyType = editingPassword ? .next : .go
    password.returnKeyType = .next
    confirmation.returnKeyType = .done
    password.isHidden = !editingPassword
    confirmation.isHidden = !editingPassword
    submit.configuration?.image = UIImage(systemName: editingPassword ? "lock.fill" : "lock.open.fill")
    submit.configuration?.title = editingPassword ? L("Salvar senha") : L("Desbloquear")
    submit.isEnabled = true
    biometric.isEnabled = true
    message.isHidden = true
    updateBiometry()
  }

  private func updateBiometry() {
    let context = LAContext()
    let canUse = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    let face = context.biometryType == .faceID
    let name = face ? "Face ID" : "Touch ID"
    let manage = machine == nil
    let visible = configured && (canUse || (manage && enabled))
    biometric.isHidden = !visible
    bioHint.isHidden = !visible || (enabled && !manage)
    guard visible else { return }
    let verb = enabled ? (manage ? L("Desativar") : L("Usar")) : L("Ativar")
    biometric.configuration?.title = "\(verb) \(name)"
    biometric.configuration?.image = UIImage(systemName: face ? "faceid" : "touchid")
    if enabled {
      if manage {
        bioHint.text = L("Para desativar, preencha apenas a senha atual. Alterar a senha também desativa a biometria.")
      } else {
        detail.text = L("Use %@ ou digite a senha local.", name) + (preview ? L(" Modo de demonstração.") : "")
      }
    } else {
      let scope = face ? L("O Face ID deste aparelho poderá abrir o terminal e a tela remota.") : L("Todas as digitais cadastradas neste aparelho poderão abrir o terminal e a tela remota.")
      bioHint.text = L("Para ativar, digite a senha atual e toque em Ativar %@. ", name) + scope
    }
  }

  private func open(_ machine: Machine, authenticatedWithBiometry: Bool) {
    let controller: UIViewController = desktop
      ? DesktopSetup(machine, preview: preview, biometricUnlock: authenticatedWithBiometry)
      : TerminalSetup(machine, preview: preview, biometricUnlock: authenticatedWithBiometry)
    navigationController?.setViewControllers([controller], animated: false)
  }

  @objc private func useBiometry() {
    guard configured, submit.isEnabled, !cancelled, authentication == nil else { return }
    let unlock = enabled && machine != nil
    let enable = !enabled
    let value = current.text ?? ""
    if !unlock && value.isEmpty {
      message.textColor = .systemOrange
      message.text = L("Digite primeiro a senha atual do terminal.")
      message.isHidden = false
      current.becomeFirstResponder()
      return
    }
    clear()
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.localizedReason = L("Desbloquear o acesso a %@.", machine?.title ?? "GrumpyLab")
    authentication = context
    submit.isEnabled = false
    biometric.isEnabled = false
    message.isHidden = true
    Task { [weak self] in
      defer { context.invalidate() }
      do {
        if unlock {
          try await TerminalCredentials.shared.unlock(using: context)
        } else {
          try await TerminalCredentials.shared.setBiometry(enable, password: value, context: context)
        }
        guard let self, !self.cancelled, self.authentication === context, self.viewIfLoaded?.window != nil else { return }
        self.authentication = nil
        if let machine = self.machine {
          self.open(machine, authenticatedWithBiometry: true)
        } else {
          self.enabled = enable
          self.configure(true)
          self.message.textColor = Palette.mint
          self.message.text = enable ? L("Biometria ativada.") : L("Biometria desativada.")
          self.message.isHidden = false
        }
      } catch {
        guard let self, !self.cancelled else { return }
        self.authentication = nil
        self.submit.isEnabled = true
        self.biometric.isEnabled = true
        self.message.isHidden = false
        self.message.textColor = .systemOrange
        if case BiometricIssue.invalidated = error {
          self.enabled = false
          self.configure(true)
          self.message.isHidden = false
          self.message.text = L("A biometria mudou. Use a senha local para ativá-la novamente.")
        } else {
          self.message.text = (error as? PasswordIssue)?.message ?? L("Biometria não confirmada. Tente novamente ou use a senha local.")
        }
        UIAccessibility.post(notification: .announcement, argument: self.message.text)
      }
    }
  }

  @objc private func advance(_ sender: UITextField) {
    if sender === current && editingPassword { password.becomeFirstResponder() }
    else if sender === password { confirmation.becomeFirstResponder() }
    else { confirm() }
  }

  private func clear() {
    for field in [current, password, confirmation] { field.text = nil }
    view.endEditing(true)
  }

  @objc private func close() {
    cancelled = true
    authentication?.invalidate()
    authentication = nil
    clear()
    navigationController?.dismiss(animated: UIApplication.shared.applicationState == .active)
  }

  @objc private func confirm() {
    guard submit.isEnabled, !cancelled else { return }
    let existing = configured ? current.text ?? "" : nil
    let replacement = editingPassword ? password.text ?? "" : nil
    let repeated = confirmation.text ?? ""
    clear()
    submit.isEnabled = false
    message.isHidden = true
    Task { [weak self] in
      do {
        try await TerminalCredentials.shared.submit(current: existing, new: replacement, confirmation: repeated)
        guard let self, !self.cancelled, self.viewIfLoaded?.window != nil else { return }
        if self.machine == nil { self.close(); return }
        if replacement != nil {
          self.configure(true)
          self.message.textColor = Palette.mint
          self.message.text = L("Senha criada. Digite-a para continuar.")
          self.message.isHidden = false
          return
        }
        guard let machine = self.machine else { return }
        self.open(machine, authenticatedWithBiometry: false)
      } catch {
        guard let self, !self.cancelled else { return }
        self.submit.isEnabled = true
        self.message.isHidden = false
        self.message.textColor = .systemOrange
        self.message.text = ((error as? PasswordIssue) ?? .unavailable).message
        UIAccessibility.post(notification: .announcement, argument: self.message.text)
      }
    }
  }
}
