import AppKit
import Combine
import SwiftUI

// MARK: - 4×4 曲面丝绸流光渐变背景（对齐 ClashSurf Mac 端 PageBackdrop.swift）

/// Sub-Store macOS 窗口底层画布：
/// - `.standard`：纯净中性底板（`fallbackColor`，100% 保持默认原生外观）；
/// - `.immersive`：静止 4×4 GPU 双三次丝绸曲面柔光渐变；
/// - `.flowing`：上限 30fps GPU 缓慢流转曲面丝绸渐变，仅在窗口为 key 且未被遮挡时运行，失焦 / 遮挡 / 隐藏 / 减弱动态效果 / 低电量模式时彻底暂停。
struct SubStorePageBackdrop: View {
  var fallbackColor: Color = SubStorePalette.sidebar

  @Environment(AppPreferences.self) private var preferences: AppPreferences?

  var body: some View {
    let snapshot = SubStoreThemeRuntime.snapshot
    let mode = preferences?.backdropMode ?? snapshot.backdrop
    let palette = preferences?.themePalette ?? snapshot.palette
    let speed = preferences?.flowSpeed ?? snapshot.flowSpeed

    Group {
      if mode.isThemed {
        SubStoreMeshBackdrop(
          palette: palette,
          flowing: mode.isAnimated,
          flowSpeed: speed
        )
      } else {
        fallbackColor
      }
    }
    .ignoresSafeArea()
    .allowsHitTesting(false)
  }
}

/// 原生 GPU 4×4 曲面丝绸渐变画布（macOS 15+ 全版本 `MeshGradient` 硬件加速，零色带断层）。
struct SubStoreMeshBackdrop: View {
  let palette: SubStoreThemePalette
  let flowing: Bool
  var flowSpeed: Double = SubStoreThemeRuntime.defaultFlowSpeed
  var fixedTime: Double? = nil

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var phaseClock = FlowPhaseClock()
  @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
  @State private var isWindowVisible = false

  nonisolated static let frameInterval: TimeInterval = 1.0 / 30.0

  nonisolated static func shouldAnimate(
    flowing: Bool,
    fixedTime: Double?,
    controlActiveState: ControlActiveState,
    isWindowVisible: Bool,
    reduceMotion: Bool,
    isLowPowerMode: Bool
  ) -> Bool {
    flowing
      && fixedTime == nil
      && controlActiveState == .key
      && isWindowVisible
      && !reduceMotion
      && !isLowPowerMode
  }

  /// 相位累加器：实时调节流动速度时按 `dt * speed` 平滑推进，彻底避免拖动滑条时画面跳变。
  @MainActor
  final class FlowPhaseClock {
    private var lastTimestamp: TimeInterval?
    private var phase: Double = 0

    func advance(to now: TimeInterval, speed: Double, active: Bool) -> Double {
      let clamped = SubStoreThemeRuntime.clampedFlowSpeed(speed)
      guard active else {
        lastTimestamp = nil
        return phase
      }
      if let last = lastTimestamp {
        let dt = min(max(now - last, 0), 0.1)
        phase += dt * clamped
      }
      lastTimestamp = now
      return phase
    }
  }

  private var shouldAnimate: Bool {
    Self.shouldAnimate(
      flowing: flowing,
      fixedTime: fixedTime,
      controlActiveState: controlActiveState,
      isWindowVisible: isWindowVisible,
      reduceMotion: reduceMotion,
      isLowPowerMode: isLowPowerMode
    )
  }

