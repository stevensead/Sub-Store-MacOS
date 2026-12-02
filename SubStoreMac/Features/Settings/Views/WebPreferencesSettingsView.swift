import SwiftUI

/// Web 端同步偏好弹窗：完整保留并同步全部后端 Web 前端配置字段，不影响 macOS 原生桌面布局。
struct WebPreferencesSettingsView: View {
  @Environment(\.dismiss) private var dismiss

  let store: SettingsStore
  @Binding var draft: SettingsDraft

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Web 端同步偏好")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("仅同步至后端供浏览器 Web 前端使用，保持跨端设置 100% 兼容")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button("关闭") {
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

      Form {
        Section("Web 简洁模式") {
          Toggle("简洁模式", isOn: $draft.isSimpleMode)
            .toggleStyle(.soft)
          Toggle("简洁模式显示刷新图标", isOn: $draft.isSimpleReicon)
            .toggleStyle(.soft)
          Toggle("简洁模式显示备注", isOn: $draft.isSimpleShowRemark)
            .toggleStyle(.soft)
          Toggle("恢复默认图标", isOn: $draft.isDefaultIcon)
            .toggleStyle(.soft)
        }

        Section("Web 列表与布局") {
          Toggle("右滑呼出操作", isOn: $draft.isLeftRight)
            .toggleStyle(.soft)
          Toggle("折叠订阅项菜单", isOn: $draft.isSubItemMenuFold)
            .toggleStyle(.soft)
          Picker("Web 订阅流量进度样式", selection: $draft.subProgressStyle) {
            ForEach(SubscriptionProgressStyle.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          Picker("窄屏 Web 列表布局", selection: $draft.listPageViewMode) {
            ForEach(ListPageViewMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          Picker(
            "宽屏窄导航列表布局",
            selection: $draft.listPageViewModeInWideScreenNarrowMode
          ) {
            ForEach(ListPageViewMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          Toggle("宽屏使用窄导航", isOn: $draft.useNarrowModeOnWideScreen)
            .toggleStyle(.soft)
        }

        Section("Web 预览与编辑器") {
          Toggle("在页面内预览", isOn: $draft.displayPreviewInWebPage)
            .toggleStyle(.soft)
          Picker("详情页分组", selection: $draft.editorGroupingMode) {
            ForEach(EditorGroupingMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          .accessibilityIdentifier("详情页分组选择")
          Picker("常用配置显示", selection: $draft.editorCommonDisplayMode) {
            ForEach(EditorCommonDisplayMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          Picker("操作按钮密度", selection: $draft.actionButtonsDisplayMode) {
            ForEach(ActionButtonsDisplayMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          Picker("手动订阅区域", selection: $draft.manualSubscriptionsDisplayMode) {
            ForEach(EditorSectionFoldMode.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
        }

        Section("Web 新建与悬浮按钮") {
          Picker("新条目插入位置", selection: $draft.createItemPosition) {
            ForEach(CreateItemPosition.allCases) { value in
              Text(verbatim: value.title).tag(value)
            }
          }
          .accessibilityIdentifier("新条目插入位置选择")
          Toggle("显示悬浮刷新按钮", isOn: $draft.showFloatingRefreshButton)
            .toggleStyle(.soft)
          Toggle("显示悬浮添加按钮", isOn: $draft.showFloatingAddButton)
            .toggleStyle(.soft)
        }

        Section("Web 底部导航栏显隐") {
          Toggle("隐藏 Gist 同步入口", isOn: $draft.hidesGistEntry)
            .toggleStyle(.soft)
          Toggle("隐藏文件入口", isOn: $draft.hidesFilesEntry)
            .toggleStyle(.soft)
          Toggle("隐藏分享入口", isOn: $draft.hidesShareEntry)
            .toggleStyle(.soft)
        }
      }
      .deskForm(.compact, bottomMargin: 20)

      FormBottomActionBar {
        Spacer()
        Button("取消") {
          dismiss()
        }
        .buttonStyle(.secondary(.regular))

        Button {
          Task {
            if await store.saveAppearance(draft) {
              dismiss()
            }
          }
        } label: {
          if isSubmitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label("保存并同步至后端", systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(isSubmitting)
        .accessibilityIdentifier("保存Web端偏好")
      }
    }
    .frame(minWidth: 560, idealWidth: 620, minHeight: 540, idealHeight: 620)
  }
}
