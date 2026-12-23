import SwiftUI

/// macOS 公开分享方案 A 三段式资源卡片视图：
/// - 顶区：32×32pt 圆角图标 + 完整标题 + 右侧绿/橙/红有效期药丸（多选态显示勾选圆点）+ 下方 3pt 聚合摘要与标签；
/// - 中区：内嵌精致 `4pt` 有效期 / 次数进度微条（基于 `HorizontalProgressBarShape` 零 `GeometryReader`）；
/// - 底区：微浅操作槽 + 由网格层 `CardFooterDensity` 离散档位驱动的单套按钮组（零 `ViewThatFits` 探测）。
struct ShareRowView: View, Equatable {
  @Environment(\.cardFooterDensity) private var footerDensity

  let share: ShareRecord
  let isSelectionMode: Bool
  let isSelected: Bool
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let hasPublicURL: Bool
  var isReordering: Bool = false
  var isDropTargeted: Bool = false
  let onOpen: () -> Void
  let onExport: () -> Void
  let onCopyLink: () -> Void
  let onShowQR: () -> Void
  let onEdit: () -> Void

  nonisolated static func == (lhs: ShareRowView, rhs: ShareRowView) -> Bool {
    lhs.share == rhs.share
      && lhs.isSelectionMode == rhs.isSelectionMode
      && lhs.isSelected == rhs.isSelected
      && lhs.showsCustomIcon == rhs.showsCustomIcon
      && lhs.defaultIconColor == rhs.defaultIconColor
      && lhs.defaultIconFit == rhs.defaultIconFit
      && lhs.hasPublicURL == rhs.hasPublicURL
      && lhs.isReordering == rhs.isReordering
      && lhs.isDropTargeted == rhs.isDropTargeted
  }

  init(
    share: ShareRecord,
    isSelectionMode: Bool,
    isSelected: Bool,
    showsCustomIcon: Bool,
    defaultIconColor: Bool,
    defaultIconFit: ImageFitMode,
    hasPublicURL: Bool,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onOpen: @escaping () -> Void,
    onExport: (() -> Void)? = nil,
    onCopyLink: @escaping () -> Void,
    onShowQR: @escaping () -> Void,
    onEdit: @escaping () -> Void
  ) {
    self.share = share
    self.isSelectionMode = isSelectionMode
    self.isSelected = isSelected
    self.showsCustomIcon = showsCustomIcon
    self.defaultIconColor = defaultIconColor
    self.defaultIconFit = defaultIconFit
    self.hasPublicURL = hasPublicURL
    self.isReordering = isReordering
    self.isDropTargeted = isDropTargeted
    self.onOpen = onOpen
    self.onExport = onExport ?? onOpen
    self.onCopyLink = onCopyLink
    self.onShowQR = onShowQR
    self.onEdit = onEdit
  }

  private var visibleTags: [String] {
    Array((share.tag ?? []).prefix(3))
  }

  private var overflowTagCount: Int {
    max(0, (share.tag?.count ?? 0) - 3)
  }

