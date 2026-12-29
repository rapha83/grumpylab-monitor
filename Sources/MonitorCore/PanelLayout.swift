import CoreGraphics
import Foundation

/// Geometry is expressed in the root view, after safe area insets.
struct PanelLayout: Equatable {
  enum Kind { case tablet, compact, book, tabletop }
  let kind: Kind
  let first: CGRect
  var second: CGRect?

  static func arrange(area: CGRect, phone: Bool, division: CGRect? = nil, overview: Bool = false)
    -> PanelLayout
  {
    if let division, division.intersects(area) {
      let band = area.intersection(division)
      let vertical = band.height > band.width
      var first = area
      var second = area
      if vertical {
        first.size.width = band.minX - area.minX
        second.origin.x = band.maxX
        second.size.width = area.maxX - band.maxX
      } else {
        first.size.height = band.minY - area.minY
        second.origin.y = band.maxY
        second.size.height = area.maxY - band.maxY
      }
      if min(first.width, second.width) < 300 || min(first.height, second.height) < 160 {
        let larger = first.width * first.height >= second.width * second.height ? first : second
        return PanelLayout(kind: .compact, first: larger)
      }
      return PanelLayout(kind: vertical ? .book : .tabletop, first: first, second: second)
    }
    if phone, overview, area.width >= 740, area.width > area.height, area.height >= 440 {
      return PanelLayout(kind: .tablet, first: area)
    }
    if phone, area.width >= 620, area.height >= 490 {
      let width = max(305, floor(area.width * 0.44))
      let left = CGRect(x: area.minX, y: area.minY, width: width, height: area.height)
      let right = CGRect(x: left.maxX, y: area.minY, width: area.width - width, height: area.height)
      return PanelLayout(kind: .book, first: left, second: right)
    }
    return PanelLayout(kind: !phone && area.width >= 740 ? .tablet : .compact, first: area)
  }
}

extension PanelLayout {
  /// Resolve posture before clipping for a keyboard or a toolbar.
  static func desk(in area: CGRect, division: CGRect?, bottom: CGFloat) -> PanelLayout? {
    let split = arrange(area: area, phone: true, division: division)
    guard split.kind == .tabletop, let base = split.second else { return nil }
    let visible = CGRect(x: area.minX, y: area.minY, width: area.width,
                         height: max(0, bottom - area.minY))
    let pad = base.intersection(visible)
    return PanelLayout(kind: .tabletop, first: split.first.intersection(visible),
                       second: pad.isEmpty ? nil : pad)
  }
}
