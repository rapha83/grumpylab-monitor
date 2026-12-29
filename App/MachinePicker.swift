import UIKit

/// A single picker for Settings and the dashboard. Never persist the selected index.
final class MachinePicker: UIControl {
  private let segments = UISegmentedControl(items: [])
  private let popup = MachineMenuButton(type: .system)
  var menuChanged: ((Bool) -> Void)? {
    didSet { popup.presentationChanged = menuChanged }
  }
  private var items = [Machine]()
  private(set) var selectedSegmentIndex = 0
  var currentMachine: Machine { items[selectedSegmentIndex] }

  init(dashboard: Bool) {
    super.init(frame: .zero)
    if dashboard {
      segments.selectedSegmentTintColor = UIColor(red: 0.20, green: 0.225, blue: 0.26, alpha: 1)
      segments.setTitleTextAttributes(
        [.font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: Palette.muted], for: .normal)
      segments.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
    }
    popup.configuration = .tinted()
    popup.showsMenuAsPrimaryAction = true
    popup.configuration?.baseForegroundColor = Palette.mint
    popup.configuration?.image = UIImage(systemName: "chevron.down")
    popup.configuration?.imagePlacement = .trailing
    popup.configuration?.imagePadding = 8
    popup.titleLabel?.lineBreakMode = .byTruncatingTail
    for part in [segments as UIView, popup] {
      part.translatesAutoresizingMaskIntoConstraints = false
      addSubview(part)
      NSLayoutConstraint.activate([
        part.leadingAnchor.constraint(equalTo: leadingAnchor),
        part.trailingAnchor.constraint(equalTo: trailingAnchor),
        part.topAnchor.constraint(equalTo: topAnchor),
        part.bottomAnchor.constraint(equalTo: bottomAnchor)
      ])
    }
    heightAnchor.constraint(greaterThanOrEqualToConstant: dashboard ? 34 : 32).isActive = true
    segments.addAction(UIAction { [weak self] _ in
      guard let self, self.items.indices.contains(self.segments.selectedSegmentIndex) else { return }
      self.selectedSegmentIndex = self.segments.selectedSegmentIndex
      self.sendActions(for: .valueChanged)
    }, for: .valueChanged)
    update(Machine.legacy)
  }

  required init?(coder: NSCoder) { fatalError() }

  func update(_ machines: [Machine], selecting id: String? = nil) {
    guard !machines.isEmpty else { return }
    let wanted = id ?? (items.indices.contains(selectedSegmentIndex) ? currentMachine.id : nil)
    if machines != items {
      items = machines
      segments.removeAllSegments()
      if machines.count <= 3 {
        for (i, m) in machines.enumerated() {
          segments.insertSegment(withTitle: m.title, at: i, animated: false)
        }
      }
      segments.isHidden = machines.count > 3
      popup.isHidden = !segments.isHidden
    }
    select(machines.first { $0.id == wanted } ?? machines[0])
  }

  func select(_ m: Machine) {
    guard let index = items.firstIndex(where: { $0.id == m.id }) else { return }
    selectedSegmentIndex = index
    if !segments.isHidden {
      segments.selectedSegmentIndex = index
      return
    }
    popup.configuration?.title = currentMachine.title
    popup.menu = UIMenu(children: items.map { item in
      UIAction(title: item.title, image: item.favorite ? UIImage(systemName: "star.fill") : nil,
               state: item.id == currentMachine.id ? .on : .off) { [weak self] _ in
        self?.select(item)
        self?.sendActions(for: .valueChanged)
      }
    })
  }
}

/// Let live samples accumulate while a menu owns its presenting button.
final class MachineMenuButton: UIButton {
  var presentationChanged: ((Bool) -> Void)?

  override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
    willDisplayMenuFor configuration: UIContextMenuConfiguration, animator: UIContextMenuInteractionAnimating?) {
    super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    presentationChanged?(true)
  }

  override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
    willEndFor configuration: UIContextMenuConfiguration, animator: UIContextMenuInteractionAnimating?) {
    super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    presentationChanged?(false)
  }
}
