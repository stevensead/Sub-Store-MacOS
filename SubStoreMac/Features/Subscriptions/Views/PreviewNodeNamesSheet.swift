import SwiftUI

/// 原始 / 处理后节点名称对照与 AI 重命名提示词复制弹窗。
struct PreviewNodeNamesSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications

  let mode: SubscriptionPreviewView.Mode
  let nodes: [JSONValue]

  private var infos: [PreviewNodeInfo] {
    PreviewNodeNamesContract.extract(from: .array(nodes))
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 1) {
          Text(L10n.tr("%@全部节点名", mode.title))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("共提取 %lld 条节点名称", infos.count))
            .font(SubStoreTypography.facts)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("关闭")) { dismiss() }
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          SubStoreBanner(tone: .neutral, systemImage: "sparkles") {
            Text(
              L10n.tr(
                "可复制全部节点名，也可复制 AI 提示词生成通用 JavaScript 重命名脚本，再粘贴到脚本操作中自动批量格式化节点。"
              )
            )
          }

          if infos.isEmpty {
            EmptyStateCard(
              systemImage: "list.bullet",
              title: L10n.tr("没有节点名称"),
              message: L10n.tr("当前预览侧没有可提取的节点名称。")
            )
          } else {
            Text(verbatim: PreviewNodeNamesContract.formattedNames(infos))
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStoreCodeColors.foreground)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(14)
              .background(
                SubStorePalette.codeBlock,
                in: RoundedRectangle(
                  cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
              )
              .overlay {
                RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
                  .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
              }
              .accessibilityIdentifier("节点名称文本")
          }
        }
        .padding(18)
      }
      .background(SubStorePalette.desk)

      Divider()
        .overlay(SubStorePalette.line)

      HStack(spacing: 10) {
        Button {
          copy(
            PreviewNodeNamesContract.formattedNames(infos),
            message: L10n.tr("已复制全部 %lld 条节点名", infos.count)
          )
        } label: {
          Label(L10n.tr("复制全部节点名"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.secondary(.regular, fill: true))
        .disabled(infos.isEmpty)

        Button {
          copy(
            PreviewNodeNamesContract.prompt(for: infos),
            message: L10n.tr("已复制 AI 重命名提示词")
          )
        } label: {
          Label(L10n.tr("复制 AI 提示词"), systemImage: "sparkles")
        }
        .buttonStyle(.primary(.regular, fill: true))
        .disabled(infos.isEmpty)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)
    }
    .frame(minWidth: 540, idealWidth: 600, minHeight: 460, idealHeight: 520)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 64)
    }
  }

  private func copy(_ text: String, message: String) {
    ClipboardService.copy(text)
    notifications.show(title: message, kind: .success, channel: "preview.names")
  }
}
