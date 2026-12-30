import SwiftUI

/// macOS 缓存与日志持久化配置页：管理缓存阈值、各类 TTL、持久日志上限与一键清理后端缓存。
struct CacheSettingsView: View {
  @Environment(AppState.self) private var appState: AppState?
  @Environment(AppPreferences.self) private var preferences: AppPreferences?

  let store: SettingsStore

  @State private var draft = SettingsDraft()
  @State private var showsClearConfirmation = false

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  var body: some View {
    ZStack {
      if store.loadState == .loading {
        ScrollView(.vertical) {
          MacSettingsSkeletonView(
            groupRowCounts: [4, 1, 1],
            showsFooter: false,
            accessibilityLabelText: L10n.tr("正在加载缓存配置")
          )
          .padding(20)
        }
        .scrollDisabled(true)
        .background(SubStorePalette.desk)
        .transition(.opacity)
      } else {
        Form {
          Section {
            numberFieldRow(L10n.tr("缓存阈值（字节）"), placeholder: "1048576", text: $draft.cacheThreshold)
            numberFieldRow(
              L10n.tr("资源缓存 TTL（毫秒）"), placeholder: "300000", text: $draft.resourceCacheTTL)
            numberFieldRow(
              L10n.tr("响应头缓存 TTL（毫秒）"), placeholder: "300000", text: $draft.headersCacheTTL)
            numberFieldRow(
              L10n.tr("脚本缓存 TTL（毫秒）"), placeholder: "300000", text: $draft.scriptCacheTTL)
          } header: {
            Text(L10n.tr("运行时缓存参数"))
          }

          Section {
            numberFieldRow(L10n.tr("最大持久日志条数"), placeholder: "1000", text: $draft.logsMaxCount)
          } header: {
            Text(L10n.tr("后端日志持久化"))
          } footer: {
            Text(L10n.tr("设置为 0 将禁用后端持久日志。"))
          }

          Section {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("刷新 Artifact Store 并清理运行时缓存"))
                  .font(SubStoreTypography.body)
                  .foregroundStyle(SubStorePalette.ink)
                Text(L10n.tr("清理后，下一次订阅预览或拉取将重新请求远程资源并重新计算。"))
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink3)
              }
              Spacer()
              Button(L10n.tr("清理缓存…"), role: .destructive) {
                showsClearConfirmation = true
              }
              .buttonStyle(.danger(.small))
              .disabled(isSubmitting)
              .accessibilityIdentifier("清理后端缓存")
            }
          } header: {
            Text(L10n.tr("缓存维护"))
          }
        }
        .deskForm(.compact, bottomMargin: 28)
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text(
          verbatim: draft.isCacheValid
            ? L10n.tr("缓存与日志参数校验通过")
            : L10n.tr("TTL 必须为正数，日志上限不能为负数")
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(draft.isCacheValid ? SubStorePalette.ink3 : SubStorePalette.warning)

        Spacer()

        Button {
          Task { _ = await store.saveCache(draft) }
        } label: {
          if isSubmitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存缓存配置"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(!draft.isCacheValid || isSubmitting)
        .accessibilityIdentifier("保存缓存配置")
      }
    }
    .sheet(isPresented: $showsClearConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("清理后端缓存"),
        headingIcon: "sparkles",
        subject: SubStoreConfirmSheet.Subject(
          icon: "internaldrive",
          name: L10n.tr("Artifact Store 与运行时缓存"),
          meta: L10n.tr("资源、响应头与脚本缓存")
        ),
        reason: L10n.tr("Artifact Store 会刷新，资源、响应头和脚本缓存将被清空。"),
        confirmTitle: L10n.tr("确认清理"),
        confirmIcon: "trash"
      ) {
        Task {
          if await store.refreshCache() {
            await appState?.refreshEnvironmentSilently(force: true)
          }
        }
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }

  private func numberFieldRow(
    _ title: String,
    placeholder: String,
    text: Binding<String>
  ) -> some View {
    LabeledContent(title) {
      TextField(placeholder, text: text)
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .frame(width: 140)
    }
  }
}
