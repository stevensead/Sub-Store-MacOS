import SwiftUI

/// 桌面端订阅与组合订阅卡片行：
/// - 复用 `ObservedByKey<String, FlowState>` 细粒度流量缓存，单条流量回流仅重绘对应卡片；
/// - 支持全卡流量进度背景（`SubscriptionFlowProgressBackground`）与 `LimitRing` 配额环；
/// - 鼠标悬停（Hover）时平滑显现快捷操作按钮（导出 / 节点对比 / 复制通用链接）。
struct SubscriptionRowView: View {
  let displayTitle: String
  let rawName: String
  let tags: [String]
  let iconURL: String?
  let isIconColor: Bool
  let iconFit: ImageFitMode
  let fallbackSystemImage: String
  let kindBadge: String
  let fallbackCaption: String
  let flowKey: String?
  let flowStates: ObservedByKey<String, FlowState>
  let isPreviewing: Bool
  let showsQuotaRing: Bool
  let showsQuotaText: Bool
  let usesProgressBackground: Bool
  let onExport: () -> Void
  let onPreview: () -> Void
  let onCopyLink: () -> Void

  @State private var isHovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    subscription: Subscription,
    flowStates: ObservedByKey<String, FlowState>,
    isPreviewing: Bool,
    showsQuotaRing: Bool,
    showsQuotaText: Bool = true,
    usesProgressBackground: Bool = false,
    showsCustomIcon: Bool = true,
    defaultIconColor: Bool = true,
    defaultIconFit: ImageFitMode = .contain,
    onExport: @escaping () -> Void = {},
    onPreview: @escaping () -> Void = {},
    onCopyLink: @escaping () -> Void = {}
  ) {
    let trimmedDisplay = subscription.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.displayTitle =
      (trimmedDisplay?.isEmpty == false ? trimmedDisplay : nil) ?? subscription.name
    self.rawName = subscription.name
    self.tags = subscription.tag ?? []
    self.iconURL = showsCustomIcon ? subscription.icon : nil
    self.isIconColor = subscription.isIconColor ?? defaultIconColor
    self.iconFit = subscription.iconFit ?? defaultIconFit
    self.fallbackSystemImage = subscription.source == .remote ? "link" : "doc.plaintext"
    self.kindBadge = subscription.source == .remote ? "远程" : "本地"
    let trimmedRemark = subscription.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let trimmedRemark, !trimmedRemark.isEmpty {
      self.fallbackCaption = trimmedRemark
    } else if subscription.source == .local {
      self.fallbackCaption = "本地订阅"
    } else {
      self.fallbackCaption = subscription.name
    }
    self.flowKey = subscription.source == .remote ? subscription.name : nil
    self.flowStates = flowStates
    self.isPreviewing = isPreviewing
    self.showsQuotaRing = showsQuotaRing
    self.showsQuotaText = showsQuotaText
    self.usesProgressBackground = usesProgressBackground
    self.onExport = onExport
    self.onPreview = onPreview
    self.onCopyLink = onCopyLink
  }

  init(
    collection: Collection,
    flowStates: ObservedByKey<String, FlowState>,
    isPreviewing: Bool,
    showsQuotaRing: Bool,
    showsQuotaText: Bool = true,
    usesProgressBackground: Bool = false,
    showsCustomIcon: Bool = true,
    defaultIconColor: Bool = true,
    defaultIconFit: ImageFitMode = .contain,
    onExport: @escaping () -> Void = {},
    onPreview: @escaping () -> Void = {},
    onCopyLink: @escaping () -> Void = {}
  ) {
    let trimmedDisplay = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.displayTitle = (trimmedDisplay?.isEmpty == false ? trimmedDisplay : nil) ?? collection.name
    self.rawName = collection.name
    self.tags = collection.tag ?? []
    self.iconURL = showsCustomIcon ? collection.icon : nil
    self.isIconColor = collection.isIconColor ?? defaultIconColor
    self.iconFit = collection.iconFit ?? defaultIconFit
    self.fallbackSystemImage = "square.stack.3d.up"
    self.kindBadge = "组合 · \(collection.subscriptions.count)"
    let trimmedRemark = collection.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.fallbackCaption =
      (trimmedRemark?.isEmpty == false ? trimmedRemark : nil)
      ?? "\(collection.subscriptions.count) 条关联订阅"
    self.flowKey = collection.firstSubFlow != false ? collection.subscriptions.first : nil
    self.flowStates = flowStates
    self.isPreviewing = isPreviewing
    self.showsQuotaRing = showsQuotaRing
    self.showsQuotaText = showsQuotaText
    self.usesProgressBackground = usesProgressBackground
    self.onExport = onExport
    self.onPreview = onPreview
    self.onCopyLink = onCopyLink
  }

  private var visibleTags: [String] {
    Array(tags.prefix(3))
  }

  private var overflowTagCount: Int {
    max(0, tags.count - 3)
  }

  var body: some View {
    let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    HStack(alignment: .center, spacing: SubStoreMetrics.Spacing.rowIconGap) {
      ResourceIconView(
        urlString: iconURL,
        name: displayTitle,
        isIconColor: isIconColor,
        iconFit: iconFit,
        fallbackSystemImage: fallbackSystemImage,
        size: 38,
        cornerRadius: 10
      )

      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .center, spacing: 6) {
          Text(verbatim: displayTitle)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          if displayTitle != rawName {
            Text(verbatim: rawName)
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
          }

          KindTag(verbatim: kindBadge)

          ForEach(visibleTags, id: \.self) { tag in
            StatusPill(Text(verbatim: tag), tone: .neutral, outline: true)
          }
          if overflowTagCount > 0 {
            KindTag(verbatim: "+\(overflowTagCount)")
          }
        }

        SubscriptionFlowCaption(
          key: showsQuotaText ? flowKey : nil,
          flowStates: flowStates,
          fallbackText: fallbackCaption,
          showsFailureNotice: usesProgressBackground
        )
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      trailingAccessory
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
    .background {
      if usesProgressBackground {
        SubscriptionFlowProgressBackground(
          key: flowKey,
          flowStates: flowStates,
          isHovered: isHovered
        )
      } else {
        ZStack(alignment: .bottom) {
          isHovered ? SubStorePalette.raised : SubStorePalette.card
          if showsQuotaText, let flowKey {
            SubscriptionFlowBottomRibbon(key: flowKey, flowStates: flowStates)
          }
        }
      }
    }
    .clipShape(cardShape)
    .overlay {
      cardShape.strokeBorder(
        isHovered ? SubStorePalette.lineStrong : SubStorePalette.lineSubtle,
        lineWidth: SubStoreMetrics.Size.hairline
      )
    }
    .shadow(
      color: isHovered ? SubStorePalette.raiseContactShadow : .clear,
      radius: isHovered ? 3 : 0,
      y: isHovered ? 1 : 0
    )
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 4)
    .contentShape(Rectangle())
    .onHover { hovering in
      if reduceMotion {
        isHovered = hovering
      } else {
        withAnimation(.easeOut(duration: 0.14)) {
          isHovered = hovering
        }
      }
    }
  }

  @ViewBuilder
  private var trailingAccessory: some View {
    HStack(spacing: 8) {
      if isHovered && !isPreviewing {
        hoverQuickActions
          .transition(.opacity.combined(with: .scale(scale: 0.96)))
      }

      if isPreviewing {
        ProgressView()
          .controlSize(.small)
          .tint(SubStorePalette.control)
          .frame(width: 24, height: 24)
      } else if showsQuotaRing, let flowKey {
        SubscriptionFlowRingTrailing(key: flowKey, flowStates: flowStates)
      }
    }
  }

  private var hoverQuickActions: some View {
    HStack(spacing: 4) {
      Button {
        onExport()
      } label: {
        Image(systemName: "square.and.arrow.up.on.square")
          .font(SubStoreTypography.icon(12.5, .medium))
      }
      .buttonStyle(.quiet(.small))
      .help("导出 14 客户端链接")

      Button {
        onPreview()
      } label: {
        Image(systemName: "eye")
          .font(SubStoreTypography.icon(12.5, .medium))
      }
      .buttonStyle(.quiet(.small))
      .help("节点对比预览")

      Button {
        onCopyLink()
      } label: {
        Image(systemName: "doc.on.doc")
          .font(SubStoreTypography.icon(12.5, .medium))
      }
      .buttonStyle(.quiet(.small))
      .help("复制通用订阅链接")
    }
  }
}

