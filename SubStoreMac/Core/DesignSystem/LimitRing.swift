import SwiftUI

// MARK: - 配额三档色阶判定

/// 流量配额与延迟阈值三档等级：
/// - `.ok`：`< 70%` 蓝色 (`SubStorePalette.limitOk`)
/// - `.warn`：`70% – 89%` 琥珀 (`SubStorePalette.limitWarn`)
/// - `.bad`：`>= 90%` 红色 (`SubStorePalette.limitBad`)
nonisolated enum QuotaLevel: Equatable, Sendable {
  case ok
  case warn
  case bad

  static let warnThresholdPercent = 70
  static let badThresholdPercent = 90

  /// 按整数百分比判定三档色阶（`<70` -> `.ok`，`70...89` -> `.warn`，`>=90` -> `.bad`）。
  static func level(forPercent percent: Int) -> QuotaLevel {
    if percent >= badThresholdPercent { return .bad }
    if percent >= warnThresholdPercent { return .warn }
    return .ok
  }

  /// 按 `0...1` 使用比例判定三档色阶（自动防御 `NaN` 与负值）。
  static func level(forFraction fraction: Double) -> QuotaLevel {
    guard fraction.isFinite else { return .ok }
    let clamped = max(0, fraction)
    let percent = Int((clamped * 100).rounded(.down))
    return level(forPercent: percent)
  }

  /// 环形与进度条图形填充色。
  var strokeColor: Color {
    switch self {
    case .ok: SubStorePalette.limitOk
    case .warn: SubStorePalette.limitWarn
    case .bad: SubStorePalette.limitBad
    }
  }

  /// 配套文字色（在浅/深色下保持高可读对比度）。
  var textColor: Color {
    switch self {
    case .ok: SubStorePalette.ink2
    case .warn: SubStorePalette.warning
    case .bad: SubStorePalette.danger
    }
  }
}

// MARK: - 通用顺时针进度环

/// 从顶部顺时针填充的轻量进度环。
struct SubStoreProgressRing: View {
  let share: Double
  let color: Color
  var size: CGFloat = 18
  var lineWidth: CGFloat?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let clamped = share.isFinite ? min(max(share, 0), 1) : 0
    let stroke = lineWidth ?? max(2, size / 7)
    ZStack {
      Circle()
        .stroke(SubStorePalette.ringTrack, lineWidth: stroke)
      Circle()
        .trim(from: 0, to: clamped)
        .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .animation(
          reduceMotion ? nil : .easeOut(duration: SubStoreMetrics.Motion.progressDuration),
          value: clamped
        )
    }
    .padding(stroke / 2)
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// MARK: - LimitRing (三档配额环)

/// 订阅流量配额环：`<70%` 蓝、`70–89%` 琥珀、`>=90%` 红，可选附带等宽百分比读数。
struct LimitRing: View {
  let fraction: Double
  let level: QuotaLevel
  var size: CGFloat = 20
  var lineWidth: CGFloat?
  var showsPercentage = false

  init(
    percent: Int,
    level: QuotaLevel? = nil,
    size: CGFloat = 20,
    lineWidth: CGFloat? = nil,
    showsPercentage: Bool = false
  ) {
    let clampedPercent = min(max(percent, 0), 100)
    self.fraction = Double(clampedPercent) / 100
    self.level = level ?? QuotaLevel.level(forPercent: percent)
    self.size = size
    self.lineWidth = lineWidth
    self.showsPercentage = showsPercentage
  }

  init(
    fraction: Double,
    level: QuotaLevel? = nil,
    size: CGFloat = 20,
    lineWidth: CGFloat? = nil,
    showsPercentage: Bool = false
  ) {
    let safeFraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
    self.fraction = safeFraction
    self.level = level ?? QuotaLevel.level(forFraction: fraction)
    self.size = size
    self.lineWidth = lineWidth
    self.showsPercentage = showsPercentage
  }

  init(
    flow: SubscriptionFlow,
    size: CGFloat = 20,
    lineWidth: CGFloat? = nil,
    showsPercentage: Bool = false
  ) {
    self.init(
      fraction: flow.fractionUsed ?? 0,
      size: size,
      lineWidth: lineWidth,
      showsPercentage: showsPercentage
    )
  }

  private var displayPercent: Int {
    Int((fraction * 100).rounded())
  }

  var body: some View {
    HStack(spacing: 6) {
      SubStoreProgressRing(
        share: fraction,
        color: level.strokeColor,
        size: size,
        lineWidth: lineWidth
      )
      if showsPercentage {
        Text(verbatim: "\(displayPercent)%")
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(level.textColor)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.tr("流量配额"))
    .accessibilityValue(L10n.tr("已使用 %lld%%", displayPercent))
  }
}

// MARK: - QuotaProgressBar (极细三档线性配额条)

/// 订阅流量三档线性配额条：支持极细进度轨 + 可选已用/总量/剩余天数等宽数字摘要。
struct QuotaProgressBar: View {
  let fraction: Double
  let level: QuotaLevel
  var leadingText: String?
  var trailingText: String?
  var height: CGFloat = 4

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    fraction: Double,
    level: QuotaLevel? = nil,
    leadingText: String? = nil,
    trailingText: String? = nil,
    height: CGFloat = 4
  ) {
    self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
    self.level = level ?? QuotaLevel.level(forFraction: fraction)
    self.leadingText = leadingText
    self.trailingText = trailingText
    self.height = height
  }

  init(flow: SubscriptionFlow, height: CGFloat = 4) {
    let used = SubStoreByteFormatter.string(fromByteCount: flow.usage.upload + flow.usage.download)
    let total = SubStoreByteFormatter.string(fromByteCount: flow.total)
    let trailing: String? =
      if let days = flow.remainingDays {
        L10n.tr("剩余 %lld 天", days)
      } else {
        flow.planName
      }
    self.init(
      fraction: flow.fractionUsed ?? 0,
      leadingText: "\(used) / \(total)",
      trailingText: trailing,
      height: height
    )
  }

  private var displayPercent: Int {
    Int((fraction * 100).rounded())
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      GeometryReader { proxy in
        let track = Capsule()
        ZStack(alignment: .leading) {
          track.fill(SubStorePalette.ringTrack)
          track
            .fill(level.strokeColor)
            .frame(width: max(0, proxy.size.width * fraction))
            .animation(
              reduceMotion ? nil : .easeOut(duration: SubStoreMetrics.Motion.progressDuration),
              value: fraction
            )
        }
      }
      .frame(height: height)

      if leadingText != nil || trailingText != nil {
        HStack(spacing: 8) {
          if let leadingText {
            Text(verbatim: leadingText)
              .foregroundStyle(SubStorePalette.ink3)
          }
          Spacer(minLength: 4)
          if let trailingText {
            Text(verbatim: trailingText)
              .foregroundStyle(level == .ok ? SubStorePalette.ink3 : level.textColor)
          }
        }
        .font(SubStoreTypography.facts)
        .monospacedDigit()
        .lineLimit(1)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.tr("流量进度"))
    .accessibilityValue(accessibilitySummary)
  }

  private var accessibilitySummary: String {
    var parts = [L10n.tr("已使用 %lld%%", displayPercent)]
    if let leadingText { parts.append(leadingText) }
    if let trailingText { parts.append(trailingText) }
    return parts.joined(separator: L10n.tr("，"))
  }
}
