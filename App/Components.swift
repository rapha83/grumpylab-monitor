import UIKit

enum Palette {
  static let bg = UIColor(red: 0.043, green: 0.051, blue: 0.063, alpha: 1)
  static let card = UIColor(red: 0.079, green: 0.09, blue: 0.11, alpha: 1)
  static let border = UIColor(red: 0.16, green: 0.185, blue: 0.22, alpha: 1)
  static let mint = UIColor(red: 0.41, green: 0.91, blue: 0.69, alpha: 1)
  static let blue = UIColor(red: 0.44, green: 0.71, blue: 1, alpha: 1)
  static let lilac = UIColor(red: 0.70, green: 0.60, blue: 1, alpha: 1)
  static let muted = UIColor(red: 0.68, green: 0.73, blue: 0.79, alpha: 1)
}

func number(_ x: Double?, _ suffix: String = "", digits: Int = 0) -> String {
  guard let x, x.isFinite else { return "—" }
  return String(format: "%.*f", digits, x).replacingOccurrences(of: ".", with: AppLanguage.decimalSeparator) + suffix
}

func label(
  _ text: String, _ size: CGFloat = 14, _ color: UIColor = .white,
  _ weight: UIFont.Weight = .regular
) -> UILabel {
  let v = UILabel()
  v.font = UIFontMetrics(forTextStyle: .body).scaledFont(
    for: .systemFont(ofSize: size, weight: weight))
  v.adjustsFontForContentSizeCategory = true
  v.text = text
  v.textColor = color
  v.numberOfLines = 0
  return v
}

func column(_ views: [UIView], gap: CGFloat = 8) -> UIStackView {
  let s = UIStackView(arrangedSubviews: views)
  s.axis = .vertical
  s.spacing = gap
  return s
}

func line(_ views: [UIView], even: Bool = false, gap: CGFloat = 8) -> UIStackView {
  let s = UIStackView(arrangedSubviews: views)
  s.axis = .horizontal
  s.alignment = even ? .fill : .center
  s.distribution = even ? .fillEqually : .fill
  s.spacing = gap
  return s
}

func surfacePanel(_ views: [UIView], gap: CGFloat = 9) -> UIStackView {
  let s = column(views, gap: gap)
  s.backgroundColor = Palette.card
  s.layer.borderColor = Palette.border.cgColor
  s.layer.borderWidth = 1
  s.layer.cornerRadius = 14
  s.isLayoutMarginsRelativeArrangement = true
  s.directionalLayoutMargins = .init(top: 11, leading: 14, bottom: 11, trailing: 14)
  return s
}

func button(_ name: String, symbol: String? = nil, action: @escaping () -> Void) -> UIButton {
  var options = UIButton.Configuration.plain()
  if let symbol { options.image = UIImage(systemName: symbol) } else { options.title = name }
  options.baseForegroundColor = Palette.mint
  options.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 2, bottom: 3, trailing: 2)
  let b = UIButton(configuration: options, primaryAction: UIAction { _ in action() })
  b.accessibilityLabel = name
  b.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
  b.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
  return b
}

func single(
  _ text: String, _ size: CGFloat = 13, _ color: UIColor = .white,
  _ weight: UIFont.Weight = .regular
) -> UILabel {
  let l = label(text, size, color, weight)
  l.numberOfLines = 1
  l.adjustsFontSizeToFitWidth = true
  l.minimumScaleFactor = 0.78
  return l
}

func glyph(_ symbol: String, _ color: UIColor, _ size: CGFloat = 14) -> UIImageView {
  let v = UIImageView(
    image: UIImage(
      systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size)))
  v.tintColor = color
  v.contentMode = .scaleAspectFit
  v.setContentHuggingPriority(.required, for: .horizontal)
  v.setContentCompressionResistancePriority(.required, for: .horizontal)
  return v
}

func rule(_ vertical: Bool = false, color: UIColor = Palette.border, thickness: CGFloat = 1)
  -> UIView
{
  let v = UIView()
  v.backgroundColor = color
  (vertical ? v.widthAnchor : v.heightAnchor).constraint(equalToConstant: thickness).isActive = true
  return v
}

func status(_ text: String, _ color: UIColor) -> UIStackView {
  line([glyph("circle.fill", color, 6), single(text, 12, color)], gap: 5)
}