  var body: some View {
    SubStoreResourceCard(
      fixedHeight: SubStoreResourceCardHeight.share,
      isSelected: isSelectionMode && isSelected,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onOpen,
      primaryTapAccessibilityLabel: isSelectionMode
        ? (isSelected
          ? L10n.tr("取消选择 %@", share.displayTitle)
          : L10n.tr("选择 %@", share.displayTitle))
        : L10n.tr("导出分享 %@", share.displayTitle),
      header: {
        HStack(alignment: .top, spacing: 9) {
          ResourceIconView(
            urlString: showsCustomIcon ? share.icon : nil,
            name: share.displayTitle,
            isIconColor: share.isIconColor ?? defaultIconColor,
            iconFit: share.iconFit ?? defaultIconFit,
            fallbackSystemImage: share.type.systemImage,
            size: 32,
            cornerRadius: 8
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
              Text(verbatim: share.displayTitle)
                .font(SubStoreTypography.cardTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

              Spacer(minLength: 4)

              compactStatusBadge

              if isSelectionMode {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                  .font(SubStoreTypography.icon(16, .medium))
                  .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.faint)
              }
            }

            HStack(alignment: .center, spacing: 5) {
              Text(verbatim: subtitleText)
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
        expirationMetricBand
      },
      footer: {
        if isSelectionMode {
          HStack(spacing: 6) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
              .font(SubStoreTypography.icon(11.5, .medium))
              .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.ink3)
            Text(isSelected ? L10n.tr("已加入批量清理队列") : L10n.tr("点击卡片选择此分享"))
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.ink3)
            Spacer(minLength: 0)
          }
          .frame(height: 25)
        } else {
          footerActions
        }
      }
    )
    .accessibilityIdentifier("分享-\(share.name)")
  }

  // MARK: - 中区有效期 / 次数进度微条

  private var expirationMetricBand: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(verbatim: share.expirationSummary)
          .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
          .monospacedDigit()
          .foregroundStyle(
            share.expirationStatus == .valid ? SubStorePalette.ink2 : statusTone.ink
          )
          .lineLimit(1)
          .truncationMode(.tail)

        Spacer(minLength: 4)

        if let progressDetail = progressRatioLabel {
          Text(verbatim: progressDetail)
            .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
            .fixedSize()
        }
      }

      if let progress = expirationProgress {
        ZStack(alignment: .leading) {
          Capsule()
            .fill(SubStorePalette.ringTrack)
          HorizontalProgressBarShape(progress: progress, cornerRadius: 2)
            .fill(progressFillColor)
        }
        .frame(height: 4)
      }
    }
  }

  /// 计算有效期或次数的已消耗进度（`0...1`）；永不过期返回 `nil` 避免无意义进度条。
  private var expirationProgress: Double? {
    switch share.effectiveExpirationMode {
    case .forever, .unknown:
      return nil
    case .count:
      guard let total = share.count, total > 0 else {
        return share.isExpired ? 1 : 0
      }
      let used = max(0, share.usedCount ?? 0)
      return min(max(Double(used) / Double(total), 0), 1)
    case .duration, .dateTime:
      if share.isExpired {
        return 1
      }
      guard let expires = share.expirationDate else { return nil }
      if let created = share.createdDate, expires > created {
        let total = expires.timeIntervalSince(created)
        let elapsed = Date.now.timeIntervalSince(created)
        return min(max(elapsed / total, 0.04), 1)
      }
      // 无创建时间时按 30 天窗口估算临近度，确保微条仍有清晰可视化反馈
      let remaining = max(0, expires.timeIntervalSinceNow)
      let referenceWindow: TimeInterval = 30 * 86_400
      return min(max(1 - remaining / referenceWindow, 0.08), 0.98)
    }
  }

  private var progressRatioLabel: String? {
    guard let progress = expirationProgress else { return nil }
    if share.isExpired { return "100%" }
    return "\(Int((progress * 100).rounded()))%"
  }

  private var progressFillColor: Color {
    switch share.expirationStatus {
    case .valid: SubStorePalette.ok
    case .expiringSoon: SubStorePalette.limitWarn
    case .expired: SubStorePalette.limitBad
    }
  }

  // MARK: - 底区自适应按钮组

  private var footerActions: some View {
    HStack(spacing: 4) {
      editButton
      exportButton
      if hasPublicURL {
        qrButton
      }
      Spacer(minLength: 0)
      if hasPublicURL {
        copyButton(compact: false)
      }
    }
  }

  private var exportButton: some View {
    ResourceCardFooterButton(
      L10n.tr("导出"),
      systemImage: "square.and.arrow.up",
      helpText: L10n.tr("导出客户端分享链接"),
      accessibilityLabelText: L10n.tr("导出客户端分享链接"),
      accessibilityIdentifierValue: "导出分享-\(share.name)",
      action: onExport
    )
  }

  private var qrButton: some View {
    ResourceCardFooterButton(
      L10n.tr("二维码"),
      systemImage: "qrcode",
      helpText: L10n.tr("查看二维码与保存 PNG"),
      accessibilityLabelText: L10n.tr("查看二维码"),
      accessibilityIdentifierValue: "分享二维码-\(share.name)",
      action: onShowQR
    )
  }

  private var editButton: some View {
    ResourceCardFooterButton(
      L10n.tr("编辑"),
      systemImage: "pencil",
      style: .primary,
      helpText: share.token != nil ? L10n.tr("编辑分享策略") : L10n.tr("当前分享缺少 Token，暂不支持编辑"),
      accessibilityLabelText: L10n.tr("编辑分享策略"),
      accessibilityIdentifierValue: "编辑分享-\(share.name)",
      action: onEdit
    )
    .disabled(share.token == nil)
  }

  private func copyButton(compact: Bool) -> some View {
    ResourceCardFooterButton(
      compact ? nil : L10n.tr("复制"),
      systemImage: "doc.on.doc",
      helpText: L10n.tr("复制公开分享链接"),
      accessibilityLabelText: L10n.tr("复制分享链接"),
      accessibilityIdentifierValue: "复制分享链接-\(share.name)",
      action: onCopyLink
    )
  }

  private var compactStatusBadge: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
    return Text(verbatim: share.expirationStatus.title)
      .font(SubStoreTypography.tag)
      .foregroundStyle(statusTone.ink)
      .lineLimit(1)
      .padding(.horizontal, 6)
      .frame(minHeight: SubStoreMetrics.Size.tagMinHeight)
      .background(statusTone.tint, in: shape)
      .fixedSize()
  }

  private var subtitleText: String {
    if let remark = share.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !remark.isEmpty {
      return remark
    }
    return "\(share.type.title) · \(share.name)"
  }

  private var statusTone: SubStoreTone {
    switch share.expirationStatus {
    case .valid: .ok
    case .expiringSoon: .warn
    case .expired: .bad
    }
  }
}
