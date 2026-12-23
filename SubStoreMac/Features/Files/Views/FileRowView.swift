import SwiftUI

/// macOS 桌面文件与 Mihomo 配置方案 A 三段式资源卡片：
/// - 顶区：32×32pt 圆角图标 + 完整标题 + 右侧语言/类型徽标 + 下方 3pt 聚合来源摘要、处理步数与最多 3 枚标签胶囊；
/// - 底区：微浅操作槽 + 由网格层 `CardFooterDensity` 离散档位驱动的单套按钮组（零 `ViewThatFits` 探测）。
struct FileRowView: View, Equatable {
  @Environment(\.cardFooterDensity) private var footerDensity

  let file: FileDefinition
  let isPreviewing: Bool
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  var canShare: Bool = true
  var isReordering: Bool = false
  var isDropTargeted: Bool = false
  let onPreview: () -> Void
  let onCodeEdit: () -> Void
  let onEdit: () -> Void
  var onShare: () -> Void = {}
  let onCopyLink: () -> Void

  nonisolated static func == (lhs: FileRowView, rhs: FileRowView) -> Bool {
    lhs.file == rhs.file
      && lhs.isPreviewing == rhs.isPreviewing
      && lhs.showsCustomIcon == rhs.showsCustomIcon
      && lhs.defaultIconColor == rhs.defaultIconColor
      && lhs.defaultIconFit == rhs.defaultIconFit
      && lhs.canShare == rhs.canShare
      && lhs.isReordering == rhs.isReordering
      && lhs.isDropTargeted == rhs.isDropTargeted
  }

  private var isLocalEditable: Bool {
    if file.normalizedType == .mihomo {
      let sourceType = FileSourceType(rawValue: file.sourceType ?? "") ?? .collection
      return sourceType == .local
    }
    return file.source != "remote"
  }

  private var processStepCount: Int {
    file.process?.filter { $0.type != "Quick Setting Operator" }.count ?? 0
  }

  private var visibleTags: [String] {
    Array((file.tag ?? []).prefix(3))
  }

  private var overflowTagCount: Int {
    max(0, (file.tag?.count ?? 0) - 3)
  }

  private var kindOrLanguageBadge: String {
    if file.normalizedType == .mihomo {
      return "Mihomo"
    }
    if let language = file.editorLanguage.flatMap({ EditorLanguage(rawValue: $0) }),
      language != .auto
    {
      return language.title
    }
    return L10n.tr("文件")
  }

  var body: some View {
    SubStoreResourceCard(
      fixedHeight: SubStoreResourceCardHeight.file,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onPreview,
      primaryTapAccessibilityLabel: L10n.tr("预览 %@", file.displayTitle),
      header: {
        HStack(alignment: .top, spacing: 9) {
          ResourceIconView(
            urlString: showsCustomIcon ? file.icon : nil,
            name: file.displayTitle,
            isIconColor: file.isIconColor ?? defaultIconColor,
            iconFit: file.iconFit ?? defaultIconFit,
            fallbackSystemImage: file.normalizedType == .mihomo
              ? "slider.horizontal.3" : "doc.text",
            size: 32,
            cornerRadius: 8
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
              Text(verbatim: file.displayTitle)
                .font(SubStoreTypography.cardTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

              Spacer(minLength: 4)

              KindTag(verbatim: kindOrLanguageBadge)
            }

            HStack(alignment: .center, spacing: 5) {
              Text(verbatim: subtitleText)
                .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
                .truncationMode(.tail)

              if processStepCount > 0 {
                KindTag(verbatim: L10n.tr("%lld 步", processStepCount))
              }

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
        EmptyView()
      },
      footer: {
        footerActions
      }
    )
  }

  private var footerActions: some View {
    HStack(spacing: 4) {
      editButton
      previewButton
      if isLocalEditable {
        codeButton
      }
      if footerDensity == .expanded, canShare {
        shareButton
      }
      Spacer(minLength: 0)
      copyButton(compact: false)
    }
  }

  private var editButton: some View {
    ResourceCardFooterButton(
      L10n.tr("编辑"),
      systemImage: "pencil",
      style: .primary,
      helpText: L10n.tr("编辑文件与来源配置"),
      accessibilityLabelText: L10n.tr("编辑文件与来源配置"),
      accessibilityIdentifierValue: "编辑文件-\(file.name)",
      action: onEdit
    )
  }

  private var codeButton: some View {
    ResourceCardFooterButton(
      L10n.tr("代码"),
      systemImage: "chevron.left.forwardslash.chevron.right",
      helpText: L10n.tr("直接打开宽屏代码编辑器"),
      accessibilityLabelText: L10n.tr("代码编辑器打开"),
      accessibilityIdentifierValue: "代码编辑文件-\(file.name)",
      action: onCodeEdit
    )
  }

  private var previewButton: some View {
    ResourceCardFooterButton(
      L10n.tr("预览"),
      systemImage: "eye",
      helpText: L10n.tr("预览处理后的文件内容"),
      accessibilityLabelText: L10n.tr("预览处理后的文件内容"),
      isBusy: isPreviewing,
      accessibilityIdentifierValue: "预览文件-\(file.name)",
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
      accessibilityIdentifierValue: "分享文件-\(file.name)",
      action: onShare
    )
  }

  private func copyButton(compact: Bool) -> some View {
    ResourceCardFooterButton(
      compact ? nil : L10n.tr("复制"),
      systemImage: "doc.on.doc",
      helpText: L10n.tr("复制原始下载直链"),
      accessibilityLabelText: L10n.tr("复制原始下载直链"),
      accessibilityIdentifierValue: "复制文件链接-\(file.name)",
      action: onCopyLink
    )
  }

  private var subtitleText: String {
    if let remark = file.remark?.trimmingCharacters(in: .whitespacesAndNewlines),
      !remark.isEmpty
    {
      return remark
    }
    var parts: [String] = []
    if file.normalizedType == .mihomo {
      let sourceType = FileSourceType(rawValue: file.sourceType ?? "") ?? .collection
      switch sourceType {
      case .subscription:
        if let name = file.sourceName, !name.isEmpty {
          parts.append(L10n.tr("单条「%@」", name))
        } else {
          parts.append(L10n.tr("单条订阅"))
        }
      case .collection:
        if let name = file.sourceName, !name.isEmpty {
          parts.append(L10n.tr("组合「%@」", name))
        } else {
          parts.append(L10n.tr("组合订阅"))
        }
      case .remote:
        parts.append(L10n.tr("远程模板"))
      case .local:
        parts.append(L10n.tr("本地模板"))
      case .none:
        parts.append(L10n.tr("无外部来源"))
      }
    } else {
      parts.append(file.source == "remote" ? L10n.tr("远程文件") : L10n.tr("本地文件"))
    }
    if file.download?.boolValue == true {
      parts.append(L10n.tr("附件下载"))
    }
    return parts.joined(separator: " · ")
  }
}