func metric(_ name: String, _ value: String, color: UIColor = .white, size: CGFloat = 15) -> UIView
{
  column([single(name, 12, Palette.muted), single(value, size, color, .bold)], gap: 2)
}

func metrics(_ values: [UIView]) -> UIView {
  if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
    return column(values)
  }
  let stack = line([], gap: 0)
  stack.alignment = .fill
  for (i, item) in values.enumerated() {
    if i > 0 {
      let separator = rule(true)
      stack.addArrangedSubview(separator)
      stack.setCustomSpacing(8, after: separator)

    }
    stack.addArrangedSubview(item)
    if i > 0 {
      item.widthAnchor.constraint(equalTo: values[0].widthAnchor, constant: -9).isActive = true
    }
  }
  return stack
}

final class Meter: UIView {
  private let percent: Double?
  private let color: UIColor
  private let segmented: Bool
  init(_ percent: Double?, _ color: UIColor, segmented: Bool = false) {
    self.percent = percent
    self.color = color
    self.segmented = segmented
    super.init(frame: .zero)
    isOpaque = false
    contentMode = .redraw
    heightAnchor.constraint(equalToConstant: segmented ? 9 : 6).isActive = true
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard bounds.width > 1 else { return }
    let ratio = CGFloat(min(100, max(0, percent ?? 0))) / 100
    let path = UIBezierPath()
    if segmented {
      let stride = bounds.width / 40
      for i in 0..<40 {
        path.append(
          UIBezierPath(
            rect: CGRect(
              x: CGFloat(i) * stride, y: 0, width: max(0, stride - 1.5), height: bounds.height)))
      }
    } else {
      path.append(UIBezierPath(roundedRect: bounds, cornerRadius: 2))
    }
    Palette.border.setFill()
    path.fill()
    path.addClip()
    color.setFill()
    UIRectFill(CGRect(x: 0, y: 0, width: bounds.width * ratio, height: bounds.height))
  }
}

func readout(_ name: String, _ visual: UIView, _ text: String, dense: Bool) -> UIView {
  let caption = single(name, dense ? 12 : 13, Palette.muted)
  let value = single(text, dense ? 13 : 14, .white, .bold)
  value.textAlignment = .right
  if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
    return column([caption, value, visual], gap: 3)
  }
  caption.widthAnchor.constraint(equalToConstant: dense ? 48 : 56).isActive = true
  value.widthAnchor.constraint(equalToConstant: dense ? 77 : 89).isActive = true
  return line([caption, visual, value], gap: 6)
}

func stamp(_ date: Date, seconds: Bool = true) -> String {
  let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
  return String(
    format: seconds ? "%02d:%02d:%02d" : "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0,
    parts.second ?? 0)
}

