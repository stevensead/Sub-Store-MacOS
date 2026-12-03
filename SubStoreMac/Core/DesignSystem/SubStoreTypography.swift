import AppKit
import SwiftUI

/// 图标与徽章缩放上限常量（23 / 17 ≈ 1.35x），与跨端视觉比例保持一致。
nonisolated enum IconGrowth {
  static let largest: CGFloat = 23.0 / 17.0
}

/// Sub-Store macOS 11 级排版阶梯（SF Pro 主字体 + SF Mono 等宽代码/数字）。
nonisolated enum SubStoreTypography {
  // MARK: - 11 级字号阶梯

  /// 26pt `.semibold`（relativeTo `.title`）— 主工作区顶部大标题。
  static var hello: Font { scaled(26, .semibold, relativeTo: .title) }
  /// 17pt `.semibold`（`.headline`）— 窗口/弹窗头部标题。
  static let navTitle = Font.headline
  /// 16pt `.medium`（`.callout`）— 列表行主标题。
  static let rowTitle = Font.callout.weight(.medium)
  /// 16pt `.semibold`（`.callout`）— 大号按钮文字。
  static let buttonLarge = Font.callout.weight(.semibold)
  /// 16pt `.regular`（`.callout`）— 正文与常规表单行。
  static let body = Font.callout
  /// 15.5pt `.regular`（`.callout`）— 紧凑表单行与大标题副文。
  static var compactRow: Font { scaled(15.5, .regular, relativeTo: .callout) }
  /// 15pt `.medium`（`.subheadline`）— 常规按钮文字。
  static var button: Font { scaled(15, .medium, relativeTo: .subheadline) }
  /// 15pt `.regular`（`.subheadline`）— 表单右侧值。
  static var formValue: Font { scaled(15, .regular, relativeTo: .subheadline) }
  /// 14pt `.medium`（`.subheadline`）— FilterChip / Segmented 选项文字。
  static var chip: Font { scaled(14, .medium, relativeTo: .subheadline) }
  /// 14pt `.regular`（`.subheadline`）— Banner 正文。
  static var banner: Font { scaled(14, .regular, relativeTo: .subheadline) }
  /// 14pt `.medium`（`.subheadline`）— 分段控件常规选项。
  static var segmented: Font { scaled(14, .medium, relativeTo: .subheadline) }
  /// 13.5pt `.medium`（`.footnote`，严禁大写 `.textCase(nil)`）— 列表与表单分组标题。
  static var section: Font { scaled(13.5, .medium, relativeTo: .footnote) }
  /// 13.5pt `.medium`（`.footnote`）— 小号按钮文字。
  static var buttonSmall: Font { scaled(13.5, .medium, relativeTo: .footnote) }
  /// 13.5pt `.semibold`（`.callout`）— 紧凑资源卡片主标题。
  static var cardTitle: Font { scaled(13.5, .semibold, relativeTo: .callout) }
  /// 12pt `.regular`（`.caption`）— 紧凑资源卡片副文与流量数字。
  static var cardMeta: Font { scaled(12, .regular, relativeTo: .caption) }
  /// 13pt `.regular`（`.footnote`）— 列表副文、元信息、时间戳。
  static let facts = Font.footnote
  /// 13pt `.regular`（`.footnote`）— 表单分组脚注。
  static var footnote: Font { scaled(13, .regular, relativeTo: .footnote) }
  /// 12.5pt `.medium`（`.caption`）— StatusPill 胶囊标签。
  static var pill: Font { scaled(12.5, .medium, relativeTo: .caption) }
  /// 12.5pt `.regular` 等宽（`.caption`）— 代码块、路径与命令片段。
  static var code: Font { mono(12.5, relativeTo: .caption) }
  /// 11.5pt `.semibold`（`.caption2`）— 数量角标。
  static var badge: Font { scaled(11.5, .semibold, relativeTo: .caption2) }
  /// 11pt `.medium`（`.caption2`）— KindTag 协议细框标签。
  static var tag: Font { scaled(11, .medium, relativeTo: .caption2) }
  /// 11pt `.regular` 等宽（`.caption2`）— 代码视图行号。
  static var lineNumber: Font { mono(11, relativeTo: .caption2) }

  // MARK: - 通用字体构造

  /// 按指定基础字号与字重构造系统字体（macOS 桌面环境采用清晰精确字号）。
  static func scaled(
    _ size: CGFloat,
    _ weight: NSFont.Weight = .regular,
    relativeTo _: Font.TextStyle
  ) -> Font {
    Font(NSFont.systemFont(ofSize: size, weight: weight))
  }

  /// SF Mono 等宽字体（默认 13.5pt）。
  static func mono(
    _ size: CGFloat = 13.5,
    relativeTo _: Font.TextStyle = .subheadline,
    weight: NSFont.Weight = .regular
  ) -> Font {
    Font(NSFont.monospacedSystemFont(ofSize: size, weight: weight))
  }

  /// AppKit 控件专用等宽 `NSFont`（供 `NSTextView` 与行号标尺使用）。
  static func monoNSFont(
    _ size: CGFloat = 13,
    weight: NSFont.Weight = .regular
  ) -> NSFont {
    .monospacedSystemFont(ofSize: size, weight: weight)
  }

  /// AppKit 控件专用系统 `NSFont`。
  static func systemNSFont(
    _ size: CGFloat,
    weight: NSFont.Weight = .regular
  ) -> NSFont {
    .systemFont(ofSize: size, weight: weight)
  }

  /// 图标字体。
  static func icon(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
    Font(NSFont.systemFont(ofSize: size, weight: weight))
  }

  /// 图标容器尺寸。
  static func iconSpace(_ length: CGFloat) -> CGFloat {
    length
  }
}
