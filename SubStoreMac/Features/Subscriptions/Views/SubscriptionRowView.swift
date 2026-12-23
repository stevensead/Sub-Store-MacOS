import SwiftUI

/// 桌面端订阅与组合订阅方案 A 三段式资源卡片：
/// - 顶区：32×32pt 圆角图标 + 完整释放的标题空间 + 右侧清晰来源徽章 + 标题下方 3pt 聚合副标题与最多 3 枚标签胶囊；
/// - 中区：独立单 Key 观察的紧凑流量数据带（等宽用量/百分比 + 右对齐到期日 + 内嵌 4pt 圆角水平进度条），进度底色模式时隐藏细条并仅在 `card-main` 内铺设柔和底色；无流量本地订阅以等高紧凑单行说明平稳对齐；
/// - 底区：微浅操作槽 + 由网格层 `CardFooterDensity` 离散档位驱动的单套按钮组（零 `ViewThatFits` 探测）。
struct SubscriptionRowView: View, Equatable {
  /// 纯值类型展示属性，用于 `Equatable` 阻断无关状态变更穿透重绘整屏卡片。
  nonisolated struct Props: Equatable, Sendable {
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
    let isPreviewing: Bool
    let showsQuotaRing: Bool
    let showsQuotaText: Bool
    let usesProgressBackground: Bool
    let canShare: Bool
    let isReordering: Bool
    let isDropTargeted: Bool
  }

  @Environment(\.cardFooterDensity) private var footerDensity

  let props: Props
  let flowStates: ObservedByKey<String, FlowState>
  let onEdit: () -> Void
  let onExport: () -> Void
  let onPreview: () -> Void
  let onShare: () -> Void
  let onClone: () -> Void
  let onCopyLink: () -> Void

  nonisolated static func == (lhs: SubscriptionRowView, rhs: SubscriptionRowView) -> Bool {
    lhs.props == rhs.props && lhs.flowStates === rhs.flowStates
  }