final class Plot: UIView {
  // The owner supplies fresh series for a range change. Keep the gesture
  // recognizer, constraints and the surrounding view hierarchy intact.
  var changePeriod: ((DashboardController, Plot) -> Bool)?
  private var series: [(History, UIColor)]
  private var minutes: Int
  private var unit: String
  private let smallChart: Bool
  private var end: Date
  private var multiplier: Double
  private var cursor: CGFloat?
  init(
    _ traces: [(History, UIColor)], minutes: Int, unit: String, height: CGFloat = 102,
    flexible: Bool = false, smallChart: Bool = false, end: Date = Date(), multiplier: Double = 1
  ) {
    self.series = traces
    self.minutes = minutes
    self.unit = unit
    self.smallChart = smallChart
    self.end = end
    self.multiplier = multiplier
    super.init(frame: .zero)
    isOpaque = false
    contentMode = .redraw
    isAccessibilityElement = !smallChart
    accessibilityLabel = L("Histórico de %@ minutos em %@", minutes, unit)
    if !smallChart {
      let press = UILongPressGestureRecognizer(target: self, action: #selector(inspect(_:)))
      press.minimumPressDuration = 0.16
      addGestureRecognizer(press)
      accessibilityHint = L("Mantenha o dedo no gráfico para consultar uma leitura.")
    }
    let size = flexible ? heightAnchor.constraint(greaterThanOrEqualToConstant: height)
                        : heightAnchor.constraint(equalToConstant: height)
    size.isActive = true
  }
  required init?(coder: NSCoder) { fatalError() }

  func update(_ traces: [(History, UIColor)], minutes: Int, end: Date,
              unit: String? = nil, multiplier: Double = 1) {
    series = traces
    self.minutes = minutes
    self.end = end
    self.multiplier = multiplier
    if let unit { self.unit = unit }
    cursor = nil
    if !smallChart { accessibilityLabel = L("Histórico de %@ minutos em %@", minutes, self.unit) }
    setNeedsDisplay()
  }

  @objc private func inspect(_ gesture: UILongPressGestureRecognizer) {
    cursor =
      gesture.state == .began || gesture.state == .changed ? gesture.location(in: self).x : nil
    setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    guard let cg = UIGraphicsGetCurrentContext(), bounds.width > 15 else { return }
    let all = series.map { ($0.0.recent(minutes, at: end), $0.1) }
    let peak = (all.flatMap { $0.0.compactMap(\.value) }.max() ?? 0) * multiplier
    let step: Double = peak < 10 ? 4 : peak < 30 ? 10 : peak < 60 ? 20 : 25
    let percent = unit == "%" && peak > 30
    let divisions = percent ? 4 : 3
    let scale = percent ? 100 : max(3 * step, ceil(peak / (3 * step)) * 3 * step)
    let limit = smallChart ? max(20, min(100, peak * 1.3)) : scale
    let width: CGFloat = limit > 999 ? 43 : 29
    let chart =
      smallChart
      ? bounds.insetBy(dx: 1, dy: 1)
      : bounds.inset(by: UIEdgeInsets(top: 7, left: width, bottom: 22, right: 7))
    guard chart.width > 4 else { return }
    if !smallChart {
      let text: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 11), .foregroundColor: Palette.muted,
      ]
      cg.saveGState()
      for tick in 0...divisions {
        let y = chart.maxY - CGFloat(tick) * chart.height / CGFloat(divisions)
        cg.setStrokeColor(Palette.border.cgColor)
        cg.setLineDash(phase: 0, lengths: tick == 0 ? [] : [3, 4])
        cg.move(to: CGPoint(x: chart.minX, y: y))
        cg.addLine(to: CGPoint(x: chart.maxX, y: y))
        cg.strokePath()
        number(limit * Double(tick) / Double(divisions)).draw(
          at: CGPoint(x: 0, y: y - 6), withAttributes: text)
      }
      cg.restoreGState()
      let intervals = chart.width > (minutes < 3 ? 440 : 360) ? 5 : 3
      for i in 0...intervals {
        let t = Double(intervals - i) / Double(intervals)
        let date = end.addingTimeInterval(-Double(minutes * 60) * t)
        let title =
          i == intervals && abs(end.timeIntervalSinceNow) < 10
          ? L("Agora") : stamp(date, seconds: minutes < 3)
        let w = title.size(withAttributes: text).width
        let x = max(chart.minX, min(chart.maxX - w, chart.maxX - CGFloat(t) * chart.width - w / 2))
        title.draw(at: CGPoint(x: x, y: chart.maxY + 6), withAttributes: text)
      }
    }
    for (points, color) in all {
      var segment = [CGPoint]()
      func finish() {
        guard let first = segment.first, let last = segment.last else { return }
        let path = UIBezierPath()
        path.move(to: first)
        for pt in segment.dropFirst() { path.addLine(to: pt) }
        path.lineWidth = smallChart ? 1.3 : 1.65
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
        path.addLine(to: CGPoint(x: last.x, y: chart.maxY))
        path.addLine(to: CGPoint(x: first.x, y: chart.maxY))
        path.close()
        cg.saveGState()
        path.addClip()
        let colors =
          [color.withAlphaComponent(0.32).cgColor, color.withAlphaComponent(0.015).cgColor]
          as CFArray
        if let gradient = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil)
        {
          cg.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: chart.minY), end: CGPoint(x: 0, y: chart.maxY),
            options: [])
        }
        cg.restoreGState()
        color.setFill()
        let r: CGFloat = smallChart ? 1.3 : 3
        UIBezierPath(ovalIn: CGRect(x: last.x - r, y: last.y - r, width: 2 * r, height: 2 * r))
          .fill()
        segment.removeAll(keepingCapacity: true)
      }
      var previous: Date?
      for p in points {
        guard let n = p.value else {
          finish()
          previous = nil
          continue
        }
        if let previous, p.time.timeIntervalSince(previous) > (p.summary ? 300 : 18) { finish() }
        let x =
          chart.maxX - chart.width * CGFloat(end.timeIntervalSince(p.time) / Double(minutes * 60))
        segment.append(
          CGPoint(x: x, y: chart.maxY - chart.height * CGFloat(n * multiplier / limit)))
        previous = p.time
      }
      finish()
    }
    if let cursor {
      let x = min(chart.maxX, max(chart.minX, cursor))
      let t = end.addingTimeInterval(-Double((chart.maxX - x) / chart.width) * Double(minutes * 60))
      let nearby = all.map { points, color in
        (
          points.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) },
          color
        )
      }
      let nearest = nearby.compactMap { $0.0 }.min {
        abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t))
      }
      let time = nearest?.time ?? t
      let valid = abs(time.timeIntervalSince(t)) <= max(7, Double(minutes) * 0.5)
      let boxX = max(1, min(bounds.width - 118, x > bounds.midX ? x - 126 : x + 8))
      block(x, chart.minY, 1, chart.height, Palette.muted)
      block(boxX, 0, 116, CGFloat(22 + 16 * nearby.count), Palette.bg.withAlphaComponent(0.96), 6)
      let font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      stamp(valid ? time : t).draw(
        at: CGPoint(x: boxX + 8, y: 3),
        withAttributes: [.font: font, .foregroundColor: UIColor.white])
      for (i, pair) in nearby.enumerated() {
        let close = pair.0.map { abs($0.time.timeIntervalSince(time)) <= ($0.summary ? 150 : 7) } ?? false
        let value = valid && close ? pair.0?.value.map { $0 * multiplier } : nil
        number(value, " " + unit, digits: 1).draw(
          at: CGPoint(x: boxX + 8, y: CGFloat(19 + 16 * i)),
          withAttributes: [.font: font, .foregroundColor: pair.1])
      }
    }
  }
}

