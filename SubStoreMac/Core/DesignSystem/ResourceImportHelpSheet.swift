import SwiftUI

enum ResourceImportHelpKind: String, Identifiable, Sendable {
  case subscriptions
  case files

  var id: String { rawValue }

  var title: String {
    switch self {
    case .subscriptions: L10n.tr("导入订阅说明")
    case .files: L10n.tr("导入文件说明")
    }
  }

  var sourceDescription: String {
    switch self {
    case .subscriptions:
      L10n.tr("支持 Sub-Store 导出的单条订阅、组合订阅，或由它们组成的 JSON 数组。")
    case .files:
      L10n.tr("支持 Sub-Store 导出的普通文件、Mihomo 配置，或由它们组成的 JSON 数组。")
    }
  }

  var exportStep: String {
    switch self {
    case .subscriptions:
      L10n.tr("在订阅列表右键点击目标资源，选择「保存原始 JSON 定义…」。")
    case .files:
      L10n.tr("在文件列表右键点击目标资源，选择「导出原始 JSON 定义…」。")
    }
  }
}

/// 桌面版资源 JSON 导入说明弹窗。
struct ResourceImportHelpSheet: View {
  @Environment(\.dismiss) private var dismiss
  let kind: ResourceImportHelpKind

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        SubStoreTile(systemImage: "doc.badge.arrow.up", tone: .blue, size: .small)
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: kind.title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("使用标准 Sub-Store JSON 定义快速迁移配置"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("完成")) { dismiss() }
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("关闭导入说明")
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          SubStoreBanner(tone: .blue, systemImage: "curlybraces") {
            Text(verbatim: kind.sourceDescription)
          }

          VStack(alignment: .leading, spacing: 14) {
            step(1, title: L10n.tr("导出定义"), content: kind.exportStep)
            step(
              2, title: L10n.tr("选择 JSON 文件"), content: L10n.tr("回到新建面板，点击「从 JSON 文件导入」并选择导出的定义文件。")
            )
            step(3, title: L10n.tr("检查结果"), content: L10n.tr("导入完成后会提示成功数量；重名或格式异常的项目不会覆盖现有资源。"))
          }
          .subStoreCard(padding: 16)

          SubStoreBanner(tone: .warn, systemImage: "lock.shield") {
            Text(L10n.tr("仅选择来自可信来源的 JSON。导入前会校验数据结构；处理后的订阅文本、配置下载结果与全量备份不能在此处导入。"))
          }
        }
        .padding(20)
      }
    }
    .frame(minWidth: 480, idealWidth: 520, minHeight: 400, idealHeight: 430)
    .background(SubStorePalette.desk)
    .accessibilityIdentifier("导入说明")
  }

  private func step(_ number: Int, title: String, content: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Text(verbatim: "\(number)")
        .font(SubStoreTypography.facts.weight(.bold))
        .foregroundStyle(SubStorePalette.onAccent)
        .frame(width: 24, height: 24)
        .background(SubStorePalette.control, in: Circle())
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(SubStoreTypography.rowTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(verbatim: content)
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
