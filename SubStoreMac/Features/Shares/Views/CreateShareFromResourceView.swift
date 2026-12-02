import SwiftUI

/// 从订阅、组合或文件上下文直接发起创建分享的 macOS 弹窗容器。
struct CreateShareFromResourceView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let type: ShareResourceType
  let name: String

  @State private var store = SharesStore()

  var body: some View {
    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载分享配置…")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink2)
        }
        .frame(minWidth: 660, idealWidth: 740, minHeight: 580, idealHeight: 680)
        .background(SubStorePalette.desk)

      case .failed(let message):
        VStack(spacing: 16) {
          EmptyStateCard(
            systemImage: "exclamationmark.triangle",
            title: "分享配置加载失败",
            message: "\(message)",
            tone: .bad,
            actionTitle: "重试",
            actionSystemImage: "arrow.clockwise"
          ) {
            Task { await store.load(force: true) }
          }
          .frame(maxWidth: 460)

          Button("关闭") {
            dismiss()
          }
          .buttonStyle(.secondary(.regular))
        }
        .padding(32)
        .frame(minWidth: 660, idealWidth: 740, minHeight: 580, idealHeight: 680)
        .background(SubStorePalette.desk)

      default:
        ShareEditorView(
          route: .createSource(type: type, name: name),
          store: store,
          onClose: { dismiss() },
          onDidMutate: { syncBus.notifySharesChanged() }
        )
        .environment(appState)
        .environment(notifications)
      }
    }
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