@MainActor
func brandMark() -> UIView {
  let renderer = UIGraphicsImageRenderer(size: CGSize(width: 31, height: 31))
  return UIImageView(
    image: renderer.image { ctx in
      let cg = ctx.cgContext
      cg.scaleBy(x: 0.77, y: 0.77)
      cg.move(to: CGPoint(x: 4, y: 5))
      cg.addQuadCurve(to: CGPoint(x: 7, y: 4), control: CGPoint(x: 4, y: 2))
      cg.addLine(to: CGPoint(x: 15, y: 9))
      cg.addQuadCurve(to: CGPoint(x: 25, y: 9), control: CGPoint(x: 20, y: 7))
      cg.addLine(to: CGPoint(x: 33, y: 4))
      cg.addQuadCurve(to: CGPoint(x: 36, y: 5), control: CGPoint(x: 36, y: 2))
      cg.addLine(to: CGPoint(x: 37, y: 20))
      cg.addQuadCurve(to: CGPoint(x: 20, y: 37), control: CGPoint(x: 37, y: 33))
      cg.addQuadCurve(to: CGPoint(x: 3, y: 20), control: CGPoint(x: 3, y: 33))
      cg.closePath()
      cg.setFillColor(Palette.mint.cgColor)
      cg.fillPath()
      cg.setFillColor(Palette.bg.cgColor)
      for sign: CGFloat in [-1, 1] {
        cg.move(to: CGPoint(x: 20 + 12 * sign, y: 16))
        cg.addLine(to: CGPoint(x: 20 + 2 * sign, y: 20))
        cg.addQuadCurve(
          to: CGPoint(x: 20 + 12 * sign, y: 16), control: CGPoint(x: 20 + 9 * sign, y: 27))
        cg.fillPath()
      }
      cg.move(to: CGPoint(x: 16, y: 29))
      cg.addQuadCurve(to: CGPoint(x: 24, y: 29), control: CGPoint(x: 20, y: 23))
      cg.addLine(to: CGPoint(x: 20, y: 28))
      cg.fillPath()
    })
}

private func metal(_ frame: CGRect, radius: CGFloat, shades: [CGFloat]) {
  guard let cg = UIGraphicsGetCurrentContext() else { return }
  cg.saveGState()
  UIBezierPath(roundedRect: frame, cornerRadius: radius).addClip()
  let colors =
    shades.map { UIColor(red: $0 * 0.95, green: $0 * 0.98, blue: $0, alpha: 1).cgColor } as CFArray
  if let grad = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil)
  {
    cg.drawLinearGradient(
      grad, start: CGPoint(x: frame.minX, y: 0), end: CGPoint(x: frame.maxX, y: 0), options: [])
  }
  cg.restoreGState()
}

