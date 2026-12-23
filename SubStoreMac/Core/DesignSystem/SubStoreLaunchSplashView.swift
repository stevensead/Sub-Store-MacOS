import SwiftUI

/// Sub-Store macOS 冷启动品牌动画页（方案 B · 几何变形 Morphing）：
/// - 基于原生四叶交叉回环链路与中心 `< >` 代码符号，以 60fps `TimelineView` 驱动弹性聚拢旋转 90°→180° 与舒展涟漪；
/// - 当本机已保存后端时，冷启动与首次探测期间全程展示此页，彻底消除菊花 loading 与闪现添加后端页的问题；
/// - 完整适配 macOS 亮/暗外观与系统「减弱动态效果」（`accessibilityReduceMotion`）。
struct SubStoreLaunchSplashView: View {
  var backendName: String?

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isWindowVisible = false
  @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

  static let cycleDuration: TimeInterval = 3.4

  nonisolated static func shouldAnimate(
    controlActiveState: ControlActiveState,
    isWindowVisible: Bool,
    reduceMotion: Bool,
    isLowPowerMode: Bool
  ) -> Bool {
    controlActiveState == .key
      && isWindowVisible
      && !reduceMotion
      && !isLowPowerMode
  }

  private var shouldAnimate: Bool {
    Self.shouldAnimate(
      controlActiveState: controlActiveState,
      isWindowVisible: isWindowVisible,
      reduceMotion: reduceMotion,
      isLowPowerMode: isLowPowerMode
    )
  }

  private var showsCustomBrandIcon: Bool {
    guard let preferences, preferences.brandFollowsIcon else { return false }
    return preferences.selectedAppIcon != .original
      || (preferences.dockIconFollowsTheme && preferences.themePalette != .system)
  }

  var body: some View {
    ZStack {
      SubStorePageBackdrop(fallbackColor: SubStorePalette.solidDesk)

      MacWindowDragRegion()
        .ignoresSafeArea()

      TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !shouldAnimate)) { timeline in
        let phase = Self.animationPhase(for: timeline.date, reduceMotion: reduceMotion)
        let morph = Self.morphProgress(at: phase)
        let rotationDegrees = Self.rotationAngle(at: phase)
        let ripple = Self.rippleMetrics(at: phase)
        let auraScale = reduceMotion ? 1.0 : 0.94 + 0.12 * (0.5 + 0.5 * sin(phase * .pi * 2))

        ZStack {
          // 柔和径向青绿环境呼吸光晕
          Circle()
            .fill(
              RadialGradient(
                colors: [
                  Color(hex: 0x7EE8FF, opacity: colorScheme == .dark ? 0.14 : 0.16),
                  Color(hex: 0x8CF5C0, opacity: colorScheme == .dark ? 0.05 : 0.07),
                  Color.clear,
                ],
                center: .center,
                startRadius: 10,
                endRadius: 155
              )
            )
            .frame(width: 310, height: 310)
            .scaleEffect(auraScale)
            .allowsHitTesting(false)

          VStack(spacing: 18) {
            ZStack {
              // 每次舒展回位时泛出的轻柔光环涟漪
              if !reduceMotion && ripple.opacity > 0.005 {
                Circle()
                  .stroke(brandGradient, lineWidth: 1.5)
                  .frame(width: 82, height: 82)
                  .scaleEffect(ripple.scale)
                  .opacity(ripple.opacity)
              }

              if showsCustomBrandIcon {
                SubStoreBrandIconView(
                  size: 96,
                  cornerRadius: 23,
                  respectsBrandFollowSetting: true,
                  showsBorder: true
                )
                .shadow(
                  color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14),
                  radius: 14,
                  y: 6
                )
                .scaleEffect(reduceMotion ? 1.0 : 1.0 - 0.04 * morph)
              } else {
                // 四叶交叉回环链路：弹性聚拢旋转 90° 变形为紧凑几何核，再舒展复原至 180°
                ZStack {
                  ForEach(0..<4, id: \.self) { index in
                    SubStoreLogoPetalShape(index: index)
                      .stroke(
                        brandGradient,
                        style: StrokeStyle(lineWidth: 11.5, lineCap: .round, lineJoin: .round)
                      )
                      .offset(Self.petalOffset(index: index, morph: morph))
                  }
                }
                .frame(width: 116, height: 116)
                .scaleEffect(1.0 - 0.16 * morph)
                .rotationEffect(.degrees(rotationDegrees))

                // 中心对称 `< >` 代码符号：随外环聚拢轻微呼吸缩放
                SubStoreLogoBracketsShape()
                  .fill(bracketColor)
                  .frame(width: 116, height: 116)
                  .scaleEffect(1.0 - 0.22 * morph)
                  .opacity(1.0 - 0.26 * morph)
              }
            }
            .frame(width: 132, height: 132)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
              Text("Sub-Store")
                .font(SubStoreTypography.scaled(20, .semibold, relativeTo: .title3))
                .foregroundStyle(SubStorePalette.ink)

              HStack(spacing: 6) {
                Circle()
                  .fill(Color(hex: 0x7AF3D4))
                  .frame(width: 6, height: 6)
                  .opacity(reduceMotion ? 0.9 : 0.45 + 0.55 * (0.5 + 0.5 * sin(phase * .pi * 4)))

                Text(verbatim: statusText)
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink3)
              }
            }
          }
          .allowsHitTesting(false)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onWindowVisibilityChange { visible in
      isWindowVisible = visible
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
      isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(statusText)
    .accessibilityIdentifier("冷启动品牌动画页")
  }

  var statusText: String {
    Self.formattedStatusText(backendName: backendName)
  }

  nonisolated static func formattedStatusText(backendName: String?) -> String {
    if let trimmed = backendName?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
    {
      return L10n.tr("正在连接 %@…", trimmed)
    }
    return L10n.tr("正在启动…")
  }

  private var brandGradient: LinearGradient {
    LinearGradient(
      colors: [
        Color(hex: 0x7EE8FF),
        Color(hex: 0x7AF3D4),
        Color(hex: 0x96F5B8),
      ],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
  }

  private var bracketColor: Color {
    colorScheme == .dark ? Color(hex: 0xF4F6F8) : Color(hex: 0x1F242B)
  }

  // MARK: - 方案 B 几何变形曲线（3.4s 周期）

  nonisolated static func animationPhase(for date: Date, reduceMotion: Bool) -> Double {
    guard !reduceMotion else { return 0 }
    let seconds = date.timeIntervalSinceReferenceDate
    let remainder = seconds.truncatingRemainder(dividingBy: cycleDuration)
    let normalized = remainder < 0 ? remainder + cycleDuration : remainder
    return normalized / cycleDuration
  }

  /// 0 = 标准四叶结，1 = 向内聚拢的紧凑变形核。
  nonisolated static func morphProgress(at phase: Double) -> Double {
    switch phase {
    case ..<0.16:
      return 0
    case 0.16..<0.42:
      return smoothEaseInOut((phase - 0.16) / 0.26)
    case 0.42..<0.56:
      return 1
    case 0.56..<0.84:
      return 1 - smoothEaseInOut((phase - 0.56) / 0.28)
    default:
      return 0
    }
  }

  /// 两段对称 90° 旋转（0° -> 90° -> 180°），每周期无跳变无缝衔接。
  nonisolated static func rotationAngle(at phase: Double) -> Double {
    switch phase {
    case ..<0.16:
      return 0
    case 0.16..<0.42:
      return 90 * smoothEaseInOut((phase - 0.16) / 0.26)
    case 0.42..<0.56:
      return 90
    case 0.56..<0.84:
      return 90 + 90 * smoothEaseInOut((phase - 0.56) / 0.28)
    default:
      return 180
    }
  }

  /// 舒展回位阶段（0.74...1.0）泛出的柔和光环涟漪。
  nonisolated static func rippleMetrics(at phase: Double) -> (scale: CGFloat, opacity: Double) {
    guard phase >= 0.74 else { return (0.78, 0) }
    let t = (phase - 0.74) / 0.26
    let eased = 1 - pow(1 - t, 2.2)
    let scale = CGFloat(0.78 + 0.66 * eased)
    let opacity: Double =
      t < 0.22
      ? (t / 0.22) * 0.42
      : (1 - (t - 0.22) / 0.78) * 0.42
    return (scale, max(0, opacity))
  }

  nonisolated static func petalOffset(index: Int, morph: Double) -> CGSize {
    let shift = CGFloat(5.8 * morph)
    switch index {
    case 0: return CGSize(width: shift, height: shift)
    case 1: return CGSize(width: -shift, height: shift)
    case 2: return CGSize(width: -shift, height: -shift)
    default: return CGSize(width: shift, height: -shift)
    }
  }

  private nonisolated static func smoothEaseInOut(_ t: Double) -> Double {
    let clamped = min(max(t, 0), 1)
    return clamped < 0.5
      ? 4 * clamped * clamped * clamped
      : 1 - pow(-2 * clamped + 2, 3) / 2
  }
}

