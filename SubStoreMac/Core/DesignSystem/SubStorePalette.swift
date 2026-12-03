import AppKit
import SwiftUI

/// Sub-Store macOS 语义色彩系统（Light / Dark 双模式动态解析）。
/// 业务与组件视图严禁硬编码 `.black` / `.white` / `.blue` / `.gray`，所有颜色均由此处统一导出。
nonisolated enum SubStorePalette {
  // MARK: - 表面 (Surfaces)

  /// 不透明原始列表底色（供独立弹窗与纯色回退使用）。
  static let solidApp = Color(light: 0xFFFFFF, dark: 0x141416)
  /// 不透明原始侧边栏底色。
  static let solidSidebar = Color(light: 0xF8F8F8, dark: 0x0E0E10)
  /// 不透明原始工作台微灰底色。
  static let solidDesk = Color(light: 0xF6F6F7, dark: 0x0E0E10)
  /// 不透明原始卡片底色。
  static let solidCard = Color(light: 0xFFFFFF, dark: 0x212124)

  /// 列表与工作台平铺底色（开启流光画布时自动转透，由主浮卡与底层丝绸曲面承接）。
  static let app = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
        return .clear
      }
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return NSColor(hex: isDark ? 0x141416 : 0xFFFFFF)
    }
  )
  /// 左侧导航边栏底色（开启流光画布时透明透出丝绸流光）。
  static let sidebar = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
        return .clear
      }
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return NSColor(hex: isDark ? 0x0E0E10 : 0xF8F8F8)
    }
  )
  /// 卡片网格工作台、表单与设置页微灰底色（开启流光画布时转透）。
  static let desk = Color(nsColor: nsDesk)
  /// 表单分组卡片、资源卡片、弹窗卡、输入卡底色（流光模式下随四档卡片材质通透度自适应）。
  static let card = Color(nsColor: nsCard)
  /// 资源卡片方案 A 底部操作槽微浅底色（流光模式下随四档卡片材质通透度自适应）。
  static let cardFooter = Color(nsColor: nsCardFooter)
  /// Chip、Segmented 轨道、SearchField、Quiet 按钮下沉底色（流光模式下改用清透纯白微雾，杜绝发黄发灰）。
  static let subtle = Color(nsColor: nsSubtle)
  /// Segmented 选中滑块、悬浮 MenuCard 抬升底色。
  static let raised = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
        return NSColor(hex: 0xFFFFFF, alpha: isDark ? 0.18 : 0.88)
      }
      return NSColor(hex: isDark ? 0x333336 : 0xFFFFFF)
    }
  )
  /// 悬停 / 按压态底色。
  static let hover = Color(light: 0x000000, 0.04, dark: 0xFFFFFF, 0.06)
  /// 选中态底色。
  static let selected = Color(light: 0x000000, 0.06, dark: 0xFFFFFF, 0.08)
  /// YAML / JSON / JS 代码预览块底色。
  static let codeBlock = Color(nsColor: nsCodeBlock)
  /// 代码预览块暗色内描边（浅色透明）。
  static let codeBlockRing = Color(light: 0x000000, 0.0, dark: 0xFFFFFF, 0.05)
  /// 底部操作托盘底色。
  static let tray = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
        return isDark
          ? NSColor(hex: 0x1A1D27, alpha: 0.72)
          : NSColor(hex: 0xFFFFFF, alpha: 0.56)
      }
      return NSColor(hex: isDark ? 0x1D1D20 : 0xF4F4F4)
    }
  )
  /// 浮层与菜单背景遮罩。
  static let scrim = Color(light: 0x10161E, 0.32, dark: 0x000000, 0.52)
  /// 骨架屏静态占位底色。
  static let skeletonBase = Color(light: 0x000000, 0.055, dark: 0xFFFFFF, 0.075)
  /// 骨架屏扫光高亮带。
  static let skeletonHighlight = Color(light: 0xFFFFFF, 0.58, dark: 0xFFFFFF, 0.14)

  // MARK: - 文字 (Typography · 默认纯色保持原生炭灰，流光背景自动切换为同色相清脆墨色)

  /// 主文字（柔和炭黑，拒绝纯黑 `#000000`；流光模式下自动适配同色相深墨/霜白）。
  static let ink = Color(nsColor: nsInk)
  /// 次文字、表单右侧值、次按钮文字。
  static let ink2 = Color(nsColor: nsInk2)
  /// 分组标题、脚注、时间戳、元信息。
  static let ink3 = Color(nsColor: nsInk3)
  /// 占位符、右箭头、最弱辅助文字。
  static let faint = Color(nsColor: nsFaint)
  /// 禁用态文字。
  static let disabled = Color(light: 0x949494, dark: 0x6E6E72)
  /// 静止线框图标色。
  static let iconInk = Color(nsColor: nsIconInk)

  // MARK: - 线框 (Hairlines)

  /// 图标 Tile 内弱描边。
  static let lineSubtle = Color(light: 0x000000, 0.06, dark: 0xFFFFFF, 0.08)
  /// 0.5pt 标准分割线与卡片边。
  static let line = Color(light: 0x000000, 0.10, dark: 0xFFFFFF, 0.12)
  /// 单选环、`KindTag` 描边。
  static let lineStrong = Color(light: 0x000000, 0.16, dark: 0xFFFFFF, 0.18)

  // MARK: - 反色与 Toast

  /// 选中态 `FilterChip`、分段 `SubStoreSegmented` 与强主钮背景（彩色主题下联动主题色，默认外观保持极简黑白）。
  static let inkFill = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let snap = SubStoreThemeRuntime.snapshot
      if snap.palette != .system {
        return snap.palette.resolvedControlNSColor(dark: isDark)
      }
      return NSColor(hex: isDark ? 0xECECEE : 0x1B1C1F)
    }
  )
  /// `inkFill` 上的反色文字与图标。
  static let onFill = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let snap = SubStoreThemeRuntime.snapshot
      if snap.palette != .system {
        let bg = snap.palette.resolvedControlNSColor(dark: isDark)
        return SubStoreThemePalette.contrastInk(on: bg)
      }
      return NSColor(hex: isDark ? 0x141416 : 0xFFFFFF)
    }
  )
  /// 底部 Toast 胶囊底色。
  static let toast = Color(light: 0x161C24, dark: 0x2B2B2F)
  /// 底部 Toast 胶囊正文文字色。
  static let toastInk = Color(light: 0xE9EDF2, dark: 0xE9EDF2)
  /// Toast 胶囊高亮操作文字与深色强调面上的纯白文字。
  static let onAccent = Color(hex: 0xFFFFFF)

  // MARK: - 控制强调色 (Controls · 随 15 套主题配色动态解析，默认外观保持原控制蓝)

  /// 勾选、选中态、高亮强调色。
  static let control = Color(nsColor: nsControl)
  /// 选中选项轻强调底色。
  static let controlTint = Color(nsColor: nsControlTint)
  /// `.primary` 轻盈主按钮背景。
  static let primaryBg = Color(nsColor: nsPrimaryBg)
  /// `.primary` 轻盈主按钮文字。
  static let primaryInk = Color(nsColor: nsPrimaryInk)
  /// `.primary` 按钮深色模式发丝提亮边。
  static let primaryBorder = Color(nsColor: nsPrimaryBorder)
  /// `SoftSwitch` 开启轨道色。
  static let switchOn = Color(nsColor: nsSwitchOn)
  /// `SoftSwitch` 关闭轨道色。
  static let track = Color(light: 0xD5DAE1, dark: 0x3A424D)
  /// `SoftSwitch` 实体滑块色。
  static let switchKnob = Color(hex: 0xFFFFFF)

  /// 显式按当前 `colorScheme` 与 `palette` 解析强调色（用于触发 SwiftUI 即时重绘）。
  static func controlColor(
    for colorScheme: ColorScheme,
    palette: SubStoreThemePalette
  ) -> Color {
    Color(nsColor: palette.resolvedControlNSColor(dark: colorScheme == .dark))
  }

  /// 显式按当前 `colorScheme` 与 `palette` 解析实心强调色上的高对比前景色。
  static func onControlInk(
    for colorScheme: ColorScheme,
    palette: SubStoreThemePalette
  ) -> Color {
    let accent = palette.resolvedControlNSColor(dark: colorScheme == .dark)
    return Color(nsColor: SubStoreThemePalette.contrastInk(on: accent))
  }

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
  /// 中性信息胶囊浅底色（流光模式下使用清透白雾，避免发黄发灰）。
  static let infoTint = Color(
    nsColor: NSColor(name: nil) { @Sendable appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
        return NSColor(hex: 0xFFFFFF, alpha: isDark ? 0.11 : 0.50)
      }
      return NSColor(hex: isDark ? 0x26292E : 0xF1F2F4)
    }
  )

  // MARK: - 配额 / 延迟 (Limits & Rings)

  /// 配额 `<70%` 正常强调色（默认外观保持原蓝，彩色主题下自动联动）。
  static let limitOk = Color(nsColor: nsLimitOk)
  /// 配额 `70–89%` 琥珀。
  static let limitWarn = Color(light: 0xE5A000, dark: 0xD4A017)
  /// 配额 `>=90%` 红。
  static let limitBad = Color(light: 0xDC3F3A, dark: 0xE5605A)
  /// 进度环与配额条未填充轨道色。
  static let ringTrack = Color(light: 0x000000, 0.09, dark: 0xFFFFFF, 0.12)

  // MARK: - 订阅卡片进度背景 (Progress Background)

  /// 卡片进度背景未填充底色。
  static let progressCardBase = Color(nsColor: nsProgressCardBase)
  /// 卡片进度填充（剩余 > 30%，默认外观保持原蓝，彩色主题下自动联动）。
  static let progressFillOk = Color(nsColor: nsProgressFillOk)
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
  /// 资源卡片悬停微抬投影。
  static let raiseCardHoverShadow = Color(light: 0x000000, 0.09, dark: 0x000000, 0.44)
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

  // MARK: - AppKit 动态色（NSTextView / NSCollectionView 原生控件对齐）

  /// 动态解析的不透明工作台微灰底色。
  static let nsSolidDesk = NSColor.subStoreDynamic(light: 0xF6F6F7, dark: 0x0E0E10)

  /// 动态解析的工作台微灰底色（流光画布下转透以透出底层丝绸渐变）。
  static let nsDesk = NSColor(name: nil) { @Sendable appearance in
    if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
      return .clear
    }
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return NSColor(hex: isDark ? 0x0E0E10 : 0xF6F6F7)
  }

  /// 动态解析的卡片底色（流光画布下随四档卡片材质调整通透度）。
  static let nsCard = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0x212124 : 0xFFFFFF)
    }
    switch snap.material {
    case .solid:
      return NSColor(hex: isDark ? 0x212126 : 0xFFFFFF, alpha: isDark ? 0.94 : 0.95)
    case .gradient:
      return NSColor(hex: isDark ? 0x22232B : 0xFFFFFF, alpha: isDark ? 0.88 : 0.88)
    case .acrylic:
      return NSColor(hex: isDark ? 0x222530 : 0xFFFFFF, alpha: isDark ? 0.66 : 0.72)
    case .liquidGlass:
      return NSColor(hex: isDark ? 0x1E2331 : 0xFFFFFF, alpha: isDark ? 0.30 : 0.34)
    }
  }

  /// 动态解析的卡片方案 A 底部微浅操作槽底色。
  static let nsCardFooter = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0x19191D : 0xFAFAFB)
    }
    switch snap.material {
    case .solid:
      return NSColor(hex: isDark ? 0x1A1B20 : 0xF8F9FB, alpha: isDark ? 0.92 : 0.92)
    case .gradient:
      return NSColor(hex: isDark ? 0x1B1D26 : 0xF7F8FB, alpha: isDark ? 0.82 : 0.82)
    case .acrylic:
      return NSColor(hex: isDark ? 0x191C26 : 0xF3F5F9, alpha: isDark ? 0.56 : 0.58)
    case .liquidGlass:
      return NSColor(hex: isDark ? 0x1A1E2A : 0xFFFFFF, alpha: isDark ? 0.44 : 0.48)
    }
  }
  /// 动态解析的下沉微灰底色（流光模式下自动切换为纯白微透雾底，彻底消除发黄发脏感）。
  static let nsSubtle = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
      return NSColor(hex: 0xFFFFFF, alpha: isDark ? 0.09 : 0.44)
    }
    return NSColor(hex: isDark ? 0x2A2A2D : 0xF4F4F5)
  }
  /// 动态解析的悬停 / 按压态底色。
  static let nsHover = NSColor.subStoreDynamic(
    light: 0x000000, lightOpacity: 0.04, dark: 0xFFFFFF, darkOpacity: 0.06
  )
  /// 动态解析的主文字炭黑色（流光模式下自动解析为同色相深墨/霜白）。
  static let nsInk = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0xE9E9EA : 0x1F1F1F)
    }
    return snap.palette.resolvedThemedInkNSColor(dark: isDark)
  }
  /// 动态解析的次文字色。
  static let nsInk2 = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0xABABAD : 0x5C5C5C)
    }
    return snap.palette.resolvedThemedInk2NSColor(dark: isDark)
  }
  /// 动态解析的次级辅助灰色。
  static let nsInk3 = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0x98989B : 0x686868)
    }
    return snap.palette.resolvedThemedInk3NSColor(dark: isDark)
  }
  /// 动态解析的最弱辅助文字色。
  static let nsFaint = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0x77777A : 0x9A9A9A)
    }
    return snap.palette.resolvedThemedFaintNSColor(dark: isDark)
  }
  /// 动态解析的线框图标灰色。
  static let nsIconInk = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0xA5A5A7 : 0x636363)
    }
    return snap.palette.resolvedThemedIconInkNSColor(dark: isDark)
  }
  /// 动态解析的控制强调色（默认外观为极简黑白，切换主题配色后动态联动）。
  static let nsControl = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return SubStoreThemeRuntime.snapshot.palette.resolvedControlNSColor(dark: isDark)
  }
  /// 动态解析的选中轻强调底色。
  static let nsControlTint = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0xFFFFFF : 0x18181B, alpha: isDark ? 0.10 : 0.065)
    }
    return palette.resolvedControlNSColor(dark: isDark).withAlphaComponent(isDark ? 0.14 : 0.09)
  }
  /// 动态解析的 `.primary` 主按钮底色。
  static let nsPrimaryBg = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0xFFFFFF : 0x18181B, alpha: isDark ? 0.14 : 0.085)
    }
    return palette.resolvedControlNSColor(dark: isDark).withAlphaComponent(isDark ? 0.28 : 0.12)
  }
  /// 动态解析的 `.primary` 主按钮文字色。
  static let nsPrimaryInk = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return SubStoreThemeRuntime.snapshot.palette.resolvedPrimaryButtonInk(dark: isDark)
  }
  /// 动态解析的 `.primary` 主按钮发丝描边色。
  static let nsPrimaryBorder = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0xFFFFFF : 0x18181B, alpha: isDark ? 0.24 : 0.14)
    }
    guard isDark else { return .clear }
    return palette.resolvedControlNSColor(dark: true).withAlphaComponent(0.36)
  }
  /// 动态解析的图标弱描边色。
  static let nsLineSubtle = NSColor.subStoreDynamic(
    light: 0x000000, lightOpacity: 0.06, dark: 0xFFFFFF, darkOpacity: 0.08
  )
  /// 动态解析的标准发丝分割线色。
  static let nsLine = NSColor.subStoreDynamic(
    light: 0x000000, lightOpacity: 0.10, dark: 0xFFFFFF, darkOpacity: 0.12
  )
  /// 动态解析的 KindTag 强描边色。
  static let nsLineStrong = NSColor.subStoreDynamic(
    light: 0x000000, lightOpacity: 0.16, dark: 0xFFFFFF, darkOpacity: 0.18
  )
  /// 动态解析的代码编辑器背景色。
  static let nsCodeBlock = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    if SubStoreThemeRuntime.snapshot.backdrop.isThemed {
      return isDark
        ? NSColor(hex: 0x161923, alpha: 0.62)
        : NSColor(hex: 0xFFFFFF, alpha: 0.48)
    }
    return NSColor(hex: isDark ? 0x1B1B1F : 0xF5F5F7)
  }
  /// 动态解析的配额进度条轨道色。
  static let nsRingTrack = NSColor.subStoreDynamic(
    light: 0x000000, lightOpacity: 0.09, dark: 0xFFFFFF, darkOpacity: 0.12
  )
  /// 动态解析的配额三档与语义状态色。
  static let nsLimitOk = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0xD4D4D8 : 0x27272A)
    }
    return palette.resolvedControlNSColor(dark: isDark)
  }
  static let nsLimitWarn = NSColor.subStoreDynamic(light: 0xE5A000, dark: 0xD4A017)
  static let nsLimitBad = NSColor.subStoreDynamic(light: 0xDC3F3A, dark: 0xE5605A)
  static let nsOk = NSColor.subStoreDynamic(light: 0x22A06B, dark: 0x3FBF86)
  static let nsSuccess = NSColor.subStoreDynamic(light: 0x2E7550, dark: 0x6FBF8F)
  static let nsSuccessTint = NSColor.subStoreDynamic(light: 0xEAF1ED, dark: 0x1C2B25)
  static let nsWarning = NSColor.subStoreDynamic(light: 0x936600, dark: 0xD9B463)
  static let nsWarningTint = NSColor.subStoreDynamic(light: 0xF9F4E6, dark: 0x2D281C)
  static let nsDanger = NSColor.subStoreDynamic(light: 0xAC3B2D, dark: 0xEA8A7D)
  static let nsDangerTint = NSColor.subStoreDynamic(light: 0xFAF3F2, dark: 0x2D2022)
  /// 动态解析的进度底色卡片未填充与三档填充色。
  static let nsProgressCardBase = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let snap = SubStoreThemeRuntime.snapshot
    guard snap.backdrop.isThemed else {
      return NSColor(hex: isDark ? 0x212124 : 0xF4F4F5)
    }
    switch snap.material {
    case .solid:
      return NSColor(hex: isDark ? 0x212126 : 0xF4F5F7, alpha: 0.94)
    case .gradient:
      return NSColor(hex: isDark ? 0x22242C : 0xF5F6FA, alpha: 0.86)
    case .acrylic:
      return NSColor(hex: isDark ? 0x222530 : 0xFFFFFF, alpha: isDark ? 0.64 : 0.70)
    case .liquidGlass:
      return NSColor(hex: isDark ? 0x242836 : 0xFFFFFF, alpha: isDark ? 0.54 : 0.64)
    }
  }
  static let nsProgressFillOk = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0xFFFFFF : 0x18181B, alpha: isDark ? 0.14 : 0.085)
    }
    return palette.resolvedControlNSColor(dark: isDark).withAlphaComponent(isDark ? 0.28 : 0.14)
  }
  static let nsProgressFillWarn = NSColor.subStoreDynamic(
    light: 0xE5A000, lightOpacity: 0.16, dark: 0xD4A017, darkOpacity: 0.24
  )
  static let nsProgressFillBad = NSColor.subStoreDynamic(
    light: 0xDC3F3A, lightOpacity: 0.15, dark: 0xE5605A, darkOpacity: 0.25
  )
  /// 动态解析的开关轨道色。
  static let nsSwitchOn = NSColor(name: nil) { @Sendable appearance in
    let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let palette = SubStoreThemeRuntime.snapshot.palette
    if palette == .system {
      return NSColor(hex: isDark ? 0x6E6E76 : 0x18181B)
    }
    return palette.resolvedControlNSColor(dark: isDark)
  }
  static let nsTrack = NSColor.subStoreDynamic(light: 0xD5DAE1, dark: 0x3A424D)
  /// 动态解析的回退首字 Tile 色序列。
  static let nsFallbackTileTints: [(bg: NSColor, fg: NSColor)] = [
    (nsPrimaryBg, nsPrimaryInk),
    (nsSuccessTint, nsSuccess),
    (
      NSColor.subStoreDynamic(light: 0xFFF4EE, dark: 0x2E211B),
      NSColor.subStoreDynamic(light: 0xC2410C, dark: 0xFB8A55)
    ),
    (
      NSColor.subStoreDynamic(light: 0xF2EEFA, dark: 0x29243A),
      NSColor.subStoreDynamic(light: 0x7A5CC0, dark: 0xA78DF0)
    ),
    (nsWarningTint, nsWarning),
    (
      NSColor.subStoreDynamic(light: 0xF1F2F4, dark: 0x26292E),
      NSColor.subStoreDynamic(light: 0x48525F, dark: 0xAEB6C1)
    ),
  ]
}