private func block(
  _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor, _ radius: CGFloat = 0
) {
  color.setFill()
  UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius).fill()
}

private func wheel(
  _ cg: CGContext, at center: CGPoint, radius: CGFloat, accent: UIColor, blades: Bool = true
) {
  cg.saveGState()
  cg.translateBy(x: center.x, y: center.y)
  cg.scaleBy(x: radius / 24, y: radius / 24)
  for (r, color): (CGFloat, UIColor) in [(24, .black), (22.8, accent), (21.6, Palette.bg)] {
    cg.setFillColor(color.cgColor)
    cg.fillEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
  }
  if blades { drawBlades(cg, accent: accent) }
  cg.restoreGState()
}

private func drawBlades(_ cg: CGContext, accent: UIColor) {
  cg.saveGState()
  for _ in 0..<9 {
    cg.move(to: CGPoint(x: -1, y: -6))
    cg.addCurve(
      to: CGPoint(x: 1, y: -21), control1: CGPoint(x: -8, y: -13), control2: CGPoint(x: -5, y: -20))
    cg.addQuadCurve(to: CGPoint(x: 6, y: -19), control: CGPoint(x: 6, y: -21))
    cg.addQuadCurve(to: CGPoint(x: 2, y: -6), control: CGPoint(x: 0, y: -14))
    cg.closePath()
    cg.setFillColor(UIColor(red: 0.384, green: 0.427, blue: 0.471, alpha: 1).cgColor)
    cg.setStrokeColor(UIColor(white: 0.57, alpha: 1).cgColor)
    cg.setLineWidth(0.4)
    cg.drawPath(using: .fillStroke)
    cg.rotate(by: 2 * CGFloat.pi / 9)
  }
  cg.setFillColor(Palette.border.cgColor)
  cg.setStrokeColor(Palette.muted.cgColor)
  cg.addEllipse(in: CGRect(x: -6.4, y: -6.4, width: 12.8, height: 12.8))
  cg.drawPath(using: .fillStroke)
  cg.move(to: CGPoint(x: -3, y: 2))
  cg.addLine(to: CGPoint(x: 0, y: -3))
  cg.addLine(to: CGPoint(x: 3, y: 2))
  cg.closePath()
  cg.setFillColor(accent.cgColor)
  cg.fillPath()
  cg.restoreGState()
}

// Only finite combinations of geometry, display scale and palette are cached.
private let dashboardArtwork = NSCache<NSString, UIImage>()
private func artwork(_ key: String, _ size: CGSize, draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
  let id = "\(key)-\(size.width)-\(size.height)-\(UIScreen.main.scale)" as NSString
  if let image = dashboardArtwork.object(forKey: id) { return image }
  let image = UIGraphicsImageRenderer(size: size).image(actions: draw)
  dashboardArtwork.setObject(image, forKey: id)
  return image
}

struct FanMotion {
  var phase = 0.0
  var last = CACurrentMediaTime()
  var period: Double?
  mutating func update(_ fan: Double?, paused: Bool) {
    let now = CACurrentMediaTime()
    if let period { phase = (phase + (now - last) / period).truncatingRemainder(dividingBy: 1) }
    last = now
    if let fan, fan > 0, !paused, !UIAccessibility.isReduceMotionEnabled {
      period = min(6, 85 / fan)
    } else {
      period = nil
    }
  }
}

