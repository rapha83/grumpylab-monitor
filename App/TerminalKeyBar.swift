import SwiftTerm
import UIKit

/// Part of the app's layout. It never becomes another system keyboard.
final class TerminalKeyBar: UIView {
  init(terminal: TerminalView, dismiss: @escaping () -> Void) {
    super.init(frame: .zero)
    backgroundColor = Palette.card
    let scroll = UIScrollView()
    scroll.showsHorizontalScrollIndicator = false
    scroll.alwaysBounceHorizontal = false
    scroll.delaysContentTouches = false
    scroll.contentInsetAdjustmentBehavior = .never
    let row = line([], gap: 4)
    let hide = UIButton(type: .system)
    hide.setImage(UIImage(systemName: "keyboard.chevron.compact.down"), for: .normal)
    hide.tintColor = Palette.mint
    hide.accessibilityLabel = L("Recolher teclado e atalhos")
    hide.addAction(UIAction { _ in dismiss() }, for: .touchUpInside)
    for child in [scroll, hide, row] { child.translatesAutoresizingMaskIntoConstraints = false }
    addSubview(scroll)
    addSubview(hide)
    scroll.addSubview(row)
    let content = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
      hide.trailingAnchor.constraint(equalTo: trailingAnchor),
      hide.widthAnchor.constraint(equalToConstant: 54),
      hide.topAnchor.constraint(equalTo: topAnchor), hide.bottomAnchor.constraint(equalTo: bottomAnchor),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
      scroll.trailingAnchor.constraint(equalTo: hide.leadingAnchor),
      row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 5),
      row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -5),
      row.topAnchor.constraint(equalTo: content.topAnchor),
      row.bottomAnchor.constraint(equalTo: content.bottomAnchor),
      row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
    ])

    @discardableResult
    func key(_ title: String, _ action: @escaping (TerminalView, UIButton) -> Void) -> UIButton {
      let key = UIButton(type: .system)
      var style = UIButton.Configuration.tinted()
      style.title = title
      style.baseForegroundColor = .white
      style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 9)
      key.configuration = style
      key.titleLabel?.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
      key.heightAnchor.constraint(equalToConstant: 42).isActive = true
      key.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
      key.addAction(UIAction { [weak terminal, weak key] _ in
        guard let terminal, let key else { return }
        action(terminal, key)
      }, for: .touchUpInside)
      row.addArrangedSubview(key)
      return key
    }
    key("Esc") { t, _ in t.send([27]) }
    controlButton = key("Ctrl") { t, b in
      t.controlModifier.toggle()
      b.isSelected = t.controlModifier
    }
    NotificationCenter.default.addObserver(self, selector: #selector(resetControl),
      name: .terminalViewControlModifierReset, object: terminal)
    key("Tab") { t, _ in t.send([9]) }
    key("←") { t, _ in t.sendKeyLeft() }
    key("↑") { t, _ in t.sendKeyUp() }
    key("↓") { t, _ in t.sendKeyDown() }
    key("→") { t, _ in t.sendKeyRight() }
    key("Ctrl+C") { t, _ in t.controlModifier = false; t.send([3]) }
    for symbol in ["~", "|", "/", "-", "\\", ":"] {
      key(symbol) { t, _ in t.insertText(symbol) }
    }
    key("Home") { t, _ in t.sendKeyHome() }
    key("End") { t, _ in t.sendKeyEnd() }
    let touch = key(L("Toque")) { t, b in
      t.allowMouseReporting.toggle()
      b.isSelected = !t.allowMouseReporting
    }
    touch.accessibilityLabel = L("Usar toque para seleção local")
    for (i, bytes) in EscapeSequences.cmdF.prefix(12).enumerated() {
      key("F\(i + 1)") { t, _ in t.send(bytes) }
    }
  }

  private weak var controlButton: UIButton?
  @objc private func resetControl() { controlButton?.isSelected = false }
  required init?(coder: NSCoder) { fatalError() }
}
