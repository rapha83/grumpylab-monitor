import AVFoundation
import UIKit

final class PairingController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
  private let camera = AVCaptureSession()
  private let queue = DispatchQueue(label: "app.grumpylab.qr")
  private lazy var video = AVCaptureVideoPreviewLayer(session: camera)
  private let preview = UIView()
  private let content = column([], gap: 16)
  private let message = label("", 15, Palette.muted)
  private let catalog: MachineCatalog
  private let paired: (MachineCatalog, String) -> Void
  private var session: PairingSession?
  private var work: Task<Void, Never>?
  private var scanning = false

  init(catalog: MachineCatalog, paired: @escaping (MachineCatalog, String) -> Void) {
    self.catalog = catalog
    self.paired = paired
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = L("Parear máquina")
    view.backgroundColor = Palette.bg
    let scroll = UIScrollView()
    scroll.translatesAutoresizingMaskIntoConstraints = false
    content.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    scroll.addSubview(content)
    let guide = view.safeAreaLayoutGuide
    let area = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: guide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
      scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      content.topAnchor.constraint(equalTo: area.topAnchor, constant: 18),
      content.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -18),
      content.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 18),
      content.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -18),
      content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36)
    ])
    preview.backgroundColor = Palette.card
    preview.layer.cornerRadius = 14
    preview.clipsToBounds = true
    preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: 0.84).isActive = true
    video.videoGravity = .resizeAspectFill
    preview.layer.addSublayer(video)
    content.addArrangedSubview(preview)
    content.addArrangedSubview(message)
    message.text = L("Aponte a câmera para o QR Code do assistente GrumpyLab no computador.")
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    video.frame = preview.bounds
    if let orientation = view.window?.windowScene?.interfaceOrientation,
       let connection = video.connection, connection.isVideoOrientationSupported {
      switch orientation {
      case .landscapeLeft: connection.videoOrientation = .landscapeLeft
      case .landscapeRight: connection.videoOrientation = .landscapeRight
      case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
      default: connection.videoOrientation = .portrait
      }
    }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard session == nil, !scanning, preview.superview != nil else { return }
    AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
      DispatchQueue.main.async {
        guard let self, self.viewIfLoaded?.window != nil else { return }
        guard granted else { self.cameraError(); return }
        self.start()
      }
    }
  }

  private func cameraError() {
    preview.removeFromSuperview()
    message.text = L("Câmera indisponível. Confira a permissão em Ajustes ou volte e escolha o cadastro manual.")
  }

  private func start() {
    if camera.inputs.isEmpty {
      let output = AVCaptureMetadataOutput()
      guard let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device), camera.canAddInput(input)
      else { cameraError(); return }
      camera.addInput(input)
      guard camera.canAddOutput(output) else { cameraError(); return }
      camera.addOutput(output)
      guard output.availableMetadataObjectTypes.contains(.qr) else { cameraError(); return }
      output.setMetadataObjectsDelegate(self, queue: .main)
      output.metadataObjectTypes = [.qr]
    }
    scanning = true
    view.setNeedsLayout()
    queue.async { [camera] in camera.startRunning() }
  }

  private func stop() {
    scanning = false
    queue.async { [camera] in if camera.isRunning { camera.stopRunning() } }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    stop()
    work?.cancel()
    session?.close()
  }

  func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                      from connection: AVCaptureConnection) {
    guard scanning, let object = objects.first as? AVMetadataMachineReadableCodeObject,
          let text = object.stringValue else { return }
    review(text)
  }

  private func review(_ text: String) {
    do {
      let offer = try PairOffer.parse(text)
      let request = try PairingSession(offer, catalog: catalog)
      let code = try request.code()
      stop()
      session = request
      preview.removeFromSuperview()
      message.removeFromSuperview()
      let system = request.machine.isLinux ? "Linux" : request.machine.isWindows ? "Windows" : "macOS"
      content.addArrangedSubview(surfacePanel([
        line([label(offer.name, 18, .white, .semibold), UIView(), single(system, 15, Palette.mint)]),
        label(offer.address + " · TCP " + String(offer.port), 15, Palette.muted),
        rule(),
        line([label(L("Monitoramento"), 15), UIView(), label(L("Somente leitura"), 15, Palette.mint)]),
        label(offer.extras ? L("Hardware, modelos, processos e contêineres") : L("Hardware"), 14, Palette.muted),
        label(L("Sem terminal ou tela remota."), 14, Palette.muted)
      ], gap: 12))
      content.addArrangedSubview(surfacePanel([
        label(L("Código do aparelho"), 16, .white, .semibold),
        single(code, 26, Palette.mint, .semibold),
        label(L("Após solicitar, confira se o mesmo código aparece no computador. Autorize só se os dois coincidirem."), 14, Palette.muted)
      ]))
      var style = UIButton.Configuration.tinted()
      style.baseForegroundColor = Palette.mint
      style.title = L("Solicitar pareamento")
      let send = UIButton(configuration: style)
      send.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
      send.addAction(UIAction { [weak self, weak send] _ in
        send?.isEnabled = false
        self?.begin(request)
      }, for: .touchUpInside)
      content.addArrangedSubview(send)
      message.text = ""
      content.addArrangedSubview(message)
    } catch PairOffer.Issue.expired {
      message.text = L("QR vencido. Gere outro no computador e confira o relógio dos dois aparelhos.")
    } catch PairOffer.Issue.duplicate, MachineCatalog.Issue.duplicateName {
      message.text = L("Máquina ou nome já cadastrado. Confira também as máquinas removidas.")
    } catch AccessIssue.keychain {
      message.text = L("Keychain indisponível")
    } catch {
      message.text = L("QR inválido. Use o código exibido pelo assistente GrumpyLab.")
    }
  }

  private func begin(_ request: PairingSession) {
    message.text = L("Aguardando autorização no computador e verificando a primeira leitura…")
    work = Task { [weak self] in
      do {
        try await request.connect()
        try Task.checkCancellation()
        guard let self, self.viewIfLoaded?.window != nil else { return }
        let next = try request.commit()
        self.paired(next, request.machine.id)
        self.navigationController?.popViewController(animated: true)
      } catch {
        guard !Task.isCancelled else { return }
        let detail: String
        if let issue = error as? AccessIssue { detail = issue.title }
        else if case PairOffer.Issue.expired = error { detail = L("QR vencido. Gere outro no computador e confira o relógio dos dois aparelhos.") }
        else { detail = L("Pareamento não concluído.") }
        self?.message.text = detail + " " + L("Nenhuma máquina salva. Confira a rede e a autorização no computador antes de gerar outro QR.")
      }
    }
  }
}