/// 代码语法高亮 6 色语义色板（YAML / JSON / JS / TS），确保只读预览与可编辑编辑器共享唯一配色源，
/// 并在浅/深模式代码底板上均满足高对比可读性。
nonisolated enum SubStoreCodeColors {
  enum Token: UInt8, Sendable, CaseIterable {
    case plain
    case comment
    case keyword
    case constant
    case entity
    case function
    case tag
    case type
    case string
    case invalid
  }

  /// 每个词法角色对应的浅/深十六进制色值（唯一配色定义源）。
  static func hexPair(for token: Token) -> (light: UInt32, dark: UInt32) {
    switch token {
    case .plain, .entity: (0x1F1F1F, 0xE9E9EA)
    case .keyword: (0x8250DF, 0xC29BFF)
    case .string: (0x1A7F4B, 0x5CC08E)
    case .constant: (0xB05800, 0xF0A35E)
    case .function, .tag: (0x2463C7, 0x79B0FF)
    case .type: (0x8A6100, 0xE3B341)
    case .comment: (0x8A929C, 0x7D8590)
    case .invalid: (0xCF222E, 0xFF7B72)
    }
  }

  static let foreground = color(.plain)
  static let comment = color(.comment)
  static let keyword = color(.keyword)
  static let constant = color(.constant)
  static let entity = color(.entity)
  static let function = color(.function)
  static let tag = color(.tag)
  static let type = color(.type)
  static let string = color(.string)
  static let invalid = color(.invalid)
  static let match = Color(light: 0xFBE8A7, dark: 0x5B4E2D)

  static func color(_ token: Token) -> Color {
    let pair = hexPair(for: token)
    return Color(light: pair.light, dark: pair.dark)
  }

  static func nsColor(_ token: Token) -> NSColor {
    let pair = hexPair(for: token)
    return NSColor.subStoreDynamic(light: pair.light, dark: pair.dark)
  }

  static var lineNumberNSColor: NSColor {
    nsColor(.comment)
  }

  static var matchNSColor: NSColor {
    NSColor.subStoreDynamic(light: 0xFBE8A7, dark: 0x5B4E2D)
  }

  static var activeMatchNSColor: NSColor {
    NSColor.subStoreDynamic(light: 0xFFD060, dark: 0x9E7A2B)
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

  /// 按比例缩放颜色原有透明度，完整保留动态语义色自身携带的浅透明度（例如 `nsPrimaryBg`），
  /// 严禁使用 `.withAlphaComponent(1.0)` 直接覆写为不透明实心色。
  func multiplyingAlpha(by factor: CGFloat) -> NSColor {
    let clamped = min(max(factor, 0), 1)
    guard clamped < 0.999 else { return self }
    let resolved = usingColorSpace(.sRGB) ?? self
    return resolved.withAlphaComponent(resolved.alphaComponent * clamped)
  }
}
