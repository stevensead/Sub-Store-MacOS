import AppKit
import SwiftUI

/// Sub-Store macOS 语义色彩系统（Light / Dark 双模式动态解析）。
/// 业务与组件视图严禁硬编码 `.black` / `.white` / `.blue` / `.gray`，所有颜色均由此处统一导出。
nonisolated enum SubStorePalette {
  // MARK: - 表面 (Surfaces)

  /// 列表与工作台平铺底色。
  static let app = Color(light: 0xFFFFFF, dark: 0x141416)
  /// 表单与设置页微灰底色。
  static let desk = Color(light: 0xF6F6F7, dark: 0x0E0E10)
  /// 表单分组卡片、弹窗卡、输入卡底色。
  static let card = Color(light: 0xFFFFFF, dark: 0x212124)
  /// Chip、Segmented 轨道、SearchField、Quiet 按钮下沉底色。
  static let subtle = Color(light: 0xF4F4F5, dark: 0x2A2A2D)
  /// Segmented 选中滑块、悬浮 MenuCard 抬升底色。
  static let raised = Color(light: 0xFFFFFF, dark: 0x333336)
  /// 悬停 / 按压态底色。
  static let hover = Color(light: 0x000000, 0.04, dark: 0xFFFFFF, 0.06)
  /// 选中态底色。
  static let selected = Color(light: 0x000000, 0.06, dark: 0xFFFFFF, 0.09)
  /// YAML / JSON / JS 代码预览块底色。
  static let codeBlock = Color(light: 0xF5F5F7, dark: 0x1B1B1F)
  /// 代码预览块暗色内描边（浅色透明）。
  static let codeBlockRing = Color(light: 0x000000, 0.0, dark: 0xFFFFFF, 0.05)
  /// 底部操作托盘底色。
  static let tray = Color(light: 0xF4F4F4, dark: 0x1D1D20)
  /// 浮层与菜单背景遮罩。
  static let scrim = Color(light: 0x10161E, 0.32, dark: 0x000000, 0.52)

  // MARK: - 文字 (Typography)

  /// 主文字（柔和炭黑，拒绝纯黑 `#000000`）。
  static let ink = Color(light: 0x1F1F1F, dark: 0xE9E9EA)
  /// 次文字、表单右侧值、次按钮文字。
  static let ink2 = Color(light: 0x5C5C5C, dark: 0xABABAD)
  /// 分组标题、脚注、时间戳、元信息。
  static let ink3 = Color(light: 0x6E6E6E, dark: 0x98989B)
  /// 占位符、右箭头、最弱辅助文字。
  static let faint = Color(light: 0x9A9A9A, dark: 0x77777A)
  /// 禁用态文字。
  static let disabled = Color(light: 0xB0B0B0, dark: 0x5E5E62)
  /// 静止线框图标色。
  static let iconInk = Color(light: 0x636363, dark: 0xA5A5A7)

  // MARK: - 线框 (Hairlines)

  /// 图标 Tile 内弱描边。
  static let lineSubtle = Color(light: 0x000000, 0.06, dark: 0xFFFFFF, 0.08)
  /// 0.5pt 标准分割线与卡片边。
  static let line = Color(light: 0x000000, 0.10, dark: 0xFFFFFF, 0.12)
  /// 单选环、`KindTag` 描边。
  static let lineStrong = Color(light: 0x000000, 0.16, dark: 0xFFFFFF, 0.18)

  // MARK: - 反色与 Toast

  /// 选中态 `FilterChip`、极少数强主钮背景。
  static let inkFill = Color(light: 0x1B1C1F, dark: 0xECECEE)
  /// `inkFill` 上的反色文字与图标。
  static let onFill = Color(light: 0xFFFFFF, dark: 0x141416)
  /// 底部 Toast 胶囊底色。
  static let toast = Color(light: 0x161C24, dark: 0x2B2B2F)
  /// 底部 Toast 胶囊正文文字色。
  static let toastInk = Color(light: 0xE9EDF2, dark: 0xE9EDF2)
  /// Toast 胶囊高亮操作文字与深色强调面上的纯白文字。
  static let onAccent = Color(hex: 0xFFFFFF)

  // MARK: - 控制蓝 (Controls)

  /// 勾选、选中态、高亮强调蓝。
  static let control = Color(light: 0x0060E2, dark: 0x5B9AFF)
  /// 选中选项轻蓝底色。
  static let controlTint = Color(light: 0x0060E2, 0.07, dark: 0x5B9AFF, 0.11)
  /// `.primary` 轻盈淡蓝主按钮背景。
  static let primaryBg = Color(light: 0x0060E2, 0.09, dark: 0x3582FF, 0.32)
  /// `.primary` 轻盈淡蓝主按钮文字。
  static let primaryInk = Color(light: 0x0A59CC, dark: 0xD6E7FF)
  /// `.primary` 按钮深色模式发丝提亮边。
  static let primaryBorder = Color(light: 0x0060E2, 0.0, dark: 0x6AA5FF, 0.34)
  /// `SoftSwitch` 开启轨道色。
  static let switchOn = Color(light: 0x3C85E9, dark: 0x4D8DFF)
  /// `SoftSwitch` 关闭轨道色。
  static let track = Color(light: 0xD5DAE1, dark: 0x3A424D)
  /// `SoftSwitch` 实体滑块色。
  static let switchKnob = Color(hex: 0xFFFFFF)

  // MARK: - 注意 / 品牌橙 (Attention)

  /// 同步中/需注意文字色。
  static let attention = Color(light: 0xC2410C, dark: 0xFB8A55)
  /// 需注意/新版本角标圆点色。
  static let attentionDot = Color(light: 0xFA5615, dark: 0xFA6E28)
  /// 注意态底色。
  static let attentionTint = Color(light: 0xFFF4EE, dark: 0x2E211B)
  /// 注意态外环描边色。
  static let attentionRing = Color(light: 0xFA5615, 0.30, dark: 0xFA6E28, 0.34)

  // MARK: - 语义状态 (States)

  /// 在线、同步成功、低延迟文字色。
  static let success = Color(light: 0x2E7550, dark: 0x6FBF8F)
  /// 成功强图标色。
  static let ok = Color(light: 0x22A06B, dark: 0x3FBF86)
  /// 在线状态圆点色（与 `ok` 同源，语义清晰）。
  static let online = ok
  /// 成功浅底色。
  static let successTint = Color(light: 0xEAF1ED, dark: 0x1C2B25)
  /// 警告、即将过期、中延迟文字色。
  static let warning = Color(light: 0x936600, dark: 0xD9B463)
  /// 警告浅底色。
  static let warningTint = Color(light: 0xF9F4E6, dark: 0x2D281C)
  /// 删除、错误、高延迟/超时文字色。
  static let danger = Color(light: 0xAC3B2D, dark: 0xEA8A7D)
  /// 危险强调色（破坏性操作行与强标记）。
  static let dangerStrong = Color(light: 0xDC3F3A, dark: 0xE5605A)
  /// `.danger` 按钮底色。
  static let dangerTint = Color(light: 0xFAF3F2, dark: 0x2D2022)
  /// `.danger` 按钮 0.5pt 描边色。
  static let dangerBorder = Color(light: 0xF0DCD9, dark: 0x4A3034)
  /// 归档操作、脚本标签文字色。
  static let violet = Color(light: 0x7A5CC0, dark: 0xA78DF0)
  /// 归档/脚本标签浅底色。
  static let violetTint = Color(light: 0xF2EEFA, dark: 0x29243A)
  /// 中性信息胶囊文字色。
  static let info = Color(light: 0x48525F, dark: 0xAEB6C1)
  /// 中性信息胶囊浅底色。
  static let infoTint = Color(light: 0xF1F2F4, dark: 0x26292E)

  // MARK: - 配额 / 延迟 (Limits & Rings)

  /// 配额 `<70%` 蓝。
  static let limitOk = Color(light: 0x2A78D6, dark: 0x3987E5)
  /// 配额 `70–89%` 琥珀。
  static let limitWarn = Color(light: 0xE5A000, dark: 0xD4A017)
  /// 配额 `>=90%` 红。
  static let limitBad = Color(light: 0xDC3F3A, dark: 0xE5605A)
  /// 进度环与配额条未填充轨道色。
  static let ringTrack = Color(light: 0x000000, 0.09, dark: 0xFFFFFF, 0.12)

  // MARK: - 订阅卡片进度背景 (Progress Background)

  /// 卡片进度背景未填充底色。
  static let progressCardBase = Color(light: 0xF4F4F5, dark: 0x212124)
  /// 卡片进度填充（剩余 > 30%）。
  static let progressFillOk = Color(light: 0x0060E2, 0.12, dark: 0x5B9AFF, 0.26)
  /// 卡片进度填充（剩余 15%–30%）。
  static let progressFillWarn = Color(light: 0xE5A000, 0.16, dark: 0xD4A017, 0.24)
  /// 卡片进度填充（剩余 < 15%）。
  static let progressFillBad = Color(light: 0xDC3F3A, 0.15, dark: 0xE5605A, 0.25)

  // MARK: - 发丝描边、微投影与玻璃回退内部色

  /// `.card` 发丝环。
  static let raiseCardRing = Color(light: 0x000000, 0.08, dark: 0xFFFFFF, 0.11)
  /// `.control` 发丝环。
  static let raiseControlRing = Color(light: 0x000000, 0.14, dark: 0xFFFFFF, 0.16)
  /// `.popover` 发丝环。
  static let raisePopoverRing = Color(light: 0x000000, 0.08, dark: 0xFFFFFF, 0.12)
  /// 基础接触微投影（r: 1, y: 1）。
  static let raiseContactShadow = Color(light: 0x000000, 0.05, dark: 0x000000, 0.30)
  /// `.popover` 深投影（r: 12, y: 10）。
  static let raisePopoverDeepShadow = Color(light: 0x000000, 0.16, dark: 0x000000, 0.70)
  /// `.popover` 浅色近景过渡投影（r: 3, y: 2）。
  static let raisePopoverMidShadow = Color(light: 0x000000, 0.06, dark: 0x000000, 0.0)
  /// 分段滑块接触投影。
  static let segmentedShadow = Color(light: 0x000000, 0.10, dark: 0x000000, 0.28)
  /// 开关滑块常态投影。
  static let switchShadow = Color(light: 0x000000, 0.22, dark: 0x000000, 0.34)
  /// 开关滑块按压态投影。
  static let switchPressedShadow = Color(light: 0x000000, 0.16, dark: 0x000000, 0.28)
  /// Toast 深投影。
  static let toastShadow = Color(light: 0x0A1018, 0.36, dark: 0x0A1018, 0.56)

  /// macOS 15 `.surface` 玻璃回退提亮层。
  static let glassSurfaceHighlight = Color(light: 0xFFFFFF, 0.62, dark: 0xFFFFFF, 0.06)
  /// macOS 15 `.surface` 玻璃回退描边。
  static let glassSurfaceBorder = Color(light: 0x000000, 0.08, dark: 0xFFFFFF, 0.15)
  /// macOS 15 `.surface` 玻璃回退投影。
  static let glassSurfaceShadow = Color(light: 0x000000, 0.06, dark: 0x000000, 0.40)
  /// macOS 15 `.tray` 玻璃回退投影。
  static let glassTrayShadow = Color(light: 0x000000, 0.09, dark: 0x000000, 0.46)
  /// macOS 15 `.darkOverlay` 玻璃回退压暗层。
  static let glassDarkOverlayFill = Color(light: 0x000000, 0.28, dark: 0x000000, 0.34)
  /// macOS 15 `.darkOverlay` 玻璃回退描边。
  static let glassDarkOverlayBorder = Color(light: 0xFFFFFF, 0.20, dark: 0xFFFFFF, 0.20)
  /// macOS 15 `.darkOverlay` 玻璃回退投影。
  static let glassDarkOverlayShadow = Color(light: 0x000000, 0.35, dark: 0x000000, 0.45)

  /// 图标回退首字 Tile 的柔和暖灰/语义色序列。
  static let fallbackTileTints: [(bg: Color, fg: Color)] = [
    (primaryBg, primaryInk),
    (successTint, success),
    (attentionTint, attention),
    (violetTint, violet),
    (warningTint, warning),
    (infoTint, info),
  ]

  // MARK: - AppKit 动态色（NSTextView / AppKit 控件对齐）

  /// 动态解析的主文字炭黑色。
  static let nsInk = NSColor.subStoreDynamic(light: 0x1F1F1F, dark: 0xE9E9EA)
  /// 动态解析的控制强调蓝。
  static let nsControl = NSColor.subStoreDynamic(light: 0x0060E2, dark: 0x5B9AFF)
  /// 动态解析的次级辅助灰色。
  static let nsInk3 = NSColor.subStoreDynamic(light: 0x6E6E6E, dark: 0x98989B)
  /// 动态解析的线框图标灰色。
  static let nsIconInk = NSColor.subStoreDynamic(light: 0x636363, dark: 0xA5A5A7)
  /// 动态解析的代码编辑器背景色。
  static let nsCodeBlock = NSColor.subStoreDynamic(light: 0xF5F5F7, dark: 0x1B1B1F)
  /// 动态解析的标准发丝分割线色。
  static let nsLine = NSColor.subStoreDynamic(
    light: 0x000000,
    lightOpacity: 0.10,
    dark: 0xFFFFFF,
    darkOpacity: 0.12
  )
}