  @ViewBuilder
  var body: some View {
    if flowing, fixedTime == nil {
      TimelineView(.animation(minimumInterval: Self.frameInterval, paused: !shouldAnimate)) {
        timeline in
        let time = phaseClock.advance(
          to: timeline.date.timeIntervalSinceReferenceDate,
          speed: flowSpeed,
          active: shouldAnimate
        )
        meshView(time: time)
      }
      .onWindowVisibilityChange { visible in
        isWindowVisible = visible
      }
      .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) {
        _ in
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
      }
    } else {
      meshView(time: fixedTime ?? 7.0)
    }
  }

  private func meshView(time t: Double) -> some View {
    let dark = colorScheme == .dark
    let pair = palette.resolvedBackdropPair(dark: dark)
    let colors = Self.meshColors(primary: pair.primary, secondary: pair.secondary, dark: dark)
    let points = Self.meshPoints(time: t)

    return MeshGradient(
      width: 4,
      height: 4,
      points: points,
      colors: colors,
      smoothsColors: true
    )
  }

  /// 4×4 网格节点：四边锚定在边界不露缝，内部 4 个核心点与左右中段以 11.5–18s 错相周期柔和起伏。
  nonisolated static func meshPoints(time t: Double) -> [SIMD2<Float>] {
    func f(_ v: Double) -> Float { Float(v) }
    let w1 = 2.0 * Double.pi * t / 13.0
    let w2 = 2.0 * Double.pi * t / 16.5
    let w3 = 2.0 * Double.pi * t / 11.5
    let w4 = 2.0 * Double.pi * t / 18.0

    let x11 = 0.34 + 0.14 * sin(w1)
    let y11 = 0.34 + 0.11 * cos(w2 + 0.6)

    let x21 = 0.68 + 0.13 * cos(w3 + 1.4)
    let y21 = 0.32 + 0.12 * sin(w1 + 2.1)

    let x12 = 0.32 + 0.14 * cos(w4 + 2.8)
    let y12 = 0.68 + 0.11 * sin(w3 + 0.9)

    let x22 = 0.68 + 0.14 * sin(w2 + 3.7)
    let y22 = 0.67 + 0.12 * cos(w4 + 1.8)

    let ly1 = 0.34 + 0.08 * sin(w2 + 0.4)
    let ry1 = 0.33 + 0.08 * cos(w1 + 1.9)
    let ly2 = 0.67 + 0.08 * cos(w3 + 2.5)
    let ry2 = 0.66 + 0.08 * sin(w4 + 0.7)

    return [
      SIMD2(0.0, 0.0), SIMD2(0.33, 0.0), SIMD2(0.67, 0.0), SIMD2(1.0, 0.0),
      SIMD2(0.0, f(ly1)), SIMD2(f(x11), f(y11)), SIMD2(f(x21), f(y21)), SIMD2(1.0, f(ry1)),
      SIMD2(0.0, f(ly2)), SIMD2(f(x12), f(y12)), SIMD2(f(x22), f(y22)), SIMD2(1.0, f(ry2)),
      SIMD2(0.0, 1.0), SIMD2(0.34, 1.0), SIMD2(0.67, 1.0), SIMD2(1.0, 1.0),
    ]
  }

  /// 16 个顶点的丝绸曲面配色映射（与 ClashSurf Mac 端保持同源色相纯度与柔雾明暗曲线）。
  nonisolated static func meshColors(
    primary p: NSColor,
    secondary s: NSColor,
    dark: Bool
  ) -> [Color] {
    if dark {
      let dp = p.cappedBrightness(0.48).cappedSaturation(0.68)
      let ds = s.cappedBrightness(0.52).cappedSaturation(0.64)
      let mistTop = dp.cappedSaturation(0.26).mixed(with: NSColor(hex: 0x10131A), amount: 0.88)
      let mistMid = ds.cappedSaturation(0.30).mixed(with: NSColor(hex: 0x151A24), amount: 0.82)
      let pSoft = dp.mixed(with: NSColor(hex: 0x111520), amount: 0.44)
      let pRich = dp.mixed(with: NSColor(hex: 0x0C1018), amount: 0.24)
      let sSoft = ds.mixed(with: NSColor(hex: 0x141824), amount: 0.48)
      let sRich = ds.mixed(with: NSColor(hex: 0x0E121B), amount: 0.28)
      return [
        Color(nsColor: mistTop), Color(nsColor: mistTop), Color(nsColor: sSoft),
        Color(nsColor: mistTop),
        Color(nsColor: mistMid), Color(nsColor: sSoft), Color(nsColor: pRich),
        Color(nsColor: mistMid),
        Color(nsColor: pSoft), Color(nsColor: mistMid), Color(nsColor: pRich),
        Color(nsColor: sRich),
        Color(nsColor: sRich), Color(nsColor: pSoft), Color(nsColor: sSoft),
        Color(nsColor: mistTop),
      ]
    }

    let mp = p.cappedSaturation(0.58)
    let ms = s.cappedSaturation(0.52)
    let mistTop = mp.cappedSaturation(0.22).mixed(with: NSColor(hex: 0xECEFF5), amount: 0.82)
    let mistMid = ms.cappedSaturation(0.26).mixed(with: NSColor(hex: 0xE2E6EE), amount: 0.72)
    let pSoft = mp.mixed(with: NSColor(hex: 0xE6EAF2), amount: 0.52)
    let pRich = mp.mixed(with: NSColor(hex: 0xDDE3EE), amount: 0.38)
    let sSoft = ms.mixed(with: NSColor(hex: 0xEAEFF6), amount: 0.56)
    let sRich = ms.mixed(with: NSColor(hex: 0xE0E6F0), amount: 0.42)
    return [
      Color(nsColor: mistTop), Color(nsColor: mistTop), Color(nsColor: sSoft),
      Color(nsColor: mistTop),
      Color(nsColor: mistMid), Color(nsColor: sSoft), Color(nsColor: pRich),
      Color(nsColor: mistMid),
      Color(nsColor: pSoft), Color(nsColor: mistMid), Color(nsColor: pRich), Color(nsColor: sRich),
      Color(nsColor: sRich), Color(nsColor: pSoft), Color(nsColor: sSoft), Color(nsColor: mistMid),
    ]
  }
}