// MARK: - Sub-Store 原生品牌矢量路径

/// 四叶交叉回环链路的单瓣路径（按 120×120 标准坐标系等比缩放）。
nonisolated struct SubStoreLogoPetalShape: Shape {
  let index: Int

  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 120
    let origin = CGPoint(
      x: rect.midX - 60 * scale,
      y: rect.midY - 60 * scale
    )

    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    var path = Path()
    // 基准花瓣（左上象限），其余 3 瓣绕中心旋转 90° / 180° / 270°
    path.move(to: pt(55, 43))
    path.addLine(to: pt(36, 24))
    path.addArc(
      center: pt(25.5, 34.5),
      radius: 14.85 * scale,
      startAngle: .degrees(-45),
      endAngle: .degrees(135),
      clockwise: true
    )
    path.addLine(to: pt(25, 55))

    let angle = Angle.degrees(Double(index) * 90)
    let center = CGPoint(x: rect.midX, y: rect.midY)
    var transform = CGAffineTransform.identity
    transform = transform.translatedBy(x: center.x, y: center.y)
    transform = transform.rotated(by: CGFloat(angle.radians))
    transform = transform.translatedBy(x: -center.x, y: -center.y)
    return path.applying(transform)
  }
}

/// 中心对称 `< >` 代码尖括号路径（按 120×120 标准坐标系等比缩放）。
nonisolated struct SubStoreLogoBracketsShape: Shape {
  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 120
    let origin = CGPoint(
      x: rect.midX - 60 * scale,
      y: rect.midY - 60 * scale
    )

    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    var path = Path()
    // 左尖括号 `<`
    path.move(to: pt(51, 48))
    path.addLine(to: pt(38, 60))
    path.addLine(to: pt(51, 72))
    path.addLine(to: pt(56, 67))
    path.addLine(to: pt(48.5, 60))
    path.addLine(to: pt(56, 53))
    path.closeSubpath()

    // 右尖括号 `>`
    path.move(to: pt(69, 48))
    path.addLine(to: pt(82, 60))
    path.addLine(to: pt(69, 72))
    path.addLine(to: pt(64, 67))
    path.addLine(to: pt(71.5, 60))
    path.addLine(to: pt(64, 53))
    path.closeSubpath()

    return path
  }
}
