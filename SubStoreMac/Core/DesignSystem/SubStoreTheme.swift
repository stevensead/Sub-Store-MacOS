import AppKit
import SwiftUI
import os

// MARK: - 15 套主题配色（对齐 ClashSurf Mac 端与 Sub-Store iOS 端：默认外观 + 14 套正宗标准双色）

/// Sub-Store macOS 主题配色方案。
/// - `.system`：极简默认外观，完全沿用 Sub-Store 原生克制底色与控制蓝；
/// - 其余 14 套：与 ClashSurf Mac 端及 Sub-Store iOS 端同源的正宗标准双色体系。
nonisolated enum SubStoreThemePalette: String, CaseIterable, Identifiable, Sendable {
  case system
  case blue
  case klein
  case indigoNight
  case periwinkle
  case lake
  case emerald
  case matcha
  case sakura
  case vivaMagenta
  case livingCoral
  case sunset
  case mocha
  case morandi
  case graphite

  var id: Self { self }

  /// 外观设置页 2×7 网格展示的 14 套精选双色（不含顶部通栏的 `.system`）。
  static var named: [Self] {
    allCases.filter { $0 != .system }
  }

  var title: String {
    switch self {
    case .system: L10n.tr("默认外观")
    case .blue: L10n.tr("主题蓝")
    case .klein: L10n.tr("克莱因蓝")
    case .indigoNight: L10n.tr("靛紫夜")
    case .periwinkle: L10n.tr("长春花蓝")
    case .lake: L10n.tr("湖水青")
    case .emerald: L10n.tr("祖母绿")
    case .matcha: L10n.tr("抹茶绿")
    case .sakura: L10n.tr("樱花粉")
    case .vivaMagenta: L10n.tr("非凡洋红")
    case .livingCoral: L10n.tr("活珊瑚橘")
    case .sunset: L10n.tr("落日橙")
    case .mocha: L10n.tr("摩卡慕斯")
    case .morandi: L10n.tr("莫兰迪灰蓝")
    case .graphite: L10n.tr("石墨灰")
    }
  }

  var subtitle: String {
    switch self {
    case .system: L10n.tr("极简黑白，原生克制")
    case .blue: L10n.tr("系统蓝调，清晰克制")
    case .klein: L10n.tr("国际克莱因蓝")
    case .indigoNight: L10n.tr("系统靛蓝与烟熏紫")
    case .periwinkle: L10n.tr("Pantone 2022 年度色")
    case .lake: L10n.tr("热带泻湖的青绿")
    case .emerald: L10n.tr("Pantone 2013 年度色")
    case .matcha: L10n.tr("日式抹茶与草灰绿")
    case .sakura: L10n.tr("春日烟熏樱花粉")
    case .vivaMagenta: L10n.tr("Pantone 2023 年度色")
    case .livingCoral: L10n.tr("Pantone 2019 年度色")
    case .sunset: L10n.tr("黄金时刻的暖橙")
    case .mocha: L10n.tr("Pantone 2025 年度色")
    case .morandi: L10n.tr("莫兰迪低饱和灰蓝")
    case .graphite: L10n.tr("经典石墨灰")
    }
  }

  /// 双色圆点色值（主色、辅色）。
  var stopHexes: (primary: UInt32, secondary: UInt32) {
    switch self {
    case .system: (0x18181B, 0xF4F4F5)
    case .blue: (0x007AFF, 0x5AC8FA)
    case .klein: (0x002FA7, 0x2E5CE6)
    case .indigoNight: (0x5856D6, 0x8964E8)
    case .periwinkle: (0x6667AB, 0x8C8DD4)
    case .lake: (0x0D9488, 0x38BDF8)
    case .emerald: (0x009B77, 0x2EC49E)
    case .matcha: (0x7FA650, 0xA8C675)
    case .sakura: (0xF08CA8, 0xF9BFD0)
    case .vivaMagenta: (0xBB2649, 0xDF5B7B)
    case .livingCoral: (0xFF6F61, 0xFF9A8B)
    case .sunset: (0xF57C00, 0xFFB04F)
    case .mocha: (0xA47864, 0xC69F8A)
    case .morandi: (0x6C8496, 0x93AAB8)
    case .graphite: (0x636870, 0x8E939B)
    }
  }

  var primaryDotColor: Color { Color(hex: stopHexes.primary) }
  var secondaryDotColor: Color { Color(hex: stopHexes.secondary) }

  /// 解析当前明暗模式下的强调主色（默认外观为极简黑白，彩色主题自动适配深色明度）。
  func resolvedControlNSColor(dark: Bool) -> NSColor {
    if self == .system {
      return NSColor(hex: dark ? 0xECECEF : 0x18181B)
    }
    let primary = NSColor(hex: stopHexes.primary)
    let secondary = NSColor(hex: stopHexes.secondary)
    if dark {
      let lifted = primary.mixed(with: secondary, amount: 0.42)
      return lifted.ensuredMinBrightness(0.76)
    }
    return primary.cappedBrightness(0.84)
  }

  /// 解析当前明暗模式下的流光画布双色（`.system` 呈现柔和中性云雾灰）。
  func resolvedBackdropPair(dark: Bool) -> (primary: NSColor, secondary: NSColor) {
    if self == .system {
      return dark
        ? (NSColor(hex: 0x525663), NSColor(hex: 0x2E323D))
        : (NSColor(hex: 0x94A0B4), NSColor(hex: 0xC8D1DF))
    }
    return (NSColor(hex: stopHexes.primary), NSColor(hex: stopHexes.secondary))
  }

  /// `.primary` 柔和主按钮文字色（默认外观为极简黑白，彩色主题高对比自适应）。
  func resolvedPrimaryButtonInk(dark: Bool) -> NSColor {
    if self == .system {
      return NSColor(hex: dark ? 0xF4F4F5 : 0x18181B)
    }
    let base = resolvedControlNSColor(dark: dark)
    if dark {
      return base.mixed(with: .white, amount: 0.45)
    }
    return base.cappedBrightness(0.68)
  }

  /// 实心强调背景上的自适应对比文字色（深墨或纯白）。
  static func contrastInk(on background: NSColor) -> NSColor {
    background.srgbLuminance > 0.28 ? NSColor(hex: 0x111111) : NSColor(hex: 0xFFFFFF)
  }

  /// 流光背景下的同色相清脆主墨色（方案 A：浅色压深同色相墨韵，深色高明度霜白，杜绝中性灰发脏）。
  func resolvedThemedInkNSColor(dark: Bool) -> NSColor {
    tintedInk(
      dark: dark,
      lightSaturation: 0.28,
      lightBrightness: 0.16,
      darkSaturation: 0.10,
      darkBrightness: 0.96,
      alpha: 1.0
    )
  }

  /// 流光背景下的同色相次级文字色。
  func resolvedThemedInk2NSColor(dark: Bool) -> NSColor {
    tintedInk(
      dark: dark,
      lightSaturation: 0.34,
      lightBrightness: 0.28,
      darkSaturation: 0.14,
      darkBrightness: 0.82,
      alpha: dark ? 0.92 : 0.90
    )
  }

  /// 流光背景下的分组标题与元信息色。
  func resolvedThemedInk3NSColor(dark: Bool) -> NSColor {
    tintedInk(
      dark: dark,
      lightSaturation: 0.36,
      lightBrightness: 0.36,
      darkSaturation: 0.16,
      darkBrightness: 0.72,
      alpha: 0.86
    )
  }

  /// 流光背景下的计数数字与辅助文字色（彻底替代糊底中性浅灰）。
  func resolvedThemedFaintNSColor(dark: Bool) -> NSColor {
    tintedInk(
      dark: dark,
      lightSaturation: 0.34,
      lightBrightness: 0.40,
      darkSaturation: 0.16,
      darkBrightness: 0.62,
      alpha: dark ? 0.84 : 0.82
    )
  }

  /// 流光背景下的通用线框图标色（顶栏、齿轮与工具按钮）。
  func resolvedThemedIconInkNSColor(dark: Bool) -> NSColor {
    tintedInk(
      dark: dark,
      lightSaturation: 0.32,
      lightBrightness: 0.26,
      darkSaturation: 0.14,
      darkBrightness: 0.84,
      alpha: dark ? 0.84 : 0.76
    )
  }

  private func tintedInk(
    dark: Bool,
    lightSaturation: CGFloat,
    lightBrightness: CGFloat,
    darkSaturation: CGFloat,
    darkBrightness: CGFloat,
    alpha: CGFloat
  ) -> NSColor {
    if self == .system {
      return NSColor(
        srgbRed: dark ? 0.92 : 0.12,
        green: dark ? 0.93 : 0.14,
        blue: dark ? 0.96 : 0.18,
        alpha: alpha
      )
    }
    let base = NSColor(hex: stopHexes.primary).usingColorSpace(.sRGB) ?? NSColor(hex: 0x007AFF)
    var h: CGFloat = 0
    var s: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    let targetSat = dark ? min(s, darkSaturation) : min(s, lightSaturation)
    let targetBright = dark ? darkBrightness : lightBrightness
    return NSColor(hue: h, saturation: targetSat, brightness: targetBright, alpha: alpha)
      .usingColorSpace(.sRGB) ?? base
  }
}

