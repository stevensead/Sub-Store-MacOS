import SwiftUI

/// macOS 独立 `Settings` 窗口（`Cmd+,`）：
/// 采用原生 5 分栏 `TabView`（常规与外观、后端管理、同步与备份、请求与缓存、关于），
/// 自动绑定当前后端 `SettingsStore`，提供完整后端配置读写、Gist 云同步与原生本地 JSON 备份恢复。
struct MacSettingsWindowView: View {
  enum Tab: Hashable {
    case general
    case backends
    case syncBackup
    case requestCache
    case about
  }

  enum RequestCachePane: String, CaseIterable, Identifiable {
    case request
    case cache

    var id: Self { self }

    var title: String {
      switch self {
      case .request: "请求与并发"
      case .cache: "缓存与日志"
      }
    }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores

  private var store: SettingsStore { tabStores.settings }

  @State private var selectedTab: Tab = .general
  @State private var requestCachePane: RequestCachePane = .request
  @State private var incomingBackupURL: URL?

  var body: some View {
    ZStack(alignment: .bottom) {
      TabView(selection: $selectedTab) {
        AppearanceSettingsView(store: store)
          .tabItem {
            Label("常规与外观", systemImage: "paintbrush")
          }
          .tag(Tab.general)

        BackendManagementView(presentedInSheet: false)
          .tabItem {
            Label("后端管理", systemImage: "server.rack")
          }
          .tag(Tab.backends)

        GitHubSettingsView(
          store: store,
          incomingBackupURL: incomingBackupURL,
          onConsumeIncomingBackup: { incomingBackupURL = nil }
        )
        .tabItem {
          Label("同步与备份", systemImage: "icloud.and.arrow.up")
        }
        .tag(Tab.syncBackup)

        requestCacheTab
          .tabItem {
            Label("请求与缓存", systemImage: "network")
          }
          .tag(Tab.requestCache)

        AboutView()
          .tabItem {
            Label("关于", systemImage: "info.circle")
          }
          .tag(Tab.about)
      }
      .frame(width: 720, height: 580)

      SubStoreToastHost(bottomPadding: 54)
    }
    .tint(SubStorePalette.control)
    .onChange(of: store.writeState) { _, state in
      notifications.update(state, channel: "settings.write")
    }
    .task(id: appState.connectionContextID) {
      store.bindContext(
        appState.connectionContextID.uuidString,
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL,
        profileID: appState.currentProfile?.id
      )
      await store.loadIfNeeded()
    }
    .onChange(of: coordinator.target, initial: true) { _, target in
      handleIncomingBackupTarget(target)
    }
  }

  private var requestCacheTab: some View {
    VStack(spacing: 0) {
      HStack {
        SubStoreSegmented(
          selection: $requestCachePane,
          options: RequestCachePane.allCases
        ) { pane in
          Text(verbatim: pane.title)
        }
        .frame(maxWidth: 320)
        Spacer()
        Button {
          Task { await store.load(force: true) }
        } label: {
          Label("刷新远端配置", systemImage: "arrow.clockwise")
        }
        .buttonStyle(.secondary(.small))
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      switch requestCachePane {
      case .request:
        RequestSettingsView(store: store)
      case .cache:
        CacheSettingsView(store: store)
      }
    }
    .background(SubStorePalette.desk)
  }

  private func handleIncomingBackupTarget(_ target: DeepLinkTarget?) {
    guard case .importedFile(let url, .backup) = target else { return }
    selectedTab = .syncBackup
    incomingBackupURL = url
    coordinator.consumeTarget { $0 == target }
  }
}
