import CoreGraphics
import XCTest

@testable import MonitorCore

final class LayoutTests: XCTestCase {
  func testTabletAndOuterPhone() {
    XCTAssertEqual(
      PanelLayout.arrange(area: CGRect(x: 0, y: 0, width: 1024, height: 768), phone: false).kind,
      .tablet)
    XCTAssertEqual(
      PanelLayout.arrange(area: CGRect(x: 0, y: 0, width: 390, height: 802), phone: true).kind,
      .compact)
    XCTAssertEqual(
      PanelLayout.arrange(area: CGRect(x: 0, y: 0, width: 820, height: 340), phone: true).kind,
      .compact)
  }
  func testDuoKeepsContentInsideTheSpaceAssignedByTheSystemBars() {
    // Include space already reserved by UIKit for system controls.
    let outside = CGRect(x: 0, y: 0, width: 466, height: 678)
    let inside = CGRect(x: 0, y: 0, width: 951, height: 669)
    for side in [0, 68, 96, 138] {
      var cover = outside
      cover.size.width -= CGFloat(side)
      var open = inside
      open.origin.x += CGFloat(side)
      open.size.width -= CGFloat(side)
      let compact = PanelLayout.arrange(area: cover, phone: true, overview: true)
      XCTAssertEqual(compact.kind, .compact)
      XCTAssertEqual(compact.first, cover)
      let overview = PanelLayout.arrange(area: open, phone: true, overview: true)
      XCTAssertEqual(overview.kind, .tablet)
      XCTAssertEqual(overview.first, open)
    }
    let tall = CGRect(x: 0, y: 60, width: 669, height: 810)
    XCTAssertEqual(PanelLayout.arrange(area: tall, phone: true, overview: true).kind, .book)
  }

  func testInnerDisplayBothOrientations() {
    for size in [CGSize(width: 890, height: 626), CGSize(width: 626, height: 890)] {
      let p = PanelLayout.arrange(area: CGRect(origin: .zero, size: size), phone: true)
      XCTAssertEqual(p.kind, .book)
      XCTAssertGreaterThanOrEqual(p.first.width, 300)
      XCTAssertGreaterThanOrEqual(p.second?.width ?? 0, 300)
    }
  }
  func testOpenOverviewUsesWidthOnlyOutsideAnActiveFold() {
    let area = CGRect(x: 0, y: 0, width: 890, height: 626)
    XCTAssertEqual(PanelLayout.arrange(area: area, phone: true, overview: true).kind, .tablet)
    let gap = CGRect(x: 425, y: 0, width: 40, height: 626)
    XCTAssertEqual(
      PanelLayout.arrange(area: area, phone: true, division: gap, overview: true).kind, .book)
  }
  func testVerticalAndHorizontalFoldWithSafeArea() throws {
    let area = CGRect(x: 15, y: 28, width: 846, height: 585)
    let vertical = CGRect(x: 423, y: 0, width: 27, height: 626)
    let horizontal = CGRect(x: 0, y: 292, width: 890, height: 35)
    for fold in [vertical, horizontal] {
      let p = PanelLayout.arrange(area: area, phone: true, division: fold)
      let other = try XCTUnwrap(p.second)
      XCTAssertEqual(p.kind, fold == vertical ? .book : .tabletop)
      XCTAssertLessThanOrEqual(
        p.first.intersection(fold).width * p.first.intersection(fold).height, 0)
      XCTAssertLessThanOrEqual(other.intersection(fold).width * other.intersection(fold).height, 0)
      XCTAssertTrue(area.contains(other))
      XCTAssertTrue(area.contains(p.first))
    }
  }
  func testNarrowWindowAvoidsPartialFold() {
    let p = PanelLayout.arrange(
      area: CGRect(x: 0, y: 0, width: 580, height: 600), phone: true,
      division: CGRect(x: 80, y: 0, width: 20, height: 600))
    XCTAssertNil(p.second)
    XCTAssertEqual(p.first.minX, 100)
  }
}

