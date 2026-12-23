import SwiftUI

/// macOS 图标库选择器弹窗（供订阅、文件、同步产物、分享编辑器一键回填图标 URL）。
struct IconLibraryPickerSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  @Binding var iconURL: String

  @State private var store = IconLibraryStore()
  @State private var showsCustomCollectionBar = false

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.tr("从图标库选择"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("单击任意图标立即回填图标链接，支持切换内置或自定义图标集"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }

        Spacer()

        Button {
          withAnimation(.snappy(duration: 0.2)) {
            showsCustomCollectionBar.toggle()
          }
        } label: {
          Label(L10n.tr("自定义源"), systemImage: "link.badge.plus")
        }
        .buttonStyle(.secondary(.small))

        if !iconURL.isEmpty {
          Button(L10n.tr("清除已选图标")) {
            iconURL = ""
            dismiss()
          }
          .buttonStyle(.quiet(.small))
        }

        Button(L10n.tr("关闭")) {
          dismiss()
        }
        .buttonStyle(.secondary(.small))
        .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      HStack(spacing: 10) {
        SubStoreSearchField(L10n.tr("搜索图标名称"), text: $bindableStore.searchText, raised: true)
          .accessibilityIdentifier("搜索图标")
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.top, 10)
      .background(SubStorePalette.card.opacity(0.65))

      IconLibraryCollectionBar(
        store: store,
        showsCustomCollectionBar: $showsCustomCollectionBar
      )

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      IconLibraryGridContent(store: store, isPickerMode: true) { item in
        iconURL = item.url
        notifications.show(
          title: L10n.tr("已选用「%@」图标", item.name),
          kind: .success,
          channel: "iconlibrary.pick"
        )
        dismiss()
      }
    }
    .frame(minWidth: 680, idealWidth: 780, minHeight: 540, idealHeight: 620)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .task {
      store.configure(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL
      )
      await store.loadInitial()
    }
  }
}
