import SwiftUI

/// 新建订阅向导弹窗（单条远程订阅、单条本地订阅、组合订阅、从 JSON 定义导入）。
struct NewSubscriptionTypeSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var helpKind: ResourceImportHelpKind?

  let onSelect: (SubscriptionsRoute, SubscriptionSource) -> Void
  let onImport: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        SubStoreTile(systemImage: "rectangle.stack.badge.plus", tone: .blue, size: .small)
        VStack(alignment: .leading, spacing: 1) {
          Text(L10n.tr("新建订阅"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("选择创建单条远程/本地订阅、组合订阅，或导入 Sub-Store JSON 定义"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer(minLength: 8)
        Button {
          helpKind = .subscriptions
        } label: {
          Label(L10n.tr("导入说明"), systemImage: "info.circle")
        }
        .buttonStyle(.quiet(.small))
        .accessibilityIdentifier("订阅导入说明")

        Button(L10n.tr("取消")) {
          dismiss()
        }
        .buttonStyle(.secondary(.small))
        .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      VStack(spacing: 0) {
        optionRow(
          title: L10n.tr("单条远程订阅"),
          subtitle: L10n.tr("填写机场或节点托管 URL（支持多行合并、自定义 UA 与流量追踪）"),
          systemImage: "link",
          tone: .blue,
          identifier: "单条远程订阅",
          first: true,
          last: false
        ) {
          onSelect(.create(.subscription), .remote)
        }

        optionRow(
          title: L10n.tr("单条本地订阅"),
          subtitle: L10n.tr("直接粘贴或使用内置代码编辑器维护节点 URI / Base64 / YAML 源码"),
          systemImage: "doc.plaintext",
          tone: .ok,
          identifier: "单条本地订阅",
          first: false,
          last: false
        ) {
          onSelect(.create(.subscription), .local)
        }

        optionRow(
          title: L10n.tr("组合订阅"),
          subtitle: L10n.tr("合并多条单条订阅或按标签动态聚合，并统一编排 14 类节点操作管线"),
          systemImage: SubscriptionResourceKind.collection.icon,
          tone: .attention,
          identifier: "组合订阅",
          first: false,
          last: false
        ) {
          onSelect(.create(.collection), .remote)
        }

        optionRow(
          title: L10n.tr("从 JSON 文件导入"),
          subtitle: L10n.tr("支持 Sub-Store 导出的单条、组合订阅或定义数组 JSON"),
          systemImage: "square.and.arrow.down",
          tone: .violet,
          identifier: "导入",
          first: false,
          last: true
        ) {
          onImport()
        }
      }
      .padding(20)
    }
    .frame(width: 560)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .sheet(item: $helpKind) { kind in
      ResourceImportHelpSheet(kind: kind)
    }
  }

  private func optionRow(
    title: String,
    subtitle: String,
    systemImage: String,
    tone: SubStoreTone,
    identifier: String,
    first: Bool,
    last: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        SubStoreTile(systemImage: systemImage, tone: tone, size: .regular)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(subtitle)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(2)
        }
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(SubStoreTypography.icon(13, .semibold))
          .foregroundStyle(SubStorePalette.faint)
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.formCardInnerHorizontal)
      .padding(.vertical, 12)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(FormCardSlice(first: first, last: last))
    .overlay(alignment: .bottom) {
      if !last {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
          .padding(.leading, 66)
      }
    }
    .accessibilityIdentifier(identifier)
  }
}