// MARK: - 画布背景模式（3 档）

nonisolated enum SubStoreBackdropMode: String, CaseIterable, Identifiable, Sendable {
  case standard
  case immersive
  case flowing

  var id: Self { self }

  /// 是否启用了流光/静谧曲面渐变画布。
  var isThemed: Bool { self != .standard }
  /// 是否实时流动。
  var isAnimated: Bool { self == .flowing }

  var title: String {
    switch self {
    case .standard: L10n.tr("纯色默认")
    case .immersive: L10n.tr("静谧渐变")
    case .flowing: L10n.tr("缓流渐变")
    }
  }

  var subtitle: String {
    switch self {
    case .standard: L10n.tr("干净中性底板")
    case .immersive: L10n.tr("静止曲面柔光")
    case .flowing: L10n.tr("丝绸缓缓流转")
    }
  }
}

// MARK: - 卡片材质（4 档，完整对齐 ClashSurf Mac 端）

nonisolated enum SubStoreCardMaterial: String, CaseIterable, Identifiable, Sendable {
  case solid
  case gradient
  case acrylic
  case liquidGlass

  var id: Self { self }

  var title: String {
    switch self {
    case .solid: L10n.tr("纯色")
    case .gradient: L10n.tr("渐变")
    case .acrylic: L10n.tr("亚克力")
    case .liquidGlass: L10n.tr("液态玻璃")
    }
  }

  var subtitle: String {
    switch self {
    case .solid: L10n.tr("干净实底")
    case .gradient: L10n.tr("柔和过渡")
    case .acrylic: L10n.tr("轻度磨砂")
    case .liquidGlass: L10n.tr("高光折射")
    }
  }
}

