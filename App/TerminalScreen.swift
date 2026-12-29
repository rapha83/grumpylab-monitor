import NIOSSH
import SwiftTerm
import UIKit

final class TerminalScreen: UIViewController, TerminalViewDelegate {
  private let machine: Machine
  private let plan: TerminalPlan
  private var key: NIOSSHPrivateKey?
  private let transport: InteractiveSSH
  private var task: Task<Void, Never>?
  private let terminal = TerminalView(frame: CGRect(x: 0, y: 0, width: 360, height: 360))
  private let state = single(L("Conectando…"), 13, Palette.muted, .medium)
  private let banner = UIView()
  private var screenKeyboardFrame: CGRect?
  private var keyboardVisible = false
  private lazy var keyboardButton = UIBarButtonItem(image: UIImage(systemName: "keyboard"),
    style: .plain, target: self, action: #selector(toggleKeyboard))
  private lazy var keyBar = TerminalKeyBar(terminal: terminal) { [weak self] in self?.hideKeyboard() }
  private var stopped = false
  private lazy var shortcuts: UIStackView = {
    @MainActor func key(_ name: String, _ sequence: String) -> UIButton {
      let button = UIButton(type: .system)
      var style = UIButton.Configuration.tinted()
      style.title = name
      style.baseForegroundColor = Palette.mint
      button.configuration = style
      button.addAction(UIAction { [weak self] _ in
        Task { @MainActor in self?.transport.send(Array(sequence.utf8)[...]) }
      }, for: .touchUpInside)
      return button
    }
    let show = button(L("Teclado"), symbol: "keyboard") { [weak self] in self?.toggleKeyboard() }
    let grid = column([
      line([show, key("Ctrl+L", "\u{C}"), key("Enter", "\r")], even: true),
      line([key("Esc", "\u{1B}"), key("Tab", "\t"), key("Ctrl+C", "\u{3}")], even: true),
      line([key("←", "\u{1B}[D"), key("↑", "\u{1B}[A"), key("↓", "\u{1B}[B"), key("→", "\u{1B}[C")], even: true)
    ])
    grid.distribution = .fillEqually
    grid.isUserInteractionEnabled = false
    grid.isHidden = true
    return grid
  }()

  init(machine: Machine, plan: TerminalPlan, profile: TerminalProfile, identity: NIOSSHPrivateKey) {
    self.machine = machine
    self.plan = plan
    self.key = identity
    transport = InteractiveSSH(destination: profile.destination)
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Palette.bg
    navigationItem.hidesBackButton = true
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close,
      target: self, action: #selector(disconnect))
    navigationItem.leftBarButtonItem?.accessibilityLabel = L("Desconectar")
    navigationItem.title = machine.title
    terminal.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
    terminal.nativeBackgroundColor = Palette.bg
    terminal.nativeForegroundColor = .white
    terminal.terminalDelegate = self
    terminal.linkReporting = .none
    terminal.changeScrollback(1000)
    terminal.isUserInteractionEnabled = false
    // SwiftTerm's default keyboard button switches to a second input view.
    // Keep the system keyboard and reserve our own row inside the visible region.
    terminal.inputAccessoryView = nil
    terminal.contentInsetAdjustmentBehavior = .never
    terminal.clipsToBounds = true
    view.keyboardLayoutGuide.followsUndockedKeyboard = true
    navigationItem.rightBarButtonItem = keyboardButton
    keyboardButton.accessibilityLabel = L("Mostrar teclado")
    keyboardButton.isEnabled = false
    keyBar.isHidden = true
    view.addSubview(keyBar)
    view.addSubview(terminal)
    let target = single(machine.shortTitle + " · " + plan.title, 13, .white, .semibold)
    target.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let stop = button(L("Desconectar"), symbol: "power") { [weak self] in self?.disconnect() }
    stop.configuration?.baseForegroundColor = .systemRed
    let info = line([glyph("lock.fill", Palette.mint, 12), target, UIView(), state, stop], gap: 6)
    banner.backgroundColor = Palette.card
    banner.addSubview(info)
    info.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      info.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 10),
      info.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -4),
      info.centerYAnchor.constraint(equalTo: banner.centerYAnchor)
    ])
    view.addSubview(banner)
    view.addSubview(shortcuts)
    let center = NotificationCenter.default
    for event in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillChangeFrameNotification,
                  UIResponder.keyboardDidChangeFrameNotification, UIResponder.keyboardDidShowNotification,
                  UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
      center.addObserver(self, selector: #selector(keyboardChanged(_:)), name: event, object: nil)
    }
    center.addObserver(self, selector: #selector(obscure), name: UIApplication.willResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(reveal), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(disconnect), name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(disconnect), name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
    center.addObserver(self, selector: #selector(stopSession), name: UIScene.didDisconnectNotification, object: nil)
  }

  @objc private func toggleKeyboard() {
    guard !stopped, terminal.isUserInteractionEnabled else { return }
    if keyboardVisible { hideKeyboard(); return }
    if terminal.isFirstResponder { _ = terminal.resignFirstResponder() }
    screenKeyboardFrame = nil
    _ = terminal.becomeFirstResponder()
  }

  private func hideKeyboard() {
    terminal.controlModifier = false
    terminal.metaModifier = false
    _ = terminal.resignFirstResponder()
    screenKeyboardFrame = .null
    view.setNeedsLayout()
  }

  @objc private func keyboardChanged(_ note: Notification) {
    guard !stopped, viewIfLoaded?.window != nil else { return }
    let hide = note.name == UIResponder.keyboardWillHideNotification ||
      note.name == UIResponder.keyboardDidHideNotification
    guard terminal.isFirstResponder || keyboardVisible || hide else { return }
    let info = note.userInfo
    if hide { screenKeyboardFrame = .null }
    else if let frame = info?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
      screenKeyboardFrame = frame
    }
    view.setNeedsLayout()
    let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0
    let curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 0
    let options = UIView.AnimationOptions(rawValue: curve << 16).union([.beginFromCurrentState, .allowUserInteraction])
    if duration > 0 && (note.name == UIResponder.keyboardWillChangeFrameNotification ||
        note.name == UIResponder.keyboardWillShowNotification || note.name == UIResponder.keyboardWillHideNotification) {
      UIView.animate(withDuration: duration, delay: 0, options: options) { self.view.layoutIfNeeded() }
    }
  }

  private func keyboardFrame() -> CGRect {
    guard terminal.isFirstResponder, let window = view.window else { return .null }
    if let frame = screenKeyboardFrame {
      guard !frame.isNull else { return .null }
      return view.convert(frame, from: window.screen.coordinateSpace)
    }
    return view.keyboardLayoutGuide.layoutFrame
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let safe = view.safeAreaLayoutGuide.layoutFrame
    let visible = TerminalLayout.available(in: safe, avoiding: keyboardFrame())
    var region = visible
    if keyboardVisible != (visible != safe) {
      keyboardVisible = visible != safe
      keyboardButton.image = UIImage(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
      keyboardButton.accessibilityLabel = keyboardVisible ? L("Recolher teclado e atalhos") : L("Mostrar teclado")
      if !keyboardVisible { terminal.controlModifier = false }
    }
    shortcuts.isHidden = true
    guard !region.isEmpty else {
      banner.isHidden = true
      keyBar.isHidden = true
      terminal.alpha = 0
      return
    }
    #if compiler(>=6.4)
    if #available(iOS 27.1, macCatalyst 27.1, *),
       let fold = view.reservedRegions(kind: .division).first(where: { $0.isActive }) {
      let layout = PanelLayout.desk(in: safe, division: fold.frame, bottom: visible.maxY)
        ?? PanelLayout.arrange(area: region, phone: true, division: fold.frame)
      region = layout.first
      if let controls = layout.second, !keyboardVisible {
        let width = min(520, controls.width - 24)
        shortcuts.frame = CGRect(x: controls.midX - width / 2, y: controls.midY - 75,
          width: width, height: 150)
        shortcuts.isHidden = false
      }
    }
    #endif
    let layout = TerminalLayout(region: region, keyboardVisible: keyboardVisible)
    banner.isHidden = layout.banner.isEmpty
    if !banner.isHidden { banner.frame = layout.banner }
    keyBar.isHidden = layout.keys == nil
    if let row = layout.keys { keyBar.frame = row }
    guard layout.text.height >= 24, layout.text.width >= 100 else { terminal.alpha = 0; return }
    terminal.alpha = 1
    guard terminal.frame != layout.text else { return }
    let atBottom = !terminal.canScroll || terminal.scrollPosition >= 1
    terminal.frame = layout.text
    // The grid and the remote PTY must use the same number of complete rows.
    terminal.layoutIfNeeded()
    if atBottom && terminal.canScroll { terminal.scroll(toPosition: 1) }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard let identity = key, !stopped else { return }
    key = nil
    let grid = terminal.terminalDimensions
    let start = TerminalSize(grid.cols > 0 ? grid.cols : 80, grid.rows > 0 ? grid.rows : 24)
    task = Task { [weak self, transport, plan] in
      do {
        try await transport.run(identity: identity, plan: plan, size: start, connected: { [weak self] in
          guard let self, !self.stopped else { return }
          self.state.text = L("Conectado")
          self.state.textColor = Palette.mint
          self.keyboardButton.isEnabled = true
          self.terminal.isUserInteractionEnabled = true
          self.shortcuts.isUserInteractionEnabled = true
          _ = self.terminal.becomeFirstResponder()
        }, receive: { [weak self] bytes in
          guard let self, !self.stopped else { return }
          self.terminal.feed(byteArray: bytes[...])
        })
        self?.ended(L("O servidor encerrou a sessão."))
      } catch let issue as AccessIssue {
        self?.ended(issue == .timeout ? L("O servidor demorou a abrir o terminal.") : issue.title)
      } catch let issue as TerminalFailure { self?.ended(issue.message) }
      catch { self?.ended(L("Não foi possível abrir o terminal SSH.")) }
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if isMovingFromParent || navigationController?.isBeingDismissed == true { stopSession() }
  }

  private func ended(_ reason: String) {
    guard !stopped else { return }
    stopSession()
    let alert = UIAlertController(title: L("Terminal desconectado"), message: reason, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: L("Voltar"), style: .default) { [weak self] _ in self?.disconnect() })
    present(alert, animated: true)
  }

  @objc private func obscure() { terminal.isHidden = true }
  @objc private func reveal() { terminal.isHidden = stopped }
  @objc private func stopSession() {
    guard !stopped else { return }
    stopped = true
    key = nil
    task?.cancel()
    task = nil
    transport.close()
    keyboardButton.isEnabled = false
    keyBar.isHidden = true
    shortcuts.isUserInteractionEnabled = false
    terminal.terminalDelegate = nil
    _ = terminal.resignFirstResponder()
    terminal.isHidden = true
    terminal.removeFromSuperview()
    state.text = L("Desconectado")
    state.textColor = Palette.muted
  }
  @objc private func disconnect() {
    stopSession()
    navigationController?.dismiss(animated: UIApplication.shared.applicationState == .active)
  }
  func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
    guard newCols > 0, newRows > 0 else { return }
    transport.resize(TerminalSize(newCols, newRows))
  }

  func send(source: TerminalView, data: ArraySlice<UInt8>) { transport.send(data) }
  func setTerminalTitle(source: TerminalView, title: String) {}
  func scrolled(source: TerminalView, position: Double) {}
  func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
  func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
  func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}
  func clipboardCopy(source: TerminalView, content: Data) {}
  func clipboardRead(source: TerminalView) -> Data? { nil }
}
