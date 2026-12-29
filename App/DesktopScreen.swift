import UIKit

/// Send key events directly. There is no text buffer, paste integration or command history.
private final class DesktopKeyboard: UIView, UIKeyInput {
  var emit: ((DesktopInput) -> Void)?
  override var canBecomeFirstResponder: Bool { true }
  var hasText: Bool { true }
  var autocorrectionType: UITextAutocorrectionType = .no
  var autocapitalizationType: UITextAutocapitalizationType = .none
  var spellCheckingType: UITextSpellCheckingType = .no
  var smartDashesType: UITextSmartDashesType = .no
  var smartQuotesType: UITextSmartQuotesType = .no
  var isSecureTextEntry = true
  func deleteBackward() { emit?(.key(.backspace)) }
  func insertText(_ text: String) {
    if text == "\r" || text == "\n" { emit?(.key(.enter)) }
    else if text == "\t" { emit?(.key(.tab)) }
    else if !text.isEmpty && text.utf8.count <= 256 { emit?(.text(text)) }
  }
  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
}

final class DesktopScreen: UIViewController, UIScrollViewDelegate {
  private let machine: Machine
  private let target: DesktopEndpoint
  private let route: DesktopEndpoint
  private let pin: String
  private var password: String?
  private var session: DesktopSession?
  private let viewport = UIScrollView()
  private let canvas = UIImageView()
  private var layersByTile: [Int: CALayer] = [:]
  private var frames: [(time: Double, cost: Double)] = []
  private var hasImage: Bool { canvas.image != nil || !layersByTile.isEmpty }
  private let keyboard = DesktopKeyboard()
  private let state = label(L("Conectando…"), 16, Palette.muted, .medium)
  private let mode = UIButton(type: .system)
  private let typing = UIButton(type: .system)
  private let expand = UIButton(type: .system)
  private let shrink = UIButton(type: .system)
  private let deskPad = UIView()
  private let deskHint = UILabel()
  private let deskButtons = UIStackView()
  private var deskGestures: [UIGestureRecognizer] = []
  private var deskBottom: NSLayoutConstraint!
  private var onDesk = false
  private var previousMouse = false
  private let toolbar = UIStackView()
  private var normalBottom: NSLayoutConstraint!
  private var expandedBottom: NSLayoutConstraint!
  private var fullScreen = false
  override var prefersStatusBarHidden: Bool { fullScreen }
  override var prefersHomeIndicatorAutoHidden: Bool { fullScreen }

  private let mouse = UIBarButtonItem()
  private let arrow = UIView(frame: CGRect(x: 0, y: 0, width: 24, height: 30))
  private var cursor = DesktopCursor()
  private var trackpad = false
  private let motion = UIPanGestureRecognizer()
  private let dragGesture = UILongPressGestureRecognizer()
  private let doubleTap = UITapGestureRecognizer()
  private var drag = DesktopDrag()
  private var dragOrigin = CGPoint.zero
  private let keys = UIButton(type: .system)
  private let spinner = UIActivityIndicatorView(style: .medium)
  private var control = DesktopControl()
  private var previousSize: CGSize = .zero
  private var stopped = false
  private var deadline: DispatchWorkItem?
  private var wheelOrigin: CGFloat = 0

