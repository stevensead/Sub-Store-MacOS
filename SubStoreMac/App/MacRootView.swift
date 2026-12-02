import SwiftUI

/// Sub-Store macOS 正式主窗口壳：
/// - 响应 `AppState.phase`（启动探测 / 首次引导连接 / 已连接双栏主界面）
/// - 双栏 `NavigationSplitView`：左侧 210–280pt 边栏（顶部多后端胶囊、8 业务分区、底部设置入口）+ 右侧内容区
/// - 全局挂载 `SubStoreToastHost`（含归档删除 Undo 撤销闭环）、`ResourceSyncBus` 跨模块刷新与 `Cmd+Shift+B` 后端管理弹窗。
struct MacRootView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(\.openSettings) private var openSettings

  var body: some View {
    @Bindable var backendMenu = appState.backendMenu

    ZStack(alignment: .bottom) {
      phaseContent
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      SubStoreToastHost(bottomPadding: 20)
        .zIndex(900)
    }
    .tint(SubStorePalette.control)
    .onChange(of: appState.connectionContextID, initial: true) { _, contextID in
      tabStores.bindContext(
        contextID.uuidString,
        client: appState.apiClient,
        profile: appState.currentProfile
      )
    }
    .onChange(of: syncBus.subscriptionsRevision) { _, _ in
      tabStores.handleSubscriptionsChanged(source: syncBus.lastSubscriptionsSource)
    }
    .onChange(of: syncBus.filesRevision) { _, _ in
      tabStores.handleFilesChanged(source: syncBus.lastFilesSource)
    }
    .onChange(of: syncBus.artifactsRevision) { _, _ in
      tabStores.handleArtifactsChanged(source: syncBus.lastArtifactsSource)
    }
    .onChange(of: syncBus.sharesRevision) { _, _ in
      tabStores.handleSharesChanged(source: syncBus.lastSharesSource)
    }
    .onChange(of: coordinator.settingsRequestCount) { _, _ in
      openSettings()
    }
    .onChange(of: coordinator.selectedSection) { _, _ in
      appState.backendMenu.close()
    }
    .onChange(of: coordinator.target) { _, target in
      if case .connect = target {
        appState.showConnectionSetup()
      }
    }
    .onChange(of: coordinator.command) { _, command in
      guard let command, command.kind == .manageBackends else { return }
      coordinator.consumeCommand(command.id)
      appState.backendMenu.showsBackendManagement = true
    }
    .alert(
      "无法打开链接",
      isPresented: Binding(
        get: { coordinator.errorMessage != nil },
        set: { if !$0 { coordinator.dismissError() } }
      )
    ) {
      Button("好") { coordinator.dismissError() }
    } message: {
      Text(coordinator.errorMessage ?? "")
    }
    .sheet(isPresented: $backendMenu.showsBackendManagement) {
      BackendManagementSheetContainer()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
    }
    .sheet(isPresented: $backendMenu.showsAddBackend) {
      ConnectionSetupView(mode: .addBackend)
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 520, idealHeight: 560)
    }
  }

  @ViewBuilder
  private var phaseContent: some View {
    switch appState.phase {
    case .booting:
      VStack(spacing: 12) {
        ProgressView()
          .controlSize(.regular)
        Text("正在载入 Sub-Store 后端连接…")
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink2)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(SubStorePalette.desk)

    case .needsConnection, .connecting, .failed:
      ConnectionSetupView(mode: .onboarding)

    case .connected:
      connectedSplitView
    }
  }

  private var connectedSplitView: some View {
    @Bindable var bindableCoordinator = coordinator

    return NavigationSplitView {
      List(selection: $bindableCoordinator.selectedSection) {
        ForEach(AppSidebarGroup.allCases) { group in
          Section(group.title) {
            ForEach(group.sections) { section in
              Label(section.title, systemImage: section.systemImage)
                .tag(section)
                .accessibilityIdentifier("侧边栏-\(section.rawValue)")
            }
          }
        }
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 210, ideal: 236, max: 280)
      .safeAreaInset(edge: .top, spacing: 0) {
        VStack(spacing: 0) {
          BackendScopeMenu()
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)

          Rectangle()
            .fill(SubStorePalette.line)
            .frame(height: SubStoreMetrics.Size.hairline)
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        sidebarFooter
      }
    } detail: {
      detailWorkspace
    }
  }

  private var sidebarFooter: some View {
    VStack(spacing: 0) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      HStack(spacing: 8) {
        SettingsLink {
          HStack(spacing: 7) {
            Image(systemName: "gearshape")
              .font(SubStoreTypography.icon(13.5, .medium))
              .foregroundStyle(SubStorePalette.iconInk)
            Text("设置")
              .font(SubStoreTypography.facts.weight(.medium))
              .foregroundStyle(SubStorePalette.ink)
            Spacer(minLength: 4)
            Text(verbatim: "⌘,")
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)
          }
          .padding(.horizontal, 8)
          .padding(.vertical, 6)
          .background(
            SubStorePalette.hover.opacity(0.6),
            in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallTile, style: .continuous)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("侧边栏设置入口")
      }
      .padding(.horizontal, 10)
      .padding(.top, 8)
      .padding(.bottom, 4)

      HStack(spacing: 6) {
        Circle()
          .fill(appState.backendStatusColor)
          .frame(width: 6, height: 6)
        Text(verbatim: appState.backendSummarySubtitle)
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
          .truncationMode(.middle)
        Spacer(minLength: 2)
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 10)
    }
    .background(SubStorePalette.card.opacity(0.55))
  }

  @ViewBuilder
  private var detailWorkspace: some View {
    Group {
      switch coordinator.selectedSection {
      case .subscriptions:
        SubscriptionListView()
      case .files:
        FileListView()
      case .artifacts:
        ArtifactListView()
      case .shares:
        ShareListView()
      case .archives:
        ArchiveListView()
      case .logs:
        LogsView()
      case .ageKeys:
        AgeKeyWorkspaceView()
      case .iconLibrary:
        IconLibraryWorkspaceView()
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      if let warning = appState.securityWarning {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: warning)
        }
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(SubStorePalette.app)
      }
    }
  }
}

/// 后端管理弹窗容器（响应侧边栏顶部胶囊「管理全部后端」与 `Cmd+Shift+B`）。
private struct BackendManagementSheetContainer: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("后端管理")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("切换、新增、编辑或测试已保存的 Sub-Store 后端实例")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button("完成") {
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

      BackendManagementView(presentedInSheet: true)
    }
    .frame(minWidth: 620, idealWidth: 680, minHeight: 480, idealHeight: 540)
    .background(SubStorePalette.desk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 16)
    }
  }
}
