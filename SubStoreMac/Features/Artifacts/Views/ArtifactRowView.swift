import SwiftUI

/// macOS 同步产物列表行视图：
/// - 左侧展示自定义图标、产物标题、平台标签、来源与最后同步时间、Cron 徽标；
/// - 悬停展示桌面快捷操作（立即同步、复制远端直链、编辑）；
/// - 右侧保留直控 `SoftSwitch`（加入 / 退出一键全量同步）。
struct ArtifactRowView: View {
  let artifact: Artifact
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let isSyncing: Bool
  let hasRemoteURL: Bool
  let onOpen: () -> Void
  let onSyncNow: () -> Void
  let onCopyRemoteURL: () -> Void
  let onToggleSync: (Bool) -> Void

  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 12) {
      Button(action: onOpen) {
        HStack(spacing: 12) {
          ResourceIconView(
            urlString: showsCustomIcon ? artifact.icon : nil,
            name: artifact.displayTitle,
            isIconColor: artifact.isIconColor ?? defaultIconColor,
            iconFit: artifact.iconFit ?? defaultIconFit,
            fallbackSystemImage: artifact.type?.systemImage ?? "arrow.triangle.2.circlepath",
            size: 36,
            cornerRadius: 10
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(verbatim: artifact.displayTitle)
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)

              KindTag(verbatim: artifact.platform?.title ?? "待补全")

              if artifact.upload == false {
                StatusPill("仅本地生成", tone: .neutral)
              }

              if let tags = artifact.tag, !tags.isEmpty {
                ForEach(tags.prefix(3), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
              }
            }

            HStack(spacing: 6) {
              Text(verbatim: subtitleText)
                .font(SubStoreTypography.facts)
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)

              if let cron = artifact.cron?.trimmingCharacters(in: .whitespacesAndNewlines),
                !cron.isEmpty
              {
                Text(verbatim: "·")
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.faint)
                Label {
                  Text(verbatim: cron)
                    .font(SubStoreTypography.pill)
                    .monospacedDigit()
                } icon: {
                  Image(systemName: "clock")
                    .font(SubStoreTypography.icon(10, .semibold))
                }
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
              }
            }
          }

          Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("Artifact-\(artifact.name)")

      if isHovered {
        HStack(spacing: 4) {
          Button(action: onSyncNow) {
            Image(systemName: "icloud.and.arrow.up")
              .font(SubStoreTypography.icon(13, .medium))
              .frame(width: 26, height: 26)
          }
          .buttonStyle(.quiet(.small))
          .disabled(isSyncing)
          .help("立即同步此产物")

          if hasRemoteURL {
            Button(action: onCopyRemoteURL) {
              Image(systemName: "doc.on.doc")
                .font(SubStoreTypography.icon(13, .medium))
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.quiet(.small))
            .help("复制远程直链")
          }

          Button(action: onOpen) {
            Image(systemName: "pencil")
              .font(SubStoreTypography.icon(13, .medium))
              .frame(width: 26, height: 26)
          }
          .buttonStyle(.quiet(.small))
          .help("编辑同步产物")
        }
        .transition(.opacity)
      }

      SoftSwitch(
        on: Binding(
          get: { artifact.sync == true },
          set: { onToggleSync($0) }
        )
      )
      .help("加入或退出一键全部同步")
      .accessibilityLabel("加入全部同步")
      .accessibilityIdentifier("Artifact同步开关-\(artifact.name)")
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 10)
    .background(
      isHovered ? SubStorePalette.hover.opacity(0.65) : Color.clear,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    )
    .padding(.horizontal, 6)
    .onHover { hovering in
      withAnimation(.easeInOut(duration: 0.14)) {
        isHovered = hovering
      }
    }
  }

  private var subtitleText: String {
    let sourcePart: String
    if let type = artifact.type {
      let sourceName = artifact.source?.trimmingCharacters(in: .whitespacesAndNewlines)
      sourcePart = "\(type.title)「\(sourceName?.isEmpty == false ? sourceName! : "未设置")」"
    } else {
      sourcePart = "从 Gist 恢复 · 待补全"
    }

    if let date = artifact.lastUpdated {
      return "\(sourcePart) · 更新于 \(date.formatted(.relative(presentation: .named)))"
    }
    return "\(sourcePart) · 尚未同步"
  }
}
