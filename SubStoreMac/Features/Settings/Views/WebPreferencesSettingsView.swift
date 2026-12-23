import SwiftUI

/// Web 端同步偏好弹窗：完整保留并同步全部后端 Web 前端配置字段，不影响 macOS 原生桌面布局。
struct WebPreferencesSettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppPreferences.self) private var preferences: AppPreferences?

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
          Text(L10n.tr("Web 端同步偏好"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("仅同步至后端供浏览器 Web 前端使用，保持跨端设置 100% 兼容"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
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

      ZStack {
        if store.loadState == .loading {
          ScrollView(.vertical) {
            MacSettingsSkeletonView(
              groupRowCounts: [4, 4],
              showsFooter: false,
              accessibilityLabelText: L10n.tr("正在加载 Web 端同步偏好")
            )
            .padding(20)
          }
          .scrollDisabled(true)
          .background(SubStorePalette.desk)
          .transition(.opacity)
        } else {
          Form {
            Section(L10n.tr("Web 简洁模式")) {
              Toggle(L10n.tr("简洁模式"), isOn: $draft.isSimpleMode)
                .toggleStyle(.soft)
              Toggle(L10n.tr("简洁模式显示刷新图标"), isOn: $draft.isSimpleReicon)
                .toggleStyle(.soft)
              Toggle(L10n.tr("简洁模式显示备注"), isOn: $draft.isSimpleShowRemark)
                .toggleStyle(.soft)
              Toggle(L10n.tr("恢复默认图标"), isOn: $draft.isDefaultIcon)
                .toggleStyle(.soft)
            }

            Section(L10n.tr("Web 列表与布局")) {
              Toggle(L10n.tr("右滑呼出操作"), isOn: $draft.isLeftRight)
                .toggleStyle(.soft)
              Toggle(L10n.tr("折叠订阅项菜单"), isOn: $draft.isSubItemMenuFold)
                .toggleStyle(.soft)
              SubStoreMenuSelectRow(
                L10n.tr("Web 订阅流量进度样式"),
                selection: $draft.subProgressStyle,
                options: SubscriptionProgressStyle.allCases,
                optionLabel: \.title
              )
              SubStoreMenuSelectRow(
                L10n.tr("窄屏 Web 列表布局"),
                selection: $draft.listPageViewMode,
                options: ListPageViewMode.allCases,
                optionLabel: \.title
              )
              SubStoreMenuSelectRow(
                L10n.tr("宽屏窄导航列表布局"),
                selection: $draft.listPageViewModeInWideScreenNarrowMode,
                options: ListPageViewMode.allCases,
                optionLabel: \.title
              )
              Toggle(L10n.tr("宽屏使用窄导航"), isOn: $draft.useNarrowModeOnWideScreen)
                .toggleStyle(.soft)
            }

            Section(L10n.tr("Web 预览与编辑器")) {
              Toggle(L10n.tr("在页面内预览"), isOn: $draft.displayPreviewInWebPage)
                .toggleStyle(.soft)
              SubStoreMenuSelectRow(
                L10n.tr("详情页分组"),
                selection: $draft.editorGroupingMode,
                options: EditorGroupingMode.allCases,
                optionLabel: \.title
              )
              .accessibilityIdentifier("详情页分组选择")
              SubStoreMenuSelectRow(
                L10n.tr("常用配置显示"),
                selection: $draft.editorCommonDisplayMode,
                options: EditorCommonDisplayMode.allCases,
                optionLabel: \.title
              )
              SubStoreMenuSelectRow(
                L10n.tr("操作按钮密度"),
                selection: $draft.actionButtonsDisplayMode,
                options: ActionButtonsDisplayMode.allCases,
                optionLabel: \.title
              )
              SubStoreMenuSelectRow(
                L10n.tr("手动订阅区域"),
                selection: $draft.manualSubscriptionsDisplayMode,
                options: EditorSectionFoldMode.allCases,
                optionLabel: \.title
              )
            }

            Section(L10n.tr("Web 新建与悬浮按钮")) {
              SubStoreMenuSelectRow(
                L10n.tr("新条目插入位置"),
                selection: $draft.createItemPosition,
                options: CreateItemPosition.allCases,
                optionLabel: \.title
              )
              .accessibilityIdentifier("新条目插入位置选择")
              Toggle(L10n.tr("显示悬浮刷新按钮"), isOn: $draft.showFloatingRefreshButton)
                .toggleStyle(.soft)
              Toggle(L10n.tr("显示悬浮添加按钮"), isOn: $draft.showFloatingAddButton)
                .toggleStyle(.soft)
            }

            Section(L10n.tr("Web 底部导航栏显隐")) {
              Toggle(L10n.tr("隐藏 Gist 同步入口"), isOn: $draft.hidesGistEntry)
                .toggleStyle(.soft)
              Toggle(L10n.tr("隐藏文件入口"), isOn: $draft.hidesFilesEntry)
                .toggleStyle(.soft)
              Toggle(L10n.tr("隐藏分享入口"), isOn: $draft.hidesShareEntry)
                .toggleStyle(.soft)
            }
          }
          .deskForm(.compact, bottomMargin: 20)
          .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) {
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
            Label(L10n.tr("保存并同步至后端"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(isSubmitting)
        .accessibilityIdentifier("保存Web端偏好")
      }
    }
    .frame(minWidth: 560, idealWidth: 620, minHeight: 540, idealHeight: 620)
    .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
  }
}