  var displayTitle: String { props.displayTitle }
  var rawName: String { props.rawName }
  var tags: [String] { props.tags }
  var iconURL: String? { props.iconURL }
  var isIconColor: Bool { props.isIconColor }
  var iconFit: ImageFitMode { props.iconFit }
  var fallbackSystemImage: String { props.fallbackSystemImage }
  var kindBadge: String { props.kindBadge }
  var fallbackCaption: String { props.fallbackCaption }
  var flowKey: String? { props.flowKey }
  var isPreviewing: Bool { props.isPreviewing }
  var showsQuotaRing: Bool { props.showsQuotaRing }
  var showsQuotaText: Bool { props.showsQuotaText }
  var usesProgressBackground: Bool { props.usesProgressBackground }
  var canShare: Bool { props.canShare }
  var isReordering: Bool { props.isReordering }
  var isDropTargeted: Bool { props.isDropTargeted }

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
    canShare: Bool = true,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onEdit: @escaping () -> Void = {},
    onExport: @escaping () -> Void = {},
    onPreview: @escaping () -> Void = {},
    onShare: @escaping () -> Void = {},
    onClone: @escaping () -> Void = {},
    onCopyLink: @escaping () -> Void = {}
  ) {
    let trimmedDisplay = subscription.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedTitle =
      (trimmedDisplay?.isEmpty == false ? trimmedDisplay : nil) ?? subscription.name
    let trimmedRemark = subscription.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedCaption: String
    if let trimmedRemark, !trimmedRemark.isEmpty {
      resolvedCaption = trimmedRemark
    } else if subscription.source == .local {
      resolvedCaption = L10n.tr("本地订阅")
    } else if resolvedTitle != subscription.name {
      resolvedCaption = subscription.name
    } else {
      resolvedCaption = L10n.tr("远程订阅")
    }
    self.props = Props(
      displayTitle: resolvedTitle,
      rawName: subscription.name,
      tags: subscription.tag ?? [],
      iconURL: showsCustomIcon ? subscription.icon : nil,
      isIconColor: subscription.isIconColor ?? defaultIconColor,
      iconFit: subscription.iconFit ?? defaultIconFit,
      fallbackSystemImage: subscription.source == .remote ? "link" : "doc.plaintext",
      kindBadge: subscription.source == .remote ? L10n.tr("远程") : L10n.tr("本地"),
      fallbackCaption: resolvedCaption,
      flowKey: subscription.source == .remote ? subscription.name : nil,
      isPreviewing: isPreviewing,
      showsQuotaRing: showsQuotaRing,
      showsQuotaText: showsQuotaText,
      usesProgressBackground: usesProgressBackground,
      canShare: canShare,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted
    )
    self.flowStates = flowStates
    self.onEdit = onEdit
    self.onExport = onExport
    self.onPreview = onPreview
    self.onShare = onShare
    self.onClone = onClone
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
    canShare: Bool = true,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onEdit: @escaping () -> Void = {},
    onExport: @escaping () -> Void = {},
    onPreview: @escaping () -> Void = {},
    onShare: @escaping () -> Void = {},
    onClone: @escaping () -> Void = {},
    onCopyLink: @escaping () -> Void = {}
  ) {
    let trimmedDisplay = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedTitle = (trimmedDisplay?.isEmpty == false ? trimmedDisplay : nil) ?? collection.name
    let trimmedRemark = collection.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedCaption =
      (trimmedRemark?.isEmpty == false ? trimmedRemark : nil)
      ?? L10n.tr("%lld 条关联订阅", collection.subscriptions.count)
    self.props = Props(
      displayTitle: resolvedTitle,
      rawName: collection.name,
      tags: collection.tag ?? [],
      iconURL: showsCustomIcon ? collection.icon : nil,
      isIconColor: collection.isIconColor ?? defaultIconColor,
      iconFit: collection.iconFit ?? defaultIconFit,
      fallbackSystemImage: "square.stack.3d.up",
      kindBadge: L10n.tr("组合·%lld", collection.subscriptions.count),
      fallbackCaption: resolvedCaption,
      flowKey: collection.firstSubFlow != false ? collection.subscriptions.first : nil,
      isPreviewing: isPreviewing,
      showsQuotaRing: showsQuotaRing,
      showsQuotaText: showsQuotaText,
      usesProgressBackground: usesProgressBackground,
      canShare: canShare,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted
    )
    self.flowStates = flowStates
    self.onEdit = onEdit
    self.onExport = onExport
    self.onPreview = onPreview
    self.onShare = onShare
    self.onClone = onClone
    self.onCopyLink = onCopyLink
  }

  private var visibleTags: [String] {
    Array(tags.prefix(3))
  }

  private var overflowTagCount: Int {
    max(0, tags.count - 3)
  }

  var body: some View {
    SubStoreResourceCard(
      fixedHeight: SubStoreResourceCardHeight.subscription,
      clipsCardBackground: usesProgressBackground,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onExport,
      primaryTapAccessibilityLabel: L10n.tr("导出 %@", displayTitle),
      cardBackground: {
        if usesProgressBackground {
          SubscriptionFlowProgressBackground(
            key: flowKey,
            flowStates: flowStates
          )
        } else {
          SubStorePalette.card
        }
      },
      header: {
        HStack(alignment: .top, spacing: 9) {
          ResourceIconView(
            urlString: iconURL,
            name: displayTitle,
            isIconColor: isIconColor,
            iconFit: iconFit,
            fallbackSystemImage: fallbackSystemImage,
            size: 32,
            cornerRadius: 8
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
              Text(verbatim: displayTitle)
                .font(SubStoreTypography.cardTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

              Spacer(minLength: 4)

              KindTag(verbatim: kindBadge)
            }

            HStack(alignment: .center, spacing: 5) {
              Text(verbatim: fallbackCaption)
                .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
                .truncationMode(.tail)

              if !visibleTags.isEmpty {
                ForEach(visibleTags, id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
                if overflowTagCount > 0 {
                  KindTag(verbatim: "+\(overflowTagCount)")
                }
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      },
      bodyContent: {
        if showsQuotaText, let flowKey {
          SubscriptionFlowMetricBand(
            key: flowKey,
            flowStates: flowStates,
            showsInlineProgressBar: !usesProgressBackground,
            showsFailureNotice: usesProgressBackground
          )
        } else {
          Text(verbatim: flowKey == nil ? L10n.tr("本地静态订阅 · 点击一键导出") : L10n.tr("已隐藏流量配额显示"))
            .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
            .foregroundStyle(SubStorePalette.faint)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 22, alignment: .center)
        }
      },
      footer: {
        footerActions
      }
    )
  }

  private var footerActions: some View {
    HStack(spacing: 4) {
      editButton
      exportButton
      previewButton
      if footerDensity == .expanded {
        if canShare {
          shareButton
        } else {
          cloneButton
        }
      }
      Spacer(minLength: 0)
      copyButton(compact: false)
    }
  }

  private var exportButton: some View {
    ResourceCardFooterButton(
      L10n.tr("导出"),
      systemImage: "square.and.arrow.up",
      helpText: L10n.tr("导出 14 客户端链接"),
      accessibilityLabelText: L10n.tr("导出客户端链接"),
      accessibilityIdentifierValue: "导出订阅-\(rawName)",
      action: onExport
    )
  }

  private var editButton: some View {
    ResourceCardFooterButton(
      L10n.tr("编辑"),
      systemImage: "pencil",
      style: .primary,
      helpText: L10n.tr("编辑订阅配置"),
      accessibilityLabelText: L10n.tr("编辑订阅配置"),
      accessibilityIdentifierValue: "编辑订阅-\(rawName)",
      action: onEdit
    )
  }

  private var previewButton: some View {
    ResourceCardFooterButton(
      L10n.tr("预览"),
      systemImage: "eye",
      helpText: L10n.tr("节点对比预览"),
      accessibilityLabelText: L10n.tr("节点对比预览"),
      isBusy: isPreviewing,
      accessibilityIdentifierValue: "预览订阅-\(rawName)",
      action: onPreview
    )
    .disabled(isPreviewing)
  }

  private var shareButton: some View {
    ResourceCardFooterButton(
      L10n.tr("分享"),
      systemImage: "paperplane",
      helpText: L10n.tr("创建公开分享链接"),
      accessibilityLabelText: L10n.tr("创建公开分享"),
      accessibilityIdentifierValue: "分享订阅-\(rawName)",
      action: onShare
    )
  }

  private var cloneButton: some View {
    ResourceCardFooterButton(
      L10n.tr("克隆"),
      systemImage: "plus.square.on.square",
      helpText: L10n.tr("克隆当前配置"),
      accessibilityLabelText: L10n.tr("克隆订阅配置"),
      accessibilityIdentifierValue: "克隆订阅-\(rawName)",
      action: onClone
    )
  }

  private func copyButton(compact: Bool) -> some View {
    ResourceCardFooterButton(
      compact ? nil : L10n.tr("复制"),
      systemImage: "doc.on.doc",
      helpText: L10n.tr("复制通用订阅链接"),
      accessibilityLabelText: L10n.tr("复制通用订阅链接"),
      accessibilityIdentifierValue: "复制订阅链接-\(rawName)",
      action: onCopyLink
    )
  }
}

/// 方案 A 订阅中区紧凑流量数据带（独立单 Key 观察、零 `GeometryReader`）：
/// - 上行左右对齐等宽流量数字/百分比与到期日期；
/// - 下行默认展示 `4pt` 圆角水平进度条（基于 `HorizontalProgressBarShape`），进度底色模式时自动隐藏细条。
private struct SubscriptionFlowMetricBand: View {
  let key: String
  let flowStates: ObservedByKey<String, FlowState>
  let showsInlineProgressBar: Bool
  let showsFailureNotice: Bool

  var body: some View {
    switch flowStates[key] {
    case .available(let flow):
      VStack(alignment: .leading, spacing: 5) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(verbatim: usageSummaryText(flow))
            .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
            .monospacedDigit()
            .foregroundStyle(usageColor(for: flow))
            .lineLimit(1)
            .truncationMode(.tail)

          Spacer(minLength: 4)

          if let expiry = expiryText(flow) {
            Text(verbatim: expiry)
              .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
              .fixedSize()
          }
        }

        if showsInlineProgressBar, let fraction = flow.fractionUsed {
          let level = QuotaLevel.level(forFraction: fraction)
          ZStack(alignment: .leading) {
            Capsule()
              .fill(SubStorePalette.ringTrack)
            HorizontalProgressBarShape(progress: fraction, cornerRadius: 2)
              .fill(progressBarColor(for: level))
          }
          .frame(height: 4)
        }
      }
      .frame(height: 22, alignment: .center)

    case .loading:
      HStack(spacing: 5) {
        ProgressView()
          .controlSize(.mini)
          .scaleEffect(0.75)
        Text(L10n.tr("正在获取流量…"))
          .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
          .foregroundStyle(SubStorePalette.ink3)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: 22, alignment: .center)

    case .failed where showsFailureNotice:
      Text(L10n.tr("流量信息获取失败"))
        .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
        .foregroundStyle(SubStorePalette.warning)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 22, alignment: .center)

    case .failed, .unavailable, nil:
      Text(L10n.tr("暂无远程流量配额信息"))
        .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
        .foregroundStyle(SubStorePalette.faint)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 22, alignment: .center)
    }
  }

  private func usageSummaryText(_ flow: SubscriptionFlow) -> String {
    let used = SubStoreByteFormatter.string(fromByteCount: flow.usage.upload + flow.usage.download)
    let total = SubStoreByteFormatter.string(fromByteCount: flow.total)
    if let fraction = flow.fractionUsed {
      let percent = Int((fraction * 100).rounded())
      return "\(used) / \(total) · \(percent)%"
    }
    return "\(used) / \(total)"
  }

  private func expiryText(_ flow: SubscriptionFlow) -> String? {
    if let date = flow.expiresDate {
      return Self.dateFormatter.string(from: date)
    }
    if let days = flow.remainingDays {
      return L10n.tr("剩 %lld 天", days)
    }
    return nil
  }

  private func usageColor(for flow: SubscriptionFlow) -> Color {
    guard let fraction = flow.fractionUsed else { return SubStorePalette.ink2 }
    let level = QuotaLevel.level(forFraction: fraction)
    return level == .ok ? SubStorePalette.ink2 : level.textColor
  }

  private func progressBarColor(for level: QuotaLevel) -> Color {
    switch level {
    case .ok: SubStorePalette.limitOk
    case .warn: SubStorePalette.limitWarn
    case .bad: SubStorePalette.limitBad
    }
  }

  private static let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy/MM/dd"
    return formatter
  }()
}

/// 独立单 Key 观察的卡片剩余流量背景进度层（纯 `Shape` 零二次布局，仅铺于 `card-main` 内不污染底槽）：
/// - 严格按剩余流量比例 `remainingFraction = clamp(1 - fractionUsed, 0, 1)` 从左向右填充；
/// - 三档克制浅色：正常（>30%）柔和蓝、预警（15%–30%）柔和琥珀、告急（<15%）柔和警示红。
struct SubscriptionFlowProgressBackground: View {
  let key: String?
  let flowStates: ObservedByKey<String, FlowState>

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
        HorizontalProgressBarShape(progress: remaining)
          .fill(Self.fillColor(forRemainingFraction: remaining))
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