extension LayoutTests {
  func testTerminalReservesTheShortcutBarAboveDockedKeyboard() throws {
    for (width, height, keyboardHeight) in [(1024, 768, 352), (768, 1024, 324), (390, 844, 336)] {
      let area = CGRect(x: 0, y: 64, width: width, height: height - 64)
      let keyboard = CGRect(x: 0, y: height - keyboardHeight, width: width, height: keyboardHeight)
      let region = TerminalLayout.available(in: area, avoiding: keyboard)
      let layout = TerminalLayout(region: region, keyboardVisible: true)
      let keys = try XCTUnwrap(layout.keys)
      XCTAssertEqual(keys.maxY, keyboard.minY)
      XCTAssertLessThan(layout.text.maxY, keys.minY)
      XCTAssertTrue(area.contains(layout.text))
      XCTAssertFalse(layout.text.intersects(keyboard))
    }
  }

  func testClosingKeyboardRestoresAllRowsWithoutAccessory() {
    let area = CGRect(x: 10, y: 64, width: 1004, height: 684)
    for keyboard in [CGRect.null, .zero, CGRect(x: 0, y: 748, width: 1024, height: 300)] {
      let region = TerminalLayout.available(in: area, avoiding: keyboard)
      let layout = TerminalLayout(region: region, keyboardVisible: false)
      XCTAssertEqual(region, area)
      XCTAssertNil(layout.keys)
      XCTAssertEqual(layout.text.maxY, area.maxY - 6)
    }
  }

  func testFloatingKeyboardLeavesAReadableRegion() {
    let area = CGRect(x: 0, y: 64, width: 1024, height: 704)
    for frame in [CGRect(x: 570, y: 400, width: 345, height: 270),
                  CGRect(x: 20, y: 60, width: 340, height: 300),
                  CGRect(x: 20, y: 100, width: 340, height: 630)] {
      let region = TerminalLayout.available(in: area, avoiding: frame)
      let layout = TerminalLayout(region: region, keyboardVisible: true)
      XCTAssertFalse(region.intersects(frame))
      XCTAssertGreaterThan(layout.text.height, 120)
      XCTAssertTrue(area.contains(layout.text))
    }
  }

  func testShortLandscapeWindowPrioritizesTheInputLine() {
    for height in [82, 128, 160] {
      let region = CGRect(x: 56, y: 32, width: 600, height: height)
      let layout = TerminalLayout(region: region, keyboardVisible: true)
      XCTAssertTrue(layout.banner.isEmpty)
      XCTAssertGreaterThanOrEqual(layout.text.height, 68)
      XCTAssertLessThan(layout.text.maxY, layout.keys?.minY ?? region.maxY)
    }
  }
}

extension LayoutTests {
  func testDeskClipsControlsAboveToolbar() {
    let area = CGRect(x: 10, y: 50, width: 800, height: 550)
    let fold = CGRect(x: 0, y: 300, width: 820, height: 20)
    let desk = PanelLayout.desk(in: area, division: fold, bottom: 555)
    XCTAssertEqual(desk?.first, CGRect(x: 10, y: 50, width: 800, height: 250))
    XCTAssertEqual(desk?.second, CGRect(x: 10, y: 320, width: 800, height: 235))
  }

  func testDeskKeyboardDoesNotSwitchPosture() {
    let area = CGRect(x: 0, y: 0, width: 800, height: 600)
    let fold = CGRect(x: 0, y: 300, width: 800, height: 15)
    let desk = PanelLayout.desk(in: area, division: fold, bottom: 270)
    XCTAssertEqual(desk?.first.maxY, 270)
    XCTAssertNil(desk?.second)
    XCTAssertEqual(PanelLayout.desk(in: area, division: fold, bottom: 375)?.second?.height, 60)
  }

  func testDeskRequiresHorizontalDivision() {
    let area = CGRect(x: 0, y: 0, width: 800, height: 600)
    XCTAssertNil(PanelLayout.desk(in: area, division: nil, bottom: 600))
    XCTAssertNil(PanelLayout.desk(in: area, division: CGRect(x: 390, y: 0, width: 20, height: 600), bottom: 600))
  }
}