/// 代码语法高亮语义色板（YAML / JSON / JS），遵循 SwiftUI 离主线程解析安全要求。
nonisolated enum SubStoreCodeColors {
  enum Token: UInt8, Sendable {
    case plain
    case comment
    case keyword
    case constant
    case entity
    case function
    case tag
    case string
    case invalid
  }

  static let foreground = Color(light: 0x1F1F1F, dark: 0xF2F2F2)
  static let comment = Color(light: 0x6B7785, dark: 0x7F8C98)
  static let keyword = Color(light: 0xAD3DA4, dark: 0xFF7AB2)
  static let constant = Color(light: 0x272AD8, dark: 0xD9C97C)
  static let entity = foreground
  static let function = Color(light: 0x0F68A0, dark: 0x6BDFFF)
  static let tag = Color(light: 0x0F68A0, dark: 0x6BDFFF)
  static let string = Color(light: 0xC41A16, dark: 0xFF8170)
  static let invalid = Color(light: 0x82071E, dark: 0xFFA198)
  static let match = Color(light: 0xFBE8A7, dark: 0x5B4E2D)

  static func color(_ token: Token) -> Color {
    switch token {
    case .plain: foreground
    case .comment: comment
    case .keyword: keyword
    case .constant: constant
    case .entity: entity
    case .function: function
    case .tag: tag
    case .string: string
    case .invalid: invalid
    }
  }
}

