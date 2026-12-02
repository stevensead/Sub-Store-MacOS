import SwiftUI

/// macOS 分享列表行视图：
/// - 展示自定义图标、过期状态 `StatusPill`、剩余时长/次数等宽副文、标签与多选圆点；
/// - 非多选态悬停提供桌面快捷操作（导出客户端链接、显示二维码、复制分享链接、编辑）。
struct ShareRowView: View {
  let share: ShareRecord
  let isSelectionMode: Bool
  let isSelected: Bool
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let hasPublicURL: Bool
  let onOpen: () -> Void
  let onCopyLink: () -> Void
  let onShowQR: () -> Void
  let onEdit: () -> Void

  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 12) {
      Button(action: onOpen) {
        HStack(spacing: 12) {
          if isSelectionMode {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
              .font(SubStoreTypography.icon(19, .medium))
              .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.faint)
              .frame(width: 22, height: 22)
          }

          ResourceIconView(
            urlString: showsCustomIcon ? share.icon : nil,
            name: share.displayTitle,
            isIconColor: share.isIconColor ?? defaultIconColor,
            iconFit: share.iconFit ?? defaultIconFit,
            fallbackSystemImage: share.type.systemImage,
            size: 36,
            cornerRadius: 10
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(verbatim: share.displayTitle)
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)

              StatusPill(Text(verbatim: share.expirationStatus.title), tone: statusTone)

              if let tags = share.tag, !tags.isEmpty {
                ForEach(tags.prefix(3), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
              }
            }

            HStack(spacing: 6) {
              Text(verbatim: share.expirationSummary)
                .font(SubStoreTypography.facts)
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)

              if let remark = share.remark?.trimmingCharacters(in: .whitespacesAndNewlines),
                !remark.isEmpty
              {
                Text(verbatim: "·")
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.faint)
                Text(verbatim: remark)
                  .font(SubStoreTypography.facts)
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
      .accessibilityIdentifier("分享-\(share.name)")

      if !isSelectionMode, isHovered {
        HStack(spacing: 4) {
          if hasPublicURL {
            Button(action: onCopyLink) {
              Image(systemName: "doc.on.doc")
                .font(SubStoreTypography.icon(13, .medium))
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.quiet(.small))
            .help("复制公开分享链接")

            Button(action: onShowQR) {
              Image(systemName: "qrcode")
                .font(SubStoreTypography.icon(13, .medium))
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.quiet(.small))
            .help("查看二维码与保存 PNG")
          }

          if share.token != nil {
            Button(action: onEdit) {
              Image(systemName: "pencil")
                .font(SubStoreTypography.icon(13, .medium))
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.quiet(.small))
            .help("编辑分享策略")
          }
        }
        .transition(.opacity)
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 10)
    .background(
      isSelected
        ? SubStorePalette.selected
        : (isHovered ? SubStorePalette.hover.opacity(0.65) : Color.clear),
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    )
    .padding(.horizontal, 6)
    .onHover { hovering in
      withAnimation(.easeInOut(duration: 0.14)) {
        isHovered = hovering
      }
    }
  }

  private var statusTone: SubStoreTone {
    switch share.expirationStatus {
    case .valid: .ok
    case .expiringSoon: .warn
    case .expired: .bad
    }
  }
}