// MARK: - 四档卡片 / 主浮卡材质表面（纯色 / 渐变 / 亚克力 / 液态玻璃）

extension View {
  /// 为卡片与容器施加当前所选四档材质（流光背景未开启时严格保持原生纯色实底外观）。
  /// 在液态玻璃模式下，macOS 26+ 使用原生 `.glassEffect` 纯液态玻璃折射，参考 iOS 端实现。
  func subStoreThemedSurface<S: InsettableShape>(
    in shape: S,
    solidFill: Color = SubStorePalette.solidCard,
    isMainSheet: Bool = false,
    allowsNativeGlass: Bool = true,
    interactive: Bool = false
  ) -> some View {
    modifier(
      SubStoreThemedSurfaceModifier(
        shape: shape,
        solidFill: solidFill,
        isMainSheet: isMainSheet,
        allowsNativeGlass: allowsNativeGlass,
        interactive: interactive
      )
    )
  }

  /// 为弹窗 / Sheet 容器施加自适应背景：
  /// - 默认纯色模式下维持原始 `fallbackColor`；
  /// - 液态玻璃模式下铺设柔和流光底层与纯液态玻璃通透容器，保持全端风格统一。
  func subStoreModalGlassBackground(
    fallbackColor: Color = SubStorePalette.solidCard,
    cornerRadius: CGFloat = 0
  ) -> some View {
    modifier(
      SubStoreModalGlassBackgroundModifier(
        fallbackColor: fallbackColor,
        cornerRadius: cornerRadius
      )
    )
  }
}

private struct SubStoreModalGlassBackgroundModifier: ViewModifier {
  let fallbackColor: Color
  let cornerRadius: CGFloat

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isThemed: Bool {
    (preferences?.backdropMode ?? SubStoreThemeRuntime.snapshot.backdrop).isThemed
  }

  private var isLiquidGlass: Bool {
    guard isThemed, !reduceTransparency else { return false }
    return (preferences?.cardMaterial ?? SubStoreThemeRuntime.snapshot.material) == .liquidGlass
  }

  func body(content: Content) -> some View {
    let dark = colorScheme == .dark
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    // 保持单一 content 结构身份，避免切换画布背景或液态玻璃材质时重建弹窗内部的 @State。
    content
      .background {
        if !isThemed {
          fallbackColor
        } else if isLiquidGlass {
          if #available(macOS 26.0, *) {
            let baseGlass = Glass.regular.tint(
              dark ? Color.black.opacity(0.14) : Color.white.opacity(0.16)
            )
            ZStack {
              SubStorePageBackdrop(fallbackColor: fallbackColor)
              Color.clear.glassEffect(baseGlass, in: shape)
            }
          } else {
            ZStack {
              SubStorePageBackdrop(fallbackColor: fallbackColor)
              shape.fill(.ultraThinMaterial)
              shape.fill(dark ? Color.black.opacity(0.14) : Color.white.opacity(0.24))
            }
          }
        } else {
          SubStorePageBackdrop(fallbackColor: fallbackColor)
        }
      }
  }
}

private struct SubStoreThemedSurfaceModifier<S: InsettableShape>: ViewModifier {
  let shape: S
  let solidFill: Color
  let isMainSheet: Bool
  let allowsNativeGlass: Bool
  let interactive: Bool

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isThemed: Bool {
    (preferences?.backdropMode ?? SubStoreThemeRuntime.snapshot.backdrop).isThemed
  }

  private var activePalette: SubStoreThemePalette {
    preferences?.themePalette ?? SubStoreThemeRuntime.snapshot.palette
  }

  private var effectiveMaterial: SubStoreCardMaterial {
    guard isThemed else { return .solid }
    if reduceTransparency { return .solid }
    return preferences?.cardMaterial ?? SubStoreThemeRuntime.snapshot.material
  }

  private var accentColor: Color {
    SubStorePalette.controlColor(for: colorScheme, palette: activePalette)
  }