/// 独立单 Key 观察的卡片剩余流量背景进度层：
/// - 严格按剩余流量比例 `remainingFraction = clamp(1 - fractionUsed, 0, 1)` 从左向右填充；
/// - 三档配色：正常（>30%）柔和蓝、预警（15%–30%）柔和琥珀、告急（<15%）柔和警示红；无流量/本地订阅不填充。
struct SubscriptionFlowProgressBackground: View {
  let key: String?
  let flowStates: ObservedByKey<String, FlowState>
  var isHovered = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let state = key.flatMap { flowStates[$0] }
    let remaining: Double? =
      if case .available(let flow) = state {
        flow.remainingFraction
      } else {
        nil
      }

    ZStack(alignment: .leading) {
      SubStorePalette.progressCardBase

      if let remaining, remaining > 0 {
        GeometryReader { proxy in
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Self.fillColor(forRemainingFraction: remaining))
            .frame(width: max(0, proxy.size.width * remaining), height: proxy.size.height)
            .animation(
              reduceMotion ? nil : .easeOut(duration: SubStoreMetrics.Motion.progressDuration),
              value: remaining
            )
        }
      }

      if isHovered {
        SubStorePalette.hover.opacity(0.65)
      }
    }
  }

  /// 按剩余流量比例返回三档柔和填充色（`>30%` 正常蓝、`15%–30%` 琥珀预警、`<15%` 红色告急）。
  static func fillColor(forRemainingFraction remaining: Double) -> Color {
    if remaining < 0.15 {
      return SubStorePalette.progressFillBad
    }
    if remaining <= 0.30 {
      return SubStorePalette.progressFillWarn
    }
    return SubStorePalette.progressFillOk
  }
}