// SwiftUI 可能在非主线程解析动态颜色，因此构造扩展显式标注 nonisolated。
nonisolated extension Color {
  init(hex: UInt32, opacity: Double = 1) {
    self.init(nsColor: NSColor(hex: hex, alpha: opacity))
  }

  init(light: UInt32, dark: UInt32) {
    self.init(light: light, 1, dark: dark, 1)
  }

  init(light: UInt32, _ lightOpacity: Double, dark: UInt32, _ darkOpacity: Double) {
    self.init(
      nsColor: NSColor.subStoreDynamic(
        light: light,
        lightOpacity: lightOpacity,
        dark: dark,
        darkOpacity: darkOpacity
      )
    )
  }
}

nonisolated extension NSColor {
  convenience init(hex: UInt32, alpha: Double = 1) {
    self.init(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: CGFloat(alpha)
    )
  }

  /// 构建动态跟随 macOS 浅色/深色外观的语义 `NSColor`。
  static func subStoreDynamic(
    light: UInt32,
    lightOpacity: Double = 1,
    dark: UInt32,
    darkOpacity: Double = 1
  ) -> NSColor {
    NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return isDark
        ? NSColor(hex: dark, alpha: darkOpacity)
        : NSColor(hex: light, alpha: lightOpacity)
    }
  }
}
