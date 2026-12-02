import SwiftUI

/// macOS 桌面文件与 Mihomo 配置列表行：
/// - 展示自定义图标、普通文件 / Mihomo 配置徽章、来源与标签摘要；
/// - 鼠标悬停显现快捷操作（预览、代码编辑、编辑配置、复制下载链接）；
/// - 预览加载中行尾显示轻量菊花。
struct FileRowView: View {
  let file: FileDefinition
  let isPreviewing: Bool
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let onPreview: () -> Void
  let onCodeEdit: () -> Void
  let onEdit: () -> Void
  let onCopyLink: () -> Void

  @State private var isHovered = false

  private var isLocalEditable: Bool {
    if file.normalizedType == .mihomo {
      let sourceType = FileSourceType(rawValue: file.sourceType ?? "") ?? .collection
      return sourceType == .local
    }
    return file.source != "remote"
  }

  var body: some View {
    HStack(spacing: 12) {
      ResourceIconView(
        urlString: showsCustomIcon ? file.icon : nil,
        name: file.displayTitle,
        isIconColor: file.isIconColor ?? defaultIconColor,
        iconFit: file.iconFit ?? defaultIconFit,
        fallbackSystemImage: file.normalizedType == .mihomo ? "slider.horizontal.3" : "doc.text",
        size: 38,
        cornerRadius: 10
      )

      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(verbatim: file.displayTitle)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          StatusPill(
            Text(verbatim: file.normalizedType.title),
            tone: file.normalizedType == .mihomo ? .attention : .blue
          )

          if let processCount = file.process?.filter({ $0.type != "Quick Setting Operator" }).count,
            processCount > 0
          {
            KindTag(verbatim: "\(processCount) 步操作")
          }
        }

        HStack(spacing: 6) {
          Text(verbatim: subtitleText)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)

          if let tags = file.tag, !tags.isEmpty {
            ForEach(tags.prefix(3), id: \.self) { tag in
              KindTag(verbatim: tag)
            }
            if tags.count > 3 {
              Text(verbatim: "+\(tags.count - 3)")
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.faint)
            }
          }
        }
      }

      Spacer(minLength: 10)

      if isPreviewing {
        ProgressView()
          .controlSize(.small)
          .accessibilityLabel("正在加载预览")
      } else if isHovered {
        HStack(spacing: 6) {
          Button {
            onPreview()
          } label: {
            Label("预览", systemImage: "eye")
          }
          .buttonStyle(.quiet(.small))
          .help("预览处理后的文件内容")

          if isLocalEditable {
            Button {
              onCodeEdit()
            } label: {
              Label("代码", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .buttonStyle(.quiet(.small))
            .help("直接打开宽屏代码编辑器")
          }

          Button {
            onEdit()
          } label: {
            Label("编辑", systemImage: "pencil")
          }
          .buttonStyle(.secondary(.small))
          .help("编辑文件与来源配置")

          Button {
            onCopyLink()
          } label: {
            Image(systemName: "link")
          }
          .buttonStyle(.quiet(.small))
          .help("复制原始下载直链")
        }
        .transition(.opacity)
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 11)
    .background {
      if isHovered {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(SubStorePalette.hover.opacity(0.7))
          .padding(.horizontal, 8)
      }
    }
    .contentShape(Rectangle())
    .onHover { hovering in
      withAnimation(.easeOut(duration: 0.14)) {
        isHovered = hovering
      }
    }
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
          parts.append("单条订阅「\(name)」")
        } else {
          parts.append("单条订阅")
        }
      case .collection:
        if let name = file.sourceName, !name.isEmpty {
          parts.append("组合订阅「\(name)」")
        } else {
          parts.append("组合订阅")
        }
      case .remote:
        parts.append("远程模板")
      case .local:
        parts.append("本地模板")
      case .none:
        parts.append("无外部来源")
      }
    } else {
      parts.append(file.source == "remote" ? "远程文件" : "本地文件")
      if let language = file.editorLanguage.flatMap({ EditorLanguage(rawValue: $0) }),
        language != .auto
      {
        parts.append(language.title)
      }
    }
    if file.download?.boolValue == true {
      parts.append("附件下载")
    }
    return parts.joined(separator: " · ")
  }
}
