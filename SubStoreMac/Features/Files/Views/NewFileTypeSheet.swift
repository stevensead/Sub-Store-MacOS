import SwiftUI

/// 新建文件向导弹窗（普通文件、Mihomo 配置、从 JSON 文件导入）。
struct NewFileTypeSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var helpKind: ResourceImportHelpKind?

  let onSelect: (FilesRoute) -> Void
  let onImport: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        SubStoreTile(systemImage: "doc.badge.plus", tone: .blue, size: .small)
        VStack(alignment: .leading, spacing: 1) {
          Text("新建文件")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("创建普通配置文件、Mihomo Profile 模板或导入 Sub-Store JSON 定义")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer(minLength: 8)
        Button {
          helpKind = .files
        } label: {
          Label("导入说明", systemImage: "info.circle")
        }
        .buttonStyle(.quiet(.small))
        .accessibilityIdentifier("文件导入说明")

        Button("取消") {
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
          title: "普通文件",
          subtitle: "规则集、Surge / Quantumult X / Sing-Box 配置模板或远程文本文件",
          systemImage: "doc.text",
          tone: .blue,
          identifier: "普通文件",
          first: true,
          last: false
        ) {
          onSelect(.create(.regular))
        }

        optionRow(
          title: "Mihomo 配置 (Profile)",
          subtitle: "基于单条/组合订阅或远程模板动态生成 Clash Meta / Mihomo 配置",
          systemImage: "slider.horizontal.3",
          tone: .attention,
          identifier: "Mihomo 配置",
          first: false,
          last: false
        ) {
          onSelect(.create(.mihomo))
        }

        optionRow(
          title: "从 JSON 文件导入",
          subtitle: "支持 Sub-Store 导出的普通文件、Mihomo 配置或数组 JSON 定义",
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
    title: LocalizedStringKey,
    subtitle: LocalizedStringKey,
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