// MARK: - 12 款应用图标（与 Sub-Store iOS 端 1:1 一致，基于原版正对称四叶交叉 + <> 结构）

nonisolated enum SubStoreAppIcon: String, CaseIterable, Identifiable, Sendable {
  case original
  case minimalLight
  case glassSunset
  case liquidChrome
  case blueprint
  case fluted
  case neon
  case terminal
  case pixel
  case seal
  case constellation
  case sunsetGradient

  var id: Self { self }

  var title: String {
    switch self {
    case .original: L10n.tr("默认 · 暗夜流光")
    case .minimalLight: L10n.tr("米白 · 极简")
    case .glassSunset: L10n.tr("磨砂玻璃")
    case .liquidChrome: L10n.tr("液态全息")
    case .blueprint: L10n.tr("极客蓝图")
    case .fluted: L10n.tr("棱纹玻璃")
    case .neon: L10n.tr("霓虹灯管")
    case .terminal: L10n.tr("终端荧光")
    case .pixel: L10n.tr("像素点阵")
    case .seal: L10n.tr("火漆封印")
    case .constellation: L10n.tr("星云节点")
    case .sunsetGradient: L10n.tr("流霞渐变")
    }
  }

  var subtitle: String {
    switch self {
    case .original: L10n.tr("深墨底上的青绿正对称四叶结，Sub-Store 的起点。")
    case .minimalLight: L10n.tr("暖米白底上的炭黑四叶结，干净克制的日间质感。")
    case .glassSunset: L10n.tr("晚霞柔光底板上，半透明磨砂白结折射微光。")
    case .liquidChrome: L10n.tr("黑曜石深底上，流动珠光铬银折射全息彩虹。")
    case .blueprint: L10n.tr("钴蓝工程网格纸与白色制图轮廓，标注几何坐标。")
    case .fluted: L10n.tr("青绿渐变底板上，竖向棱纹玻璃切出通透折射层次。")
    case .neon: L10n.tr("深夜暗砖墙上，青蓝与品红双色霓虹灯管勾勒轮廓。")
    case .terminal: L10n.tr("CRT 绿色荧光屏与扫描线，极客专属命令行风格。")
    case .pixel: L10n.tr("暖灰点阵底纸与严格正对称像素四叶结硬边投影。")
    case .seal: L10n.tr("复古牛皮纸与麻绳之上，盖一枚深红立体火漆印章。")
    case .constellation: L10n.tr("午夜星海连线织成的全球节点几何星轨。")
    case .sunsetGradient: L10n.tr("珊瑚橘到紫罗兰对角流霞，纯白标志轻盈悬浮。")
    }
  }

  /// App 内预览、品牌标志与程序坞渲染使用的 Asset Catalog 名称（与 iOS 端完全同源）。
  var previewAssetName: String {
    switch self {
    case .original: "BrandAppIcon"
    default: "icon_preview_\(rawValue)"
    }
  }
}

