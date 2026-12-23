import SwiftUI

enum ProcessChainHelpContent: Identifiable {
  case overview
  case process(SubscriptionProcess)

  var id: String {
    switch self {
    case .overview: "overview"
    case .process(let process): "process-\(process.id ?? process.type)"
    }
  }
}

/// 桌面版节点操作链与单步处理器说明弹窗。
struct ProcessChainHelpSheet: View {
  @Environment(\.dismiss) private var dismiss
  let content: ProcessChainHelpContent

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        SubStoreTile(
          systemImage: "point.3.connected.trianglepath.dotted",
          tone: .blue,
          size: .small
        )
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: navigationTitle)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("操作按自上而下顺序执行，支持可视化与 JSON 双模式双向同步"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("完成")) { dismiss() }
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("关闭节点操作帮助")
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          switch content {
          case .overview:
            overview
          case .process(let process):
            processDetails(process)
          }
        }
        .padding(20)
      }
    }
    .frame(minWidth: 500, idealWidth: 540, minHeight: 420, idealHeight: 460)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .accessibilityIdentifier("节点操作帮助")
  }

  private var navigationTitle: String {
    switch content {
    case .overview: L10n.tr("节点操作帮助")
    case .process: L10n.tr("处理器说明")
    }
  }

  private var overview: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 14) {
        helpRow(
          systemImage: "power",
          title: L10n.tr("启用开关"),
          description: L10n.tr("控制处理器是否保存为启用状态。停用后配置仍会保留，但后端不会执行。")
        )
        helpRow(
          systemImage: "eye",
          title: L10n.tr("单步与链路预览"),
          description: L10n.tr("可自由排除某步仅用于本次即时预览，或直接点击单步「预览至此步」观察逐级变化，不会改动实际保存内容。")
        )
        helpRow(
          systemImage: "arrow.up.arrow.down",
          title: L10n.tr("拖拽重排"),
          description: L10n.tr("直接拖拽操作行或使用快捷上下移调整执行顺序；保存与预览均按当前顺序生效。")
        )
        helpRow(
          systemImage: "curlybraces",
          title: L10n.tr("可视化 / JSON 双模式"),
          description: L10n.tr("随时切换至 JSON 原文模式使用高亮编辑器批量修改，并双向无损保留未知扩展字段。")
        )
      }
      .subStoreCard(padding: 16)

      SubStoreBanner(tone: .warn, systemImage: "info.circle") {
        Text(L10n.tr("「修改响应 (Response Transformer)」只在下载响应发送前执行，无法参与即时预览，因此其预览开关固定关闭。"))
      }
    }
  }

  private func processDetails(_ process: SubscriptionProcess) -> some View {
    let definition = ProcessDefinition.definition(for: process.type)
    return VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 10) {
        LabeledContent(L10n.tr("处理器")) {
          Text(verbatim: definition?.title ?? process.type)
            .font(SubStoreTypography.body.weight(.medium))
            .foregroundStyle(SubStorePalette.ink)
        }
        Divider()
        LabeledContent(L10n.tr("类型标识")) {
          Text(verbatim: process.type)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink2)
            .textSelection(.enabled)
        }
        Divider()
        LabeledContent(L10n.tr("即时预览")) {
          StatusPill(
            ProcessPreviewContract.canPreview(process) ? L10n.tr("支持") : L10n.tr("不支持"),
            tone: ProcessPreviewContract.canPreview(process) ? .ok : .warn
          )
        }
      }
      .subStoreCard(padding: 16)

      VStack(alignment: .leading, spacing: 6) {
        Text(L10n.tr("功能说明"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)
        Text(
          verbatim: definition?.summary
            ?? L10n.tr("这是后端提供的扩展处理器；参数会按原始 JSON 完整保留。")
        )
        .font(SubStoreTypography.body)
        .foregroundStyle(SubStorePalette.ink2)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .subStoreCard(padding: 16)

      if !ProcessPreviewContract.canPreview(process) {
        SubStoreBanner(tone: .warn, systemImage: "eye.slash") {
          Text(L10n.tr("该处理器依赖真实下载响应阶段，保存后会生效，但即时预览会自动排除。"))
        }
      }
    }
  }

  private func helpRow(systemImage: String, title: String, description: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      SubStoreTile(systemImage: systemImage, tone: .blue, size: .small)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(SubStoreTypography.rowTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(verbatim: description)
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