/// 卡片底部 2.5pt 极细流量进度丝带（用于非背景填充模式下的精致桌面视觉提示）。
private struct SubscriptionFlowBottomRibbon: View {
  let key: String
  let flowStates: ObservedByKey<String, FlowState>

  var body: some View {
    if case .available(let flow) = flowStates[key], let fraction = flow.fractionUsed {
      let level = QuotaLevel.level(forFraction: fraction)
      GeometryReader { proxy in
        Rectangle()
          .fill(level.strokeColor.opacity(0.45))
          .frame(width: max(0, proxy.size.width * min(max(fraction, 0), 1)), height: 2.5)
      }
      .frame(height: 2.5)
    }
  }
}

/// 独立单 Key 观察的右侧三档 `LimitRing`（22pt）：`<70%` 蓝、`70–89%` 琥珀、`>=90%` 红。
private struct SubscriptionFlowRingTrailing: View {
  let key: String
  let flowStates: ObservedByKey<String, FlowState>

  var body: some View {
    if case .available(let flow) = flowStates[key], let fraction = flow.fractionUsed {
      let level = QuotaLevel.level(forFraction: fraction)
      let percent = Int((fraction * 100).rounded())
      HStack(spacing: 6) {
        LimitRing(fraction: fraction, level: level, size: 22)
        Text(verbatim: "\(percent)%")
          .font(SubStoreTypography.tag)
          .monospacedDigit()
          .foregroundStyle(level == .ok ? SubStorePalette.ink3 : level.textColor)
      }
      .fixedSize()
    }
  }
}
