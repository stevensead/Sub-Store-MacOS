import CoreGraphics
import Testing

@testable import SubStoreMac

struct FloatingMenuLayoutTests {
  @Test
  func 向上弹出菜单正确避让顶部安全区并遵守上限() {
    let height = FloatingMenuLayout.maxHeightAbove(
      anchorY: 500,
      containerTop: 100,
      topMargin: 8
    )
    #expect(height == 392)

    let capped = FloatingMenuLayout.maxHeightAbove(
      anchorY: 500,
      containerTop: 100,
      topMargin: 8,
      maxCap: 280
    )
    #expect(capped == 280)

    let fallback = FloatingMenuLayout.maxHeightAbove(
      anchorY: 400,
      containerTop: nil,
      topMargin: 8,
      fallbackTopInset: 116
    )
    #expect(fallback == 276)
  }

  @Test
  func 向下弹出菜单正确避让底部安全区并防御未测量状态() {
    let room = FloatingMenuLayout.maxHeightBelow(
      containerHeight: 844,
      topOffset: 120,
      bottomInset: 34,
      bottomMargin: 16
    )
    #expect(room == 674)

    let unmeasured = FloatingMenuLayout.maxHeightBelow(
      containerHeight: 0,
      topOffset: 120,
      unmeasuredFallback: 300,
      maxCap: 260
    )
    #expect(unmeasured == 260)

    let clampedZero = FloatingMenuLayout.maxHeightBelow(
      containerHeight: 100,
      topOffset: 120,
      bottomInset: 20,
      bottomMargin: 16
    )
    #expect(clampedZero == 0)
  }

  @Test
  func 短内容紧贴自然高度超出上限切换滚动() {
    let shortFit = FloatingMenuLayout.fit(contentHeight: 160, maxHeight: 300)
    #expect(shortFit == FloatingMenuFit(height: 160, scrolls: false))

    let exactFit = FloatingMenuLayout.fit(contentHeight: 300, maxHeight: 300)
    #expect(exactFit == FloatingMenuFit(height: 300, scrolls: false))

    let overflowFit = FloatingMenuLayout.fit(contentHeight: 480, maxHeight: 300)
    #expect(overflowFit == FloatingMenuFit(height: 300, scrolls: true))

    let nanFit = FloatingMenuLayout.fit(contentHeight: .nan, maxHeight: 200)
    #expect(nanFit == FloatingMenuFit(height: 0, scrolls: false))
  }

  @Test
  func 空间极端压缩时不再固定头部与底部栏() {
    #expect(
      FloatingMenuLayout.keepsPinnedChrome(
        cardMaxHeight: 260,
        fixedChromeHeight: 100
      )
    )
    #expect(
      !FloatingMenuLayout.keepsPinnedChrome(
        cardMaxHeight: 160,
        fixedChromeHeight: 100
      )
    )
  }

  @Test
  func 水平宽度与左侧偏移不会溢出屏幕边界() {
    let width = FloatingMenuLayout.clampedWidth(
      naturalWidth: 340,
      minWidth: 220,
      maxWidth: 300,
      containerWidth: 320,
      horizontalMargin: 16
    )
    #expect(width == 288)

    let leftClamped = FloatingMenuLayout.leadingOffset(
      anchorMinX: 4,
      anchorLeadInset: 10,
      menuWidth: 240,
      containerWidth: 390,
      horizontalMargin: 12
    )
    #expect(leftClamped == 12)

    let rightClamped = FloatingMenuLayout.leadingOffset(
      anchorMinX: 300,
      anchorLeadInset: 0,
      menuWidth: 240,
      containerWidth: 390,
      horizontalMargin: 12
    )
    #expect(rightClamped == 138)
  }
}
