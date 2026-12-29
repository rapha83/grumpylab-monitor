import UIKit

/// The panes scroll independently. No control needs to span an active fold.
final class DashboardSurface: UIView {
  let primary = UIScrollView()
  let detail = UIScrollView()
  var overview = true {
    didSet { if oldValue != overview { setNeedsLayout() } }
  }
  let tabBar = UIView()
  var systemBars = false { didSet { setNeedsLayout() } }
  var changed: (() -> Void)?
  private(set) var layout: PanelLayout?

  override init(frame: CGRect) {
    super.init(frame: frame)
    for pane in [primary, detail] {
      pane.contentInsetAdjustmentBehavior = .never
      addSubview(pane)
    }
    tabBar.backgroundColor = Palette.bg
    addSubview(tabBar)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let area = bounds.inset(by: safeAreaInsets)
    guard area.width > 0, area.height > 0 else { return }
    var fold: CGRect?
    #if compiler(>=6.4)
      if #available(iOS 27.1, macCatalyst 27.1, *) {
        fold = reservedRegions(kind: .division).first { $0.isActive }?.frame
      }
    #endif
    let regular = traitCollection.horizontalSizeClass == .regular
    let next = PanelLayout.arrange(
      area: area, phone: systemBars || !regular, division: fold,
      overview: overview)
    guard next != layout else { return }
    if layout?.kind != next.kind {
      primary.contentOffset = .zero
      detail.contentOffset = .zero
    }
    layout = next
    let docked = !systemBars && next.kind == .compact && next.first.height > 450
    tabBar.isHidden = !docked
    let height: CGFloat = docked ? 59 : 0
    tabBar.frame = CGRect(
      x: next.first.minX, y: next.first.maxY - height, width: next.first.width, height: height)
    var mainFrame = next.first
    mainFrame.size.height -= height
    primary.frame = mainFrame
    detail.isHidden = next.second == nil
    if let rect = next.second { detail.frame = rect }
    changed?()
  }
}
