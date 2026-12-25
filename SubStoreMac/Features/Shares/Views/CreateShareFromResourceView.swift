import SwiftUI

/// 从订阅、组合或文件上下文直接发起创建分享的 macOS 弹窗容器。
struct CreateShareFromResourceView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores: AppTabStores?
  @Environment(ResourceSyncBus.self) private var syncBus

  let type: ShareResourceType
  let name: String

  @State private var store = SharesStore()

  var body: some View {
    ZStack {
      switch store.loadState {
      case .idle, .loading:
        MacFormEditorSkeleton(
          showsSegmented: false,
          showsIconCard: false,
          accessibilityLabelText: L10n.tr("正在加载分享配置")
        )
        .frame(minWidth: 660, idealWidth: 740, minHeight: 580, idealHeight: 680)
        .transition(.opacity)

      case .failed(let message):
        VStack(spacing: 16) {
          EmptyStateCard(
            systemImage: "exclamationmark.triangle",
            title: L10n.tr("分享配置加载失败"),
            message: "\(message)",
            tone: .bad,
            actionTitle: L10n.tr("重试"),
            actionSystemImage: "arrow.clockwise"
          ) {
            Task { await store.load(force: true) }
          }
          .frame(maxWidth: 460)

          Button(L10n.tr("关闭")) {
            dismiss()
          }
          .buttonStyle(.secondary(.regular))
        }
        .padding(32)
        .frame(minWidth: 660, idealWidth: 740, minHeight: 580, idealHeight: 680)
        .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
        .transition(.opacity)

      default:
        ShareEditorView(
          route: .createSource(type: type, name: name),
          store: store,
          onClose: { dismiss() },
          onDidMutate: { syncBus.notifySharesChanged() }
        )
        .environment(appState)
        .environment(notifications)
        .environment(syncBus)
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    .tint(SubStorePalette.control)
    .task(id: appState.connectionContextID) {
      store.configure(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL,
        shareBaseURL: appState.currentProfile?.shareBaseURL
      )
      await store.load(force: true)
    }
  }
}