// MARK: - 并发安全的主题运行时快照（供 SubStorePalette 动态色任意线程读取）

nonisolated struct SubStoreThemeSnapshot: Sendable, Equatable {
  var palette: SubStoreThemePalette = .system
  var backdrop: SubStoreBackdropMode = .standard
  var material: SubStoreCardMaterial = .liquidGlass
  var flowSpeed: Double = 1.0
}

nonisolated enum SubStoreThemeRuntime {
  static let flowSpeedRange: ClosedRange<Double> = 0.5...2.0
  static let defaultFlowSpeed: Double = 1.0

  private static let lock = OSAllocatedUnfairLock(initialState: SubStoreThemeSnapshot())

  static var snapshot: SubStoreThemeSnapshot {
    lock.withLock { $0 }
  }

  static func update(
    palette: SubStoreThemePalette,
    backdrop: SubStoreBackdropMode,
    material: SubStoreCardMaterial,
    flowSpeed: Double
  ) {
    let clamped = clampedFlowSpeed(flowSpeed)
    lock.withLock { state in
      state.palette = palette
      state.backdrop = backdrop
      state.material = material
      state.flowSpeed = clamped
    }
  }

  static func clampedFlowSpeed(_ value: Double) -> Double {
    guard value.isFinite else { return defaultFlowSpeed }
    return min(max(value, flowSpeedRange.lowerBound), flowSpeedRange.upperBound)
  }
}

// MARK: - NSColor 色彩数学工具（对齐 ClashSurf 柔化与对比度算法）

nonisolated extension NSColor {
  var srgbComponents: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
    let resolved = usingColorSpace(.sRGB) ?? self
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
    return (r, g, b, a)
  }

  var srgbLuminance: Double {
    let c = srgbComponents
    func lin(_ v: CGFloat) -> Double {
      let x = Double(min(max(v, 0), 1))
      return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
  }

  func mixed(with other: NSColor, amount: CGFloat) -> NSColor {
    let a = srgbComponents
    let b = other.srgbComponents
    let t = min(max(amount, 0), 1)
    return NSColor(
      srgbRed: a.r + (b.r - a.r) * t,
      green: a.g + (b.g - a.g) * t,
      blue: a.b + (b.b - a.b) * t,
      alpha: a.a + (b.a - a.a) * t
    )
  }

  func cappedSaturation(_ limit: CGFloat) -> NSColor {
    let resolved = usingColorSpace(.sRGB) ?? self
    var h: CGFloat = 0
    var s: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    guard s > limit else { return resolved }
    return NSColor(hue: h, saturation: limit, brightness: b, alpha: a).usingColorSpace(.sRGB)
      ?? resolved
  }

  func cappedBrightness(_ limit: CGFloat) -> NSColor {
    let resolved = usingColorSpace(.sRGB) ?? self
    var h: CGFloat = 0
    var s: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    guard b > limit else { return resolved }
    return NSColor(hue: h, saturation: s, brightness: limit, alpha: a).usingColorSpace(.sRGB)
      ?? resolved
  }

  func ensuredMinBrightness(_ floor: CGFloat) -> NSColor {
    let resolved = usingColorSpace(.sRGB) ?? self
    var h: CGFloat = 0
    var s: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    guard b < floor else { return resolved }
    return NSColor(hue: h, saturation: max(s * 0.88, 0.28), brightness: floor, alpha: a)
      .usingColorSpace(.sRGB) ?? resolved
  }
}
