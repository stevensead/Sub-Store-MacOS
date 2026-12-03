import SwiftUI

/// Sub-Store 连续圆角、边距、行高与动效常量。
nonisolated enum SubStoreMetrics {
  /// 全套连续圆角（统一使用 `RoundedRectangle(cornerRadius: ..., style: .continuous)`）。
  enum Radius {
    static let tag: CGFloat = 5
    static let tinyTile: CGFloat = 6
    static let segmentedThumb: CGFloat = 6
    static let pill: CGFloat = 7
    static let switchKnob: CGFloat = 7
    static let smallTile: CGFloat = 8
    static let control: CGFloat = 8
    static let smallButton: CGFloat = 8
    static let regularButton: CGFloat = 8
    static let segmentedTrack: CGFloat = 8
    static let searchField: CGFloat = 8
    static let menuRow: CGFloat = 8
    static let switchTrack: CGFloat = 9
    static let regularTile: CGFloat = 10
    static let option: CGFloat = 10
    static let banner: CGFloat = 10
    static let cardButton: CGFloat = 10
    static let largeButton: CGFloat = 10
    static let resourceCard: CGFloat = 12
    static let card: CGFloat = 12
    static let formGroup: CGFloat = 12
    static let menuCard: CGFloat = 12
    static let sheetMac15: CGFloat = 16
    static let sheetMac26: CGFloat = 16
    static let trayInnerCard: CGFloat = 14
    static let tray: CGFloat = 16

    /// 按系统版本自适应弹窗圆角。
    static var adaptiveSheet: CGFloat {
      if #available(macOS 26.0, *) { sheetMac26 } else { sheetMac15 }
    }
  }

  /// 间距与边距规范。
  enum Spacing {
    static let flatListHorizontal: CGFloat = 20
    static let flatRowVertical: CGFloat = 8
    static let sectionTop: CGFloat = 18
    static let sectionTopFirst: CGFloat = 8
    static let sectionTopSubsequent: CGFloat = 18
    static let sectionBottom: CGFloat = 8
    static let formHorizontalMargin: CGFloat = 20
    static let formCardInnerHorizontal: CGFloat = 14
    static let formSectionIndent: CGFloat = 0
    static let formSectionBottom: CGFloat = 8
    static let formFootnoteTop: CGFloat = 8
    static let rowIconGap: CGFloat = 12
    /// 列表行行高微距补偿。
    static let lineHeightTitlePad: CGFloat = 1.5
    static let lineHeightFactsPad: CGFloat = 1.2
    static let lineHeightSectionPad: CGFloat = 1.25
    /// 列表底部滚动缓冲。
    static let listBottomClearance: CGFloat = 32
    /// 主内容区底部滚动缓冲。
    static let tabBottomClearance: CGFloat = 44
  }

  /// 尺寸与热区规范。
  enum Size {
    static let minHitTarget: CGFloat = 32
    static let formRegularRowHeight: CGFloat = 42
    static let formCompactRowHeight: CGFloat = 38
    static let menuSelectHeight: CGFloat = 30
    static let buttonSmallHeight: CGFloat = 28
    static let buttonRegularHeight: CGFloat = 32
    static let buttonLargeHeight: CGFloat = 40
    static let glassCircleButton: CGFloat = 36
    static let searchFieldHeight: CGFloat = 34
    static let pillMinHeight: CGFloat = 22
    static let tagMinHeight: CGFloat = 18
    static let listBubble: CGFloat = 30
    static let resourceIconRegular: CGFloat = 34
    static let sheetCloseVisual: CGFloat = 28
    static let hairline: CGFloat = 0.5
  }

  /// 主窗口壳、侧边栏、边缘浮卡与双栏设置弹窗布局常量（唯一数据源）。
  enum Shell {
    static let minWindowWidth: CGFloat = 960
    static let minWindowHeight: CGFloat = 640
    static let defaultWindowWidth: CGFloat = 1180
    static let defaultWindowHeight: CGFloat = 760
    static let sidebarWidth: CGFloat = 228
    static let sidebarTopSafeHeight: CGFloat = 38
    static let sidebarItemHeight: CGFloat = 30
    static let sheetGap: CGFloat = 8
    static let sheetCornerRadius: CGFloat = 12
    static let pageHeaderHeight: CGFloat = 52
    static let trafficLightLeadingClearance: CGFloat = 74

    static let settingsNavWidth: CGFloat = 232
    static let settingsDialogCornerRadius: CGFloat = 16
    static let settingsBodyMaxWidth: CGFloat = 640
    static let settingsModalMaxWidth: CGFloat = 960
    static let settingsModalMaxHeight: CGFloat = 700
    static let settingsModalHorizontalInset: CGFloat = 56
    static let settingsModalVerticalInset: CGFloat = 72
    static let settingsMinWindowWidth: CGFloat = 840
    static let settingsMinWindowHeight: CGFloat = 600

    /// 最小窗宽且侧边栏展开时主浮卡的可用宽度（960 - 228 - 8 = 724pt）。
    static let minMainSheetWidth: CGFloat = minWindowWidth - sidebarWidth - sheetGap

    /// 计算指定窗宽与侧栏状态下主内容浮卡的精确可用宽度。
    static func mainSheetWidth(forWindowWidth windowWidth: CGFloat, sidebarCollapsed: Bool)
      -> CGFloat
    {
      let clampedWindow = max(0, windowWidth)
      let horizontalChrome = sidebarCollapsed ? (sheetGap * 2) : (sidebarWidth + sheetGap)
      return max(0, clampedWindow - horizontalChrome)
    }

    /// 计算主窗内设置模态弹窗的自适应尺寸。
    static func settingsModalSize(forWindowSize windowSize: CGSize) -> CGSize {
      let maxAllowedWidth = max(680, windowSize.width - settingsModalHorizontalInset)
      let maxAllowedHeight = max(500, windowSize.height - settingsModalVerticalInset)
      return CGSize(
        width: min(settingsModalMaxWidth, maxAllowedWidth),
        height: min(settingsModalMaxHeight, maxAllowedHeight)
      )
    }
  }

  /// 统一动效时长与弹簧曲线。
  enum Motion {
    static let pressDuration: TimeInterval = 0.12
    static let chipFadeDuration: TimeInterval = 0.16
    static let barFadeDuration: TimeInterval = 0.15
    static let sidebarToggleDuration: TimeInterval = 0.20
    static let modalDuration: TimeInterval = 0.22
    static let pageFadeDuration: TimeInterval = 0.22
    static let segmentedDuration: TimeInterval = 0.24
    static let crossFadeDuration: TimeInterval = 0.24
    static let contentRevealDuration: TimeInterval = 0.26
    static let progressDuration: TimeInterval = 0.30
    static let launchRevealDuration: TimeInterval = 0.34

    static var pressEaseOut: Animation { .easeOut(duration: pressDuration) }
    static var chipEaseOut: Animation { .easeOut(duration: chipFadeDuration) }
    static var filterFadeOut: Animation { .easeOut(duration: barFadeDuration) }
    static var sidebarEase: Animation { .easeInOut(duration: sidebarToggleDuration) }
    static var modalEaseOut: Animation { .easeOut(duration: modalDuration) }
    static var pageFade: Animation { .easeInOut(duration: pageFadeDuration) }
    static var contentReveal: Animation { .easeOut(duration: contentRevealDuration) }
    static var launchReveal: Animation { .easeInOut(duration: launchRevealDuration) }
    static var segmentedSnappy: Animation { .spring(response: 0.24, dampingFraction: 0.84) }
    static var switchPress: Animation { .spring(response: 0.22, dampingFraction: 0.80) }
    static var switchSettle: Animation { .spring(response: 0.30, dampingFraction: 0.68) }
  }
}