func graphicsCard(
  fan: Double?, temperature: Double?, paused: Bool, motion: inout FanMotion, small: Bool
) -> UIView {
  let scale: CGFloat = small ? 0.63 : 0.75
  let size = CGSize(width: 187 * scale, height: 75 * scale)
  let accent: UIColor =
    fan == nil ? Palette.muted : (temperature ?? 0) > 80 ? .systemOrange : Palette.mint
  let centers: [CGFloat] = [39, 95, 151]
  let tone = fan == nil ? "off" : (temperature ?? 0) > 80 ? "hot" : "on"
  let back = artwork("gpu-\(tone)", size) { ctx in
    let cg = ctx.cgContext
    cg.scaleBy(x: scale, y: scale)
    block(0, 2.5, 9, 3, Palette.muted)
    block(6.5, 3, 3, 68, Palette.muted)
    for i in 0..<39 {
      block(23 + CGFloat(i) * 2, 65, 1.3, 6, UIColor(red: 0.8, green: 0.67, blue: 0.44, alpha: 1))
    }
    func shape(_ points: [(Int, Int)], _ color: UIColor, edge: UIColor? = nil) {
      for (i, p) in points.enumerated() {
        let point = CGPoint(x: p.0, y: p.1)
        if i == 0 { cg.move(to: point) } else { cg.addLine(to: point) }
      }
      cg.closePath()
      cg.setFillColor(color.cgColor)
      cg.setStrokeColor((edge ?? .clear).cgColor)
      cg.setLineWidth(1.5)
      cg.drawPath(using: .fillStroke)
    }
    shape(
      [(9, 7), (172, 7), (183, 17), (183, 56), (172, 66), (9, 66)],
      UIColor(red: 0.19, green: 0.216, blue: 0.25, alpha: 1),
      edge: UIColor(red: 0.38, green: 0.42, blue: 0.45, alpha: 1))
    shape(
      [
        (15, 9), (62, 9), (74, 27), (119, 27), (131, 9), (169, 9), (180, 19), (180, 52), (168, 63),
        (130, 63), (119, 46), (74, 46), (61, 63), (14, 63),
      ], UIColor(red: 0.12, green: 0.145, blue: 0.169, alpha: 1))
    block(57, 6, 72, 2, Palette.muted)
    block(57, 64, 72, 2, Palette.muted)
    block(73, 6, 41, 2, accent)
    for x in centers {
      wheel(cg, at: CGPoint(x: x, y: 36), radius: 25, accent: accent, blades: false)
    }
  }
  let v = UIImageView(image: back)
  v.widthAnchor.constraint(equalToConstant: size.width).isActive = true
  v.heightAnchor.constraint(equalToConstant: size.height).isActive = true
  let blade = artwork("blade-\(tone)", CGSize(width: 50 * scale, height: 50 * scale)) {
    ctx in
    let cg = ctx.cgContext
    cg.translateBy(x: 25 * scale, y: 25 * scale)
    cg.scaleBy(x: scale * 25 / 24, y: scale * 25 / 24)
    drawBlades(cg, accent: accent)
  }
  motion.update(fan, paused: paused)
  for x in centers {
    let rotor = UIImageView(image: blade)
    rotor.center = CGPoint(x: x * scale, y: 36 * scale)
    v.addSubview(rotor)
    rotor.transform = CGAffineTransform(rotationAngle: CGFloat(motion.phase * 2 * .pi))
    if let period = motion.period {
      let spin = CABasicAnimation(keyPath: "transform.rotation.z")
      spin.fromValue = 0
      spin.toValue = Double.pi * 2
      spin.duration = period
      spin.repeatCount = .infinity
      spin.timingFunction = CAMediaTimingFunction(name: .linear)
      spin.beginTime = motion.last - period * motion.phase
      rotor.layer.add(spin, forKey: "fan")
    }
  }
  return v
}

func computer(_ m: Machine, online: Bool, small: Bool) -> UIView {
  let scale: CGFloat = small ? 0.82 : 1
  let size = CGSize(width: 56 * scale, height: 40 * scale)
  if m.icon == .tux {
    let tux = UIImageView(image: UIImage(named: "Tux"))
    tux.contentMode = .scaleAspectFit
    tux.widthAnchor.constraint(equalToConstant: size.width).isActive = true
    tux.heightAnchor.constraint(equalToConstant: size.height).isActive = true
    tux.accessibilityLabel = "Tux · Linux"
    return tux
  }
  let led = online ? Palette.mint : UIColor.darkGray
  let image = artwork("host-\(m.icon.rawValue)-\(online)", size) { ctx in
    let c = ctx.cgContext
    c.scaleBy(x: scale, y: scale)
    if m.icon == .tower {
      metal(CGRect(x: 7, y: 0, width: 43, height: 40), radius: 3, shades: [0.38, 0.13, 0.28])
      block(8, 1, 41, 38, Palette.card, 2)
      block(10, 3, 24, 34, .black, 1.5)
      block(11, 4, 22, 18, Palette.border, 1)
      block(12, 6, 14, 14, Palette.card, 2)
      wheel(c, at: CGPoint(x: 19, y: 13), radius: 6.2, accent: led)
      block(28, 7, 1, 12, led)
      block(30, 7, 1, 12, Palette.muted)
      block(11, 24, 21, 3, Palette.muted)
      block(12, 25, 17, 1, led)
      block(12, 30, 19, 4, Palette.border)
      block(35, 2, 1, 36, Palette.border)
      for y: CGFloat in [8, 20, 32] {
        wheel(c, at: CGPoint(x: 42.4, y: y), radius: 5.8, accent: led)
      }
    } else {
      let macA = m.icon == .compact
      let y: CGFloat = macA ? 9 : 17
      block(9, 30, 38, 4, UIColor(white: 0.27, alpha: 1), 1.4)
      metal(
        CGRect(x: macA ? 1 : 3, y: y, width: macA ? 54 : 50, height: 32 - y), radius: 4,
        shades: [0.57, 0.83, 0.93, 0.85, 0.59])
      block(6, y + 0.6, 44, 0.7, UIColor.white.withAlphaComponent(0.35))
      for x: CGFloat in [10, 17] { block(x, 25, 5, 1.6, Palette.card, 0.8) }
      if macA {
        block(32, 25, 9, 1.25, Palette.card, 0.5)
      } else {
        block(36, 24.6, 2.4, 2.4, Palette.card, 1.2)
      }
      block(44, 24.4, 2.8, 2.8, .darkGray, 1.4)
      block(44.3, 24.7, 2.2, 2.2, led, 1.1)
    }
  }
  let v = UIImageView(image: image)
  v.widthAnchor.constraint(equalToConstant: size.width).isActive = true
  v.heightAnchor.constraint(equalToConstant: size.height).isActive = true
  return v
}