  func body(content: Content) -> some View {
    let dark = colorScheme == .dark
    // 严格保持单一 content 结构身份，所有材质与主题条件分支均下沉至 background/overlay，
    // 彻底杜绝切换默认外观、主题色、画布背景或四档卡片材质时销毁重建内部视图（如设置页跳回通用）。
    content
      .background {
        surfaceBackground(dark: dark)
      }
      .overlay {
        surfaceOverlay(dark: dark)
      }
  }

  @ViewBuilder
  private func surfaceBackground(dark: Bool) -> some View {
    if !isThemed {
      shape.fill(solidFill)
    } else {
      switch effectiveMaterial {
      case .solid:
        shape.fill(
          dark
            ? Color(hex: isMainSheet ? 0x16171C : 0x212126, opacity: 0.94)
            : Color(hex: 0xFFFFFF, opacity: 0.94)
        )

      case .gradient:
        ZStack {
          shape.fill(
            dark
              ? Color(hex: isMainSheet ? 0x161820 : 0x22232B, opacity: 0.88)
              : Color(hex: 0xFFFFFF, opacity: 0.88)
          )
          shape.fill(
            LinearGradient(
              colors: [
                accentColor.opacity(dark ? 0.16 : 0.11),
                accentColor.opacity(dark ? 0.04 : 0.03),
                Color.clear,
              ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
        }

      case .acrylic:
        ZStack {
          shape.fill(.ultraThinMaterial)
          shape.fill(
            dark
              ? Color(
                hex: isMainSheet ? 0x13161E : 0x1E2028,
                opacity: isMainSheet ? 0.56 : 0.52
              )
              : Color(hex: 0xFFFFFF, opacity: isMainSheet ? 0.62 : 0.66)
          )
          shape.fill(accentColor.opacity(dark ? 0.05 : 0.035))
        }

      case .liquidGlass:
        if isMainSheet {
          // 主浮卡在纯液态玻璃模式下保持极高通透度，让底层 4×4 丝绸流光直接穿透托起内部纯液态玻璃卡片。
          shape.fill(
            LinearGradient(
              colors: dark
                ? [
                  Color.black.opacity(0.16),
                  Color.black.opacity(0.08),
                ]
                : [
                  Color.white.opacity(0.26),
                  Color.white.opacity(0.12),
                ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
        } else if allowsNativeGlass, #available(macOS 26.0, *) {
          let baseGlass = Glass.regular.tint(
            dark ? Color.black.opacity(0.14) : Color.white.opacity(0.18)
          )
          let glass = interactive ? baseGlass.interactive() : baseGlass
          Color.clear.glassEffect(glass, in: shape)
        } else {
          // macOS 15 高通透镜面玻璃回退（对齐 iOS 18–25 做法：极清透折射 + 对角光泽高光）
          ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(
              LinearGradient(
                colors: dark
                  ? [
                    Color.white.opacity(0.14),
                    Color.white.opacity(0.03),
                    accentColor.opacity(0.08),
                  ]
                  : [
                    Color.white.opacity(0.56),
                    Color.white.opacity(0.16),
                    accentColor.opacity(0.08),
                  ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              )
            )
          }
        }
      }
    }
  }

  @ViewBuilder
  private func surfaceOverlay(dark: Bool) -> some View {
    if !isThemed {
      shape.strokeBorder(
        isMainSheet ? SubStorePalette.lineSubtle : SubStorePalette.line,
        lineWidth: SubStoreMetrics.Size.hairline
      )
      .allowsHitTesting(false)
    } else {
      switch effectiveMaterial {
      case .solid:
        shape.strokeBorder(
          accentColor.opacity(dark ? 0.22 : 0.16),
          lineWidth: SubStoreMetrics.Size.hairline
        )
        .allowsHitTesting(false)

      case .gradient:
        shape.strokeBorder(
          accentColor.opacity(dark ? 0.24 : 0.20),
          lineWidth: SubStoreMetrics.Size.hairline
        )
        .allowsHitTesting(false)

      case .acrylic:
        shape.strokeBorder(
          dark ? Color.white.opacity(0.14) : Color.black.opacity(0.09),
          lineWidth: 0.75
        )
        .allowsHitTesting(false)

      case .liquidGlass:
        liquidGlassSpecularBorder(dark: dark)
      }
    }
  }

  private func liquidGlassSpecularBorder(dark: Bool) -> some View {
    shape
      .strokeBorder(
        LinearGradient(
          colors: dark
            ? [
              Color.white.opacity(0.36),
              accentColor.opacity(0.24),
              Color.white.opacity(0.08),
            ]
            : [
              Color.white.opacity(0.95),
              accentColor.opacity(0.24),
              Color.white.opacity(0.35),
            ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        ),
        lineWidth: 0.85
      )
      .allowsHitTesting(false)
  }
}
