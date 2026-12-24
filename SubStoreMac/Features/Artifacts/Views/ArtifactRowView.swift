import SwiftUI

/// macOS 同步产物方案 A 三段式资源卡片视图：
/// - 顶区：32×32pt 圆角图标 + 完整标题 + 右侧平台徽标与 `SoftSwitch` 直控开关 + 下方 3pt 聚合来源/时间摘要与标签胶囊；
/// - 底区：微浅操作槽 + 由网格层 `CardFooterDensity` 离散档位驱动的单套按钮组（零 `ViewThatFits` 探测）。
struct ArtifactRowView: View, Equatable {
  @Environment(\.cardFooterDensity) private var footerDensity

  let artifact: Artifact
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let isSyncing: Bool
  let hasRemoteURL: Bool
  var isReordering: Bool = false
  var isDropTargeted: Bool = false
  let onOpen: () -> Void
  let onSyncNow: () -> Void
  let onCopyRemoteURL: () -> Void
  var onCopyConfig: () -> Void = {}
  let onToggleSync: (Bool) -> Void

  nonisolated static func == (lhs: ArtifactRowView, rhs: ArtifactRowView) -> Bool {
    lhs.artifact == rhs.artifact
      && lhs.showsCustomIcon == rhs.showsCustomIcon
      && lhs.defaultIconColor == rhs.defaultIconColor
      && lhs.defaultIconFit == rhs.defaultIconFit
      && lhs.isSyncing == rhs.isSyncing
      && lhs.hasRemoteURL == rhs.hasRemoteURL
      && lhs.isReordering == rhs.isReordering
      && lhs.isDropTargeted == rhs.isDropTargeted
  }

  var body: some View {
    SubStoreResourceCard(
      fixedHeight: SubStoreResourceCardHeight.artifact,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onOpen,
      primaryTapAccessibilityLabel: L10n.tr("编辑同步产物 %@", artifact.displayTitle),
      header: {
        HStack(alignment: .top, spacing: 9) {
          ResourceIconView(
            urlString: showsCustomIcon ? artifact.icon : nil,
            name: artifact.displayTitle,
            isIconColor: artifact.isIconColor ?? defaultIconColor,
            iconFit: artifact.iconFit ?? defaultIconFit,
            fallbackSystemImage: artifact.type?.systemImage ?? "arrow.triangle.2.circlepath",
            size: 32,
            cornerRadius: 8
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
              Text(verbatim: artifact.displayTitle)
                .font(SubStoreTypography.cardTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

              Spacer(minLength: 4)

              KindTag(verbatim: artifact.platform?.title ?? L10n.tr("待补全"))

              SoftSwitch(
                on: Binding(
                  get: { artifact.sync == true },
                  set: { onToggleSync($0) }
                )
              )
              .disabled(isReordering)
              .allowsHitTesting(!isReordering)
              .opacity(isReordering ? 0.42 : 1)
              .help(L10n.tr("加入或退出一键全部同步"))
              .accessibilityLabel(L10n.tr("加入全部同步"))
              .accessibilityIdentifier("Artifact同步开关-\(artifact.name)")
            }

            HStack(alignment: .center, spacing: 5) {
              Text(verbatim: subtitleText)
                .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
                .truncationMode(.tail)

              metaTagsRow
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      },
      bodyContent: {
        EmptyView()
      },
      footer: {
        footerActions
      }
    )
    .accessibilityIdentifier("Artifact-\(artifact.name)")
  }

  private var footerActions: some View {
    HStack(spacing: 4) {
      editButton
      syncButton(compact: false)
      if hasRemoteURL {
        directLinkButton(compact: false)
      }
      Spacer(minLength: 0)
      copyConfigButton
    }
  }

  private func syncButton(compact: Bool) -> some View {
    ResourceCardFooterButton(
      compact ? L10n.tr("同步") : L10n.tr("立即同步"),
      systemImage: "arrow.triangle.2.circlepath",
      helpText: L10n.tr("立即同步此产物"),
      accessibilityLabelText: L10n.tr("立即同步"),
      isBusy: isSyncing,
      accessibilityIdentifierValue: "立即同步Artifact-\(artifact.name)",
      action: onSyncNow
    )
    .disabled(isSyncing)
  }

  private var editButton: some View {
    ResourceCardFooterButton(
      L10n.tr("编辑"),
      systemImage: "pencil",
      style: .primary,
      helpText: L10n.tr("编辑同步产物配置"),
      accessibilityLabelText: L10n.tr("编辑同步产物配置"),
      accessibilityIdentifierValue: "编辑Artifact-\(artifact.name)",
      action: onOpen
    )
  }

  private func directLinkButton(compact: Bool) -> some View {
    ResourceCardFooterButton(
      compact ? nil : L10n.tr("直链"),
      systemImage: "link",
      helpText: L10n.tr("复制远程直链"),
      accessibilityLabelText: L10n.tr("复制远程直链"),
      accessibilityIdentifierValue: "复制Artifact直链-\(artifact.name)",
      action: onCopyRemoteURL
    )
  }

  private var copyConfigButton: some View {
    ResourceCardFooterButton(
      L10n.tr("复制"),
      systemImage: "doc.on.doc",
      helpText: L10n.tr("复制产物 JSON 配置"),
      accessibilityLabelText: L10n.tr("复制产物配置"),
      accessibilityIdentifierValue: "复制Artifact配置-\(artifact.name)",
      action: onCopyConfig
    )
  }

  @ViewBuilder
  private var metaTagsRow: some View {
    let trimmedCron = artifact.cron?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let tags = artifact.tag ?? []
    let showsLocalOnly = artifact.upload == false
    let prefixCount = (showsLocalOnly ? 1 : 0) + (trimmedCron.isEmpty ? 0 : 1)
    let allowedTags = max(0, 3 - prefixCount)
    let visibleTags = Array(tags.prefix(allowedTags))
    let overflowCount = max(0, tags.count - visibleTags.count)

    if showsLocalOnly || !trimmedCron.isEmpty || !tags.isEmpty {
      HStack(spacing: 4) {
        if showsLocalOnly {
          KindTag(verbatim: L10n.tr("仅本地"))
        }
        if !trimmedCron.isEmpty {
          KindTag(verbatim: trimmedCron, systemImage: "clock")
        }
        ForEach(visibleTags, id: \.self) { tag in
          KindTag(verbatim: tag)
        }
        if overflowCount > 0 {
          KindTag(verbatim: "+\(overflowCount)")
        }
      }
      .fixedSize()
    }
  }

  private var subtitleText: String {
    let sourcePart: String
    if let type = artifact.type {
      let sourceName = artifact.source?.trimmingCharacters(in: .whitespacesAndNewlines)
      sourcePart = L10n.tr(
        "%@「%@」",
        type.title,
        sourceName?.isEmpty == false ? sourceName! : L10n.tr("未设置")
      )
    } else {
      sourcePart = L10n.tr("从 Gist 恢复 · 待补全")
    }

    if let date = artifact.lastUpdated {
      return
        "\(sourcePart) · \(date.formatted(.relative(presentation: .named).locale(L10n.currentLocale)))"
    }
    return L10n.tr("%@ · 尚未同步", sourcePart)
  }
}