/// Draw the model mark locally, including on iPadOS 15 where newer symbols are absent.
func modelMark(_ model: ModelRow, service: ModelService) -> UIImageView {
  let color = model.isQwen ? Palette.lilac : service == .omlx ? Palette.mint : Palette.blue
  let image = artwork("model-\(service.rawValue)-\(model.isQwen)", CGSize(width: 19, height: 19)) { ctx in
    let pen = ctx.cgContext
    pen.setStrokeColor(color.cgColor)
    pen.setLineCap(.round)
    pen.setLineJoin(.round)
    pen.setLineWidth(1.5)
    func path(_ points: [CGPoint]) {
      pen.addLines(between: points)
      pen.strokePath()
    }
    if model.isQwen {
      // A faceted Q with a diagonal cutout, independent of the host and service.
      pen.setLineWidth(2.4)
      path([CGPoint(x: 9, y: 1.8), CGPoint(x: 15.7, y: 5.6), CGPoint(x: 15.7, y: 10.1)])
      path([CGPoint(x: 9, y: 1.8), CGPoint(x: 2.3, y: 5.6), CGPoint(x: 2.3, y: 13.4),
            CGPoint(x: 9, y: 17.2), CGPoint(x: 12, y: 15.5)])
      path([CGPoint(x: 9.5, y: 9.5), CGPoint(x: 16.7, y: 16.6)])
    } else {
      path([CGPoint(x: 9.5, y: 1.5), CGPoint(x: 17, y: 5.6), CGPoint(x: 9.5, y: 9.7),
            CGPoint(x: 2, y: 5.6), CGPoint(x: 9.5, y: 1.5)])
      for y: CGFloat in [9.6, 13.5] {
        path([CGPoint(x: 2, y: y), CGPoint(x: 9.5, y: y + 4.1), CGPoint(x: 17, y: y)])
      }
    }
  }
  let icon = UIImageView(image: image)
  icon.isAccessibilityElement = false
  icon.setContentCompressionResistancePriority(.required, for: .horizontal)
  icon.widthAnchor.constraint(equalToConstant: 19).isActive = true
  return icon
}

/// Give scrolling forms a definite width so iPadOS 15 can calculate wrapped label heights.
func sizeAccessForm(_ form: UIStackView, in scroll: UIScrollView, maximum: CGFloat) {
  let preferred = form.widthAnchor.constraint(equalToConstant: maximum)
  preferred.priority = UILayoutPriority(999)
  NSLayoutConstraint.activate([
    form.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
    form.widthAnchor.constraint(lessThanOrEqualToConstant: maximum), preferred
  ])
  func protectText(_ view: UIView) {
    if let stack = view as? UIStackView { stack.arrangedSubviews.forEach(protectText) }
    if let label = view as? UILabel {
      label.setContentCompressionResistancePriority(UILayoutPriority(999), for: .vertical)
      label.lineBreakMode = .byWordWrapping
    }
    if let field = view as? UITextField {
      field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      field.font = UIFont.preferredFont(forTextStyle: .body)
    }
  }
  protectText(form)
}