  init(_ machine: Machine, endpoint: DesktopEndpoint, route: DesktopEndpoint, pin: String, password: String) {
    self.machine = machine
    target = endpoint
    self.route = route
    self.pin = pin
    self.password = password
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = machine.title
    view.backgroundColor = Palette.bg
    let closeButton = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
    closeButton.accessibilityLabel = L("Desconectar")
    let reset = UIBarButtonItem(image: UIImage(systemName: "arrow.counterclockwise"),
      style: .plain, target: self, action: #selector(fit))
    reset.accessibilityLabel = L("Reajustar zoom")
    navigationItem.leftBarButtonItems = [closeButton, reset]
    let info = UIBarButtonItem(image: UIImage(systemName: "questionmark.circle"),
      style: .plain, target: self, action: #selector(help))
    info.accessibilityLabel = L("Ajuda e desempenho")
    mouse.target = self
    mouse.action = #selector(toggleMouse)
    navigationItem.rightBarButtonItems = [info, mouse]

    viewport.delegate = self
    viewport.backgroundColor = .black
    viewport.contentInsetAdjustmentBehavior = .never
    viewport.showsHorizontalScrollIndicator = false
    viewport.showsVerticalScrollIndicator = false
    viewport.bouncesZoom = false
    viewport.addSubview(canvas)
    canvas.isUserInteractionEnabled = true
    canvas.accessibilityLabel = L("Tela de %@", machine.title)
    let tap = UITapGestureRecognizer(target: self, action: #selector(click(_:)))
    let hold = UILongPressGestureRecognizer(target: self, action: #selector(secondary(_:)))
    let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheel(_:)))
    wheel.minimumNumberOfTouches = 2
    wheel.maximumNumberOfTouches = 2
    wheel.delegate = self
    viewport.panGestureRecognizer.maximumNumberOfTouches = 1
    motion.maximumNumberOfTouches = 1
    motion.addTarget(self, action: #selector(moveCursor(_:)))
    viewport.addGestureRecognizer(motion)
    // A short first tap and a held second touch pick up the item without a preceding click.
    dragGesture.numberOfTapsRequired = 1
    dragGesture.minimumPressDuration = 0.22
    dragGesture.addTarget(self, action: #selector(dragCursor(_:)))
    viewport.addGestureRecognizer(dragGesture)
    doubleTap.numberOfTapsRequired = 2
    doubleTap.addTarget(self, action: #selector(doubleClick))
    viewport.addGestureRecognizer(doubleTap)
    tap.require(toFail: doubleTap)
    tap.require(toFail: dragGesture)
    tap.require(toFail: motion)
    motion.require(toFail: hold)
    tap.require(toFail: hold)
    let shape = CAShapeLayer()
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 2, y: 2))
    for (x, y) in [(21, 16), (13, 17), (18, 26), (13, 28), (8, 19), (2, 25)] {
      path.addLine(to: CGPoint(x: x, y: y))
    }
    path.close()
    shape.path = path.cgPath
    shape.fillColor = UIColor.white.cgColor
    shape.strokeColor = UIColor.black.cgColor
    shape.lineJoin = .round
    shape.lineWidth = 2
    arrow.layer.addSublayer(shape)
    arrow.isUserInteractionEnabled = false
    viewport.addSubview(arrow)
    viewport.addGestureRecognizer(tap)
    viewport.addGestureRecognizer(hold)
    viewport.addGestureRecognizer(wheel)
    deskGestures = [tap, hold, wheel, motion, dragGesture, doubleTap]
    view.addSubview(keyboard)
    keyboard.emit = { [weak self] in self?.send($0) }

    func tool(_ b: UIButton, _ symbol: String, _ name: String) {
      b.configuration = .plain()
      b.configuration?.image = UIImage(systemName: symbol)
      b.configuration?.contentInsets = .init(top: 4, leading: 4, bottom: 4, trailing: 4)
      b.accessibilityLabel = name
      b.widthAnchor.constraint(equalToConstant: 44).isActive = true
      b.heightAnchor.constraint(equalToConstant: 44).isActive = true
    }
    tool(expand, "arrow.up.left.and.arrow.down.right", L("Tela cheia"))
    tool(shrink, "arrow.down.right.and.arrow.up.left", L("Sair da tela cheia"))
    shrink.configuration?.image = UIImage(systemName: "arrow.down.right.and.arrow.up.left") ?? UIImage(systemName: "xmark")
    shrink.backgroundColor = UIColor.black.withAlphaComponent(0.65)
    shrink.tintColor = .white
    shrink.layer.cornerRadius = 22
    shrink.isHidden = true
    tool(typing, "keyboard", L("Mostrar ou ocultar teclado"))
    tool(keys, "command", L("Teclas especiais"))
    keys.menu = UIMenu(children: [("Esc", DesktopKey.escape), ("Tab", .tab), ("Enter", .enter),
      ("←", .left), ("↑", .up), ("↓", .down), ("→", .right)].map { name, key in
      UIAction(title: name) { [weak self] _ in self?.send(.key(key)) }
    })
    keys.showsMenuAsPrimaryAction = true
    expand.addTarget(self, action: #selector(toggleFullScreen), for: .touchUpInside)
    shrink.addTarget(self, action: #selector(toggleFullScreen), for: .touchUpInside)
    typing.addTarget(self, action: #selector(toggleKeyboard), for: .touchUpInside)
    mode.configuration = .tinted()
    mode.configuration?.imagePadding = 6
    mode.titleLabel?.adjustsFontSizeToFitWidth = true
    mode.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    mode.addTarget(self, action: #selector(toggleControl), for: .touchUpInside)
    let tools = toolbar
    tools.axis = .horizontal
    tools.alignment = .center
    tools.spacing = 3
    [mode, UIView(), expand, keys, typing].forEach { tools.addArrangedSubview($0) }
    tools.isLayoutMarginsRelativeArrangement = true
    tools.directionalLayoutMargins = .init(top: 4, leading: 8, bottom: 4, trailing: 8)
    state.textAlignment = .center
    spinner.color = Palette.mint
    spinner.startAnimating()
    state.setContentCompressionResistancePriority(.required, for: .vertical)
    state.numberOfLines = 0
    state.lineBreakMode = .byWordWrapping
    let status = column([spinner, state], gap: 14)
    status.alignment = .center
    let preferred = status.widthAnchor.constraint(equalToConstant: 520)
    preferred.priority = UILayoutPriority(999)
    state.widthAnchor.constraint(equalTo: status.widthAnchor).isActive = true
    preferred.isActive = true
    for item in [viewport, status, tools, shrink] {
      view.addSubview(item)
      item.translatesAutoresizingMaskIntoConstraints = false
    }
    let safe = view.safeAreaLayoutGuide
    configureDesk()
    deskBottom = viewport.bottomAnchor.constraint(equalTo: view.topAnchor)
    normalBottom = viewport.bottomAnchor.constraint(equalTo: tools.topAnchor)
    expandedBottom = viewport.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
    NSLayoutConstraint.activate([
      shrink.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),
      shrink.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
      viewport.topAnchor.constraint(equalTo: safe.topAnchor),
      normalBottom,
      viewport.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
      viewport.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      tools.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
      tools.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      tools.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      status.centerXAnchor.constraint(equalTo: viewport.centerXAnchor),
      status.centerYAnchor.constraint(equalTo: viewport.centerYAnchor),
      status.widthAnchor.constraint(lessThanOrEqualTo: viewport.widthAnchor, constant: -36),
      status.widthAnchor.constraint(lessThanOrEqualToConstant: 520)
    ])
    let notifications = NotificationCenter.default
    notifications.addObserver(self, selector: #selector(obscure), name: UIApplication.willResignActiveNotification, object: nil)
    notifications.addObserver(self, selector: #selector(reveal), name: UIApplication.didBecomeActiveNotification, object: nil)
    notifications.addObserver(self, selector: #selector(close), name: UIApplication.didEnterBackgroundNotification, object: nil)
    updateTools()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !stopped, let password else { return }
    self.password = nil
    let output: (DesktopEvent) -> Void = { [weak self] event in self?.receive(event) }
    session = target.kind == .rdp ? WindowsDesktop(route, pin: pin, output: output)
                                  : MacDesktop(route, output: output)
    waitFor(.opening)
    session?.start(password)
  }

  private func waitFor(_ phase: ScreenProgress) {
    guard !hasImage else { return }
    deadline?.cancel()
    let vnc = machine.isLinux && !machine.usesRDP
    state.text = vnc && phase == .login ? L("Aguardando autorização VNC…") : phase.title
    let task = DispatchWorkItem { [weak self] in
      guard let self, !self.stopped, !self.hasImage else { return }
      self.end(vnc && (phase == .login || phase == .firstFrame) ? L("O servidor VNC não confirmou a sessão. Confira o serviço e a senha.") : phase.timeout)
    }
    deadline = task
    DispatchQueue.main.asyncAfter(deadline: .now() + (phase == .login ? 75 : phase == .firstFrame ? 60 : 25), execute: task)
  }

  private func configureDesk() {
    deskPad.backgroundColor = Palette.card
    deskPad.layer.cornerRadius = 18
    deskPad.isHidden = true
    deskHint.textColor = Palette.muted
    deskHint.font = .systemFont(ofSize: 14, weight: .medium)
    deskHint.numberOfLines = 2
    deskHint.textAlignment = .center
    deskPad.addSubview(deskHint)
    let activate = UITapGestureRecognizer(target: self, action: #selector(toggleMouse))
    activate.name = "activatePad"
    deskPad.addGestureRecognizer(activate)
    deskButtons.distribution = .fillEqually
    deskButtons.spacing = 10
    deskButtons.isHidden = true
    for right in [false, true] {
      let item = button(right ? L("Clique direito") : L("Clique esquerdo")) { [weak self] in
        guard let self, self.control.enabled, self.trackpad, !self.drag.active else { return }
        self.send(self.control.pointer(right ? .secondary : .click, at: self.cursor.point))
      }
      deskButtons.addArrangedSubview(item)
    }
    view.addSubview(deskPad)
    view.addSubview(deskButtons)
  }

  private func layoutDesk() {
    var fold: CGRect?
    #if compiler(>=6.4)
    if #available(iOS 27.1, macCatalyst 27.1, *) {
      fold = view.reservedRegions(kind: .division).first(where: { $0.isActive })?.frame
    }
    #endif
    let safe = view.safeAreaLayoutGuide.layoutFrame
    let bottom = fullScreen ? safe.maxY : toolbar.frame.minY
    let desk = PanelLayout.desk(in: safe, division: fold, bottom: max(safe.minY + 1, bottom))
    let changed = onDesk != (desk != nil)
    let hidden = deskPad.isHidden
    if changed {
      finishDrag()
      onDesk = desk != nil
      if onDesk { previousMouse = trackpad }
      trackpad = control.enabled && (onDesk || previousMouse)
      if trackpad { centerCursor() }
      if !onDesk { deskBottom.isActive = false }
      normalBottom.isActive = !onDesk && !fullScreen
      expandedBottom.isActive = !onDesk && fullScreen
    }
    if let desk {
      let edge = desk.first.maxY - view.bounds.minY
      if deskBottom.constant != edge { deskBottom.constant = edge }
      if !deskBottom.isActive { deskBottom.isActive = true }
    }
    if let base = desk?.second, base.height >= 84 {
      let rect = base.insetBy(dx: 12, dy: 6)
      let buttons = base.height >= 140
      deskButtons.isHidden = !buttons
      deskButtons.frame = CGRect(x: rect.minX, y: rect.maxY - 44, width: rect.width, height: 44)
      deskPad.frame = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - (buttons ? 52 : 0))
      deskHint.frame = deskPad.bounds.insetBy(dx: 14, dy: 4)
      deskPad.isHidden = false
    } else {
      deskPad.isHidden = true
      deskButtons.isHidden = true
    }
    if changed || hidden != deskPad.isHidden {
      finishDrag()
      updateTools()
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    layoutDesk()
    if previousSize != viewport.bounds.size {
      previousSize = viewport.bounds.size
      fit()
    }
  }

  private func receive(_ event: DesktopEvent) {
    guard !stopped else { return }
    switch event {
    case let .progress(phase): waitFor(phase)
    case let .failed(reason): end(reason)
    case .certificate: end(L("Verifique o certificado antes de conectar."))
    case let .frame(frame):
      let image = UIImage(cgImage: frame)
      beginDisplay()
      canvas.image = image
      resizeDisplay(image.size)
    case let .patches(size, tiles, cost):
      beginDisplay()
      let now = ProcessInfo.processInfo.systemUptime
      frames.removeAll { now - $0.time > 5 }
      frames.append((now, cost))
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      if size != control.size { clearTiles() }
      for tile in tiles {
        if tile.rect.size == size {
          clearTiles()
          canvas.image = UIImage(cgImage: tile.image)
          continue
        }
        let layer: CALayer
        if let old = layersByTile[tile.id] { layer = old }
        else {
          layer = CALayer()
          layer.isOpaque = true
          layer.allowsEdgeAntialiasing = false
          layer.frame = tile.rect
          canvas.layer.addSublayer(layer)
          layersByTile[tile.id] = layer
        }
        layer.contents = tile.image
      }
      CATransaction.commit()
      resizeDisplay(size)
    }
  }

  private func beginDisplay() {
    guard !hasImage else { return }
    deadline?.cancel()
    try? Vault.write(JSONEncoder().encode(target), to: machine.desktopAccount)
    spinner.stopAnimating()
    state.isHidden = true
  }

  private func resizeDisplay(_ size: CGSize) {
    guard size != control.size else { return }
    finishDrag()
    control.received(size)
    updateTools()
    fit()
  }

  private func clearTiles() {
    layersByTile.values.forEach { $0.removeFromSuperlayer() }
    layersByTile.removeAll()
  }

  private var performanceNote: String {
    guard !frames.isEmpty else { return "" }
    let now = ProcessInfo.processInfo.systemUptime
    let recent = frames.filter { now - $0.time < 5 }
    let ms = recent.reduce(0.0) { $0 + $1.cost } * 1000 / Double(max(1, recent.count))
    return L("\n\n%@ × %@ · %@ atualizações nos últimos 5 s · %@ ms de preparo por imagem. Uma tela parada recebe menos atualizações.", Int(control.size.width), Int(control.size.height), recent.count, number(ms))
  }

  @objc private func fit() {
    let image = control.size, area = viewport.bounds.size
    guard image.width > 0, image.height > 0, area.width > 0, area.height > 0 else { return }
    let zoom = min(area.width / image.width, area.height / image.height)
    viewport.minimumZoomScale = min(zoom, 1)
    viewport.maximumZoomScale = max(zoom * 5, 2)
    viewport.zoomScale = 1
    canvas.frame = CGRect(origin: .zero, size: image)
    viewport.contentSize = image
    viewport.minimumZoomScale = zoom
    viewport.zoomScale = zoom
    centerImage()
    viewport.contentOffset = CGPoint(x: -viewport.contentInset.left, y: -viewport.contentInset.top)
    positionCursor()
  }

  private func centerImage() {
    let dx = max(0, (viewport.bounds.width - canvas.frame.width) / 2)
    let dy = max(0, (viewport.bounds.height - canvas.frame.height) / 2)
    viewport.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }
  func scrollViewDidZoom(_ scrollView: UIScrollView) { centerImage(); positionCursor() }
  func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
    if trackpad && !viewport.bounds.contains(canvas.convert(cursor.point, to: viewport)) { centerCursor() }
  }

  private func updateTools() {
    let live = !stopped && hasImage
    mode.isEnabled = live
    expand.isEnabled = live
    mouse.isEnabled = live
    let enabled = live && control.enabled
    keys.isEnabled = enabled
    typing.isEnabled = enabled
    mode.configuration?.title = enabled ? L("Controlando") : L("Só visualizar")
    mode.configuration?.baseForegroundColor = enabled ? .systemOrange : Palette.mint
    mode.configuration?.image = UIImage(systemName: enabled ? "hand.tap.fill" : "eye")
    mode.accessibilityHint = enabled ? L("Parar de controlar") : L("Ativar controle")
    if !enabled {
      keyboard.resignFirstResponder()
      trackpad = false
      if fullScreen { toggleFullScreen() }
    }
    mouse.title = trackpad ? "Mouse ✓" : "Mouse"
    mouse.accessibilityLabel = trackpad ? L("Desativar mouse virtual") : L("Ativar mouse virtual")
    arrow.isHidden = !trackpad
    if !trackpad { finishDrag() }
    dragGesture.isEnabled = trackpad
    doubleTap.isEnabled = trackpad
    motion.isEnabled = trackpad
    viewport.panGestureRecognizer.isEnabled = !trackpad
    let usePad = onDesk && trackpad && enabled && !deskPad.isHidden
    let target: UIView = usePad ? deskPad : viewport
    for gesture in deskGestures where gesture.view !== target { target.addGestureRecognizer(gesture) }
    deskButtons.isUserInteractionEnabled = usePad
    deskButtons.alpha = usePad ? 1 : 0.4
    deskHint.text = usePad ? L("Mova com um dedo   ·   Role com dois   ·   Toque e segure no segundo toque para arrastar")
      : live ? L("Toque para ativar o mouse virtual") : L("Aguardando a tela remota")
    deskPad.gestureRecognizers?.first(where: { $0.name == "activatePad" })?.isEnabled = live && !usePad
  }

  @objc private func toggleFullScreen() {
    guard fullScreen || (!stopped && hasImage) else { return }
    keyboard.resignFirstResponder()
    finishDrag()
    fullScreen.toggle()
    toolbar.isHidden = fullScreen
    shrink.isHidden = !fullScreen
    (fullScreen ? normalBottom : expandedBottom)?.isActive = false
    (fullScreen ? expandedBottom : normalBottom)?.isActive = !onDesk
    navigationController?.setNavigationBarHidden(fullScreen, animated: false)
    setNeedsStatusBarAppearanceUpdate()
    setNeedsUpdateOfHomeIndicatorAutoHidden()
    view.setNeedsLayout()
  }

  @objc private func toggleMouse() {
    guard control.enabled else { requestControl(mouseMode: true); return }
    trackpad.toggle()
    if trackpad { centerCursor() }
    updateTools()
  }

  private func centerCursor() {
    let center = CGPoint(x: viewport.bounds.midX, y: viewport.bounds.midY)
    cursor.place(canvas.convert(center, from: viewport), in: control.size)
    positionCursor()
  }

  private func positionCursor() {
    guard trackpad else { return }
    let tip = canvas.convert(cursor.point, to: viewport)
    arrow.frame.origin = CGPoint(x: tip.x - 2, y: tip.y - 2)
  }

  @objc private func moveCursor(_ gesture: UIPanGestureRecognizer) {
    guard trackpad, control.enabled, !viewport.isZooming,
      gesture.state == .began || gesture.state == .changed else { return }
    let delta = gesture.translation(in: view)
    gesture.setTranslation(.zero, in: view)
    advanceCursor(delta)
  }

  private func advanceCursor(_ delta: CGPoint) {
    cursor.move(delta, zoom: viewport.zoomScale, in: control.size)
    positionCursor()
    viewport.scrollRectToVisible(arrow.frame.insetBy(dx: -12, dy: -12), animated: false)
    if drag.active { send(drag.move(control, to: cursor.point)) }
    else { send(control.pointer(.move, at: cursor.point)) }
  }

  @objc private func doubleClick() {
    guard trackpad, !drag.active else { return }
    for _ in 0..<2 { send(control.pointer(.click, at: cursor.point)) }
  }

  @objc private func dragCursor(_ gesture: UILongPressGestureRecognizer) {
    switch gesture.state {
    case .began:
      guard trackpad, control.enabled, !stopped, UIApplication.shared.applicationState == .active else { return }
      dragOrigin = gesture.location(in: view)
      send(drag.begin(control, at: cursor.point))
      arrow.backgroundColor = Palette.mint.withAlphaComponent(0.6)
      arrow.layer.cornerRadius = 10
    case .changed:
      guard drag.active else { return }
      let next = gesture.location(in: view)
      advanceCursor(CGPoint(x: next.x - dragOrigin.x, y: next.y - dragOrigin.y))
      dragOrigin = next
    case .ended, .failed, .cancelled: finishDrag()
    default: break
    }
  }

  private func finishDrag() {
    // Only a matching button-up may pass after the app loses focus.
    if let release = drag.finish() { session?.send(release) }
    arrow.backgroundColor = .clear
  }

  private func targetPoint(_ gesture: UIGestureRecognizer) -> CGPoint {
    trackpad ? cursor.point : gesture.location(in: canvas)
  }

  @objc private func toggleControl() {
    if control.enabled { control.suspend(); updateTools(); return }
    requestControl(mouseMode: onDesk)
  }

  private func requestControl(mouseMode: Bool) {
    let dialog = UIAlertController(title: L("Controlar %@?", machine.title),
      message: L("Toques e teclas serão enviados ao computador. Para parar, toque em Controlando."), preferredStyle: .alert)
    dialog.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel))
    dialog.addAction(UIAlertAction(title: L("Ativar controle"), style: .default) { [weak self] _ in
      guard let self, !self.stopped, UIApplication.shared.applicationState == .active else { return }
      self.control.enable()
      self.trackpad = mouseMode && self.control.enabled
      if self.trackpad { self.centerCursor() }
      self.updateTools()
    })
    present(dialog, animated: true)
  }

  @objc private func help() {
    let dialog = UIAlertController(title: L("Gestos da tela remota"),
      message: L("Mouse ativa o ponteiro. Deslize um dedo para mover, toque para clicar e segure para o botão direito. Para arrastar, toque duas vezes e segure no segundo toque até a seta ficar destacada. Deslize e solte. Dois dedos rolam.\n\nUse a pinça para ampliar e a seta circular para reajustar. As setas diagonais alternam a tela cheia. O X desconecta.") + performanceNote, preferredStyle: .alert)
    dialog.addAction(UIAlertAction(title: L("Entendi"), style: .default))
    present(dialog, animated: true)
  }

  @objc private func toggleKeyboard() {
    guard control.enabled else { return }
    if keyboard.isFirstResponder { keyboard.resignFirstResponder() }
    else { keyboard.becomeFirstResponder() }
  }

  private func send(_ input: DesktopInput?) {
    guard let input, !stopped, control.enabled, UIApplication.shared.applicationState == .active else { return }
    session?.send(input)
  }

  @objc private func click(_ gesture: UITapGestureRecognizer) {
    send(control.pointer(.click, at: targetPoint(gesture)))
  }
  @objc private func secondary(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began { send(control.pointer(.secondary, at: targetPoint(gesture))) }
  }
  @objc private func wheel(_ gesture: UIPanGestureRecognizer) {
    let y = gesture.translation(in: viewport).y
    if gesture.state == .began { wheelOrigin = y; return }
    guard gesture.state == .changed, abs(y - wheelOrigin) >= 22 else { return }
    send(control.pointer(y > wheelOrigin ? .wheelUp : .wheelDown, at: targetPoint(gesture)))
    wheelOrigin = y
  }

  @objc private func obscure() {
    finishDrag()
    canvas.isHidden = true
    control.suspend()
    updateTools()
  }
  @objc private func reveal() { canvas.isHidden = stopped }

  private func end(_ reason: String) {
    guard !stopped else { return }
    stopped = true
    deadline?.cancel()
    password = nil
    finishDrag()
    session?.stop()
    session = nil
    control.suspend()
    clearTiles()
    canvas.image = nil
    spinner.stopAnimating()
    state.text = reason
    state.isHidden = false
    updateTools()
  }
  @objc private func close() {
    end(L("Desconectado"))
    navigationController?.dismiss(animated: UIApplication.shared.applicationState == .active)
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if isMovingFromParent || navigationController?.isBeingDismissed == true { end(L("Desconectado")) }
  }
}

extension DesktopScreen: UIGestureRecognizerDelegate {
  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
    let speed = pan.velocity(in: viewport)
    return control.enabled && abs(speed.y) > abs(speed.x)
  }
}
