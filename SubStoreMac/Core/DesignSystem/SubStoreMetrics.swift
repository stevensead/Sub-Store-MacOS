import SwiftUI

/// Sub-Store 连续圆角、边距、行高与动效常量。
nonisolated enum SubStoreMetrics {
  /// 全套连续圆角（统一使用 `RoundedRectangle(cornerRadius: ..., style: .continuous)`）。
  enum Radius {
    static let tag: CGFloat = 5
    static let tinyTile: CGFloat = 6
    static let pill: CGFloat = 7
    static let smallTile: CGFloat = 8
    static let smallButton: CGFloat = 9
    static let segmentedThumb: CGFloat = 9
    static let switchTrack: CGFloat = 9
    static let switchKnob: CGFloat = 7
    static let regularButton: CGFloat = 11
    static let segmentedTrack: CGFloat = 11
    static let regularTile: CGFloat = 11
    static let searchField: CGFloat = 12
    static let menuRow: CGFloat = 12
    static let cardButton: CGFloat = 13
    static let banner: CGFloat = 14
    static let option: CGFloat = 14
    static let largeButton: CGFloat = 15
    static let card: CGFloat = 16
    static let formGroup: CGFloat = 16
    static let menuCard: CGFloat = 18
    static let sheetMac15: CGFloat = 16
    static let sheetMac26: CGFloat = 20
    static let trayInnerCard: CGFloat = 20
    static let tray: CGFloat = 24

    /// 按系统版本自适应 Sheet 圆角：macOS 26+ 为 20pt，macOS 15 为 16pt。
    static var adaptiveSheet: CGFloat {
      if #available(macOS 26.0, *) { sheetMac26 } else { sheetMac15 }
    }
  }

  /// 间距与边距规范。
  enum Spacing {
    static let flatListHorizontal: CGFloat = 20
    static let flatRowVertical: CGFloat = 8
    static let sectionTop: CGFloat = 20
    static let sectionTopFirst: CGFloat = 8
    static let sectionTopSubsequent: CGFloat = 16
    static let sectionBottom: CGFloat = 6
    static let formHorizontalMargin: CGFloat = 16
    static let formCardInnerHorizontal: CGFloat = 14
    static let formSectionIndent: CGFloat = 28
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
    static let formRegularRowHeight: CGFloat = 44
    static let formCompactRowHeight: CGFloat = 40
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

  /// 统一动效时长与弹簧曲线。
  enum Motion {
    static let pressDuration: TimeInterval = 0.12
    static let barFadeDuration: TimeInterval = 0.15
    static let segmentedDuration: TimeInterval = 0.22
    static let crossFadeDuration: TimeInterval = 0.24
    static let progressDuration: TimeInterval = 0.30

    static var pressEaseOut: Animation { .easeOut(duration: pressDuration) }
    static var segmentedSnappy: Animation { .snappy(duration: segmentedDuration) }
    static var switchPress: Animation { .spring(response: 0.22, dampingFraction: 0.80) }
    static var switchSettle: Animation { .spring(response: 0.30, dampingFraction: 0.68) }
  }
}
