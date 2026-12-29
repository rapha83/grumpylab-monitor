import CoreGraphics

/// All rectangles are in the terminal controller's coordinate space.
struct TerminalLayout {
  let banner: CGRect
  let text: CGRect
  let keys: CGRect?

  /// Use the largest full-width strip around a floating keyboard whenever possible.
  /// Never subtract its height from an area already reduced by the safe insets.
  static func available(in safe: CGRect, avoiding keyboard: CGRect) -> CGRect {
    let overlap = safe.intersection(keyboard)
    guard !overlap.isNull, overlap.height > 1, overlap.width > 1 else { return safe }
    let above = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: overlap.minY - safe.minY)
    let below = CGRect(x: safe.minX, y: overlap.maxY, width: safe.width, height: safe.maxY - overlap.maxY)
    let strip = above.height >= below.height ? above : below
    if strip.height >= 140 { return strip }
    let left = CGRect(x: safe.minX, y: safe.minY, width: overlap.minX - safe.minX, height: safe.height)
    let right = CGRect(x: overlap.maxX, y: safe.minY, width: safe.maxX - overlap.maxX, height: safe.height)
    let side = left.width > right.width ? left : right
    return side.width >= 300 ? side : strip
  }

  init(region: CGRect, keyboardVisible: Bool) {
    let header: CGFloat = region.height >= 165 ? 44 : 0
    let row: CGFloat = keyboardVisible && region.height - header >= 100 ? 48 : 0
    banner = CGRect(x: region.minX, y: region.minY, width: region.width, height: header)
    keys = row == 0 ? nil : CGRect(x: region.minX, y: region.maxY - row, width: region.width, height: row)
    text = CGRect(x: region.minX + 5, y: region.minY + header + 3,
                  width: max(0, region.width - 10), height: max(0, region.height - header - row - 9))
  }
}
