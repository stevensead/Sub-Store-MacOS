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
      case .artifacts, .shares, .archives, .logs, .ageKeys, .iconLibrary:
        MacModulePlaceholderView(section: coordinator.selectedSection)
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

/// Phase 3 / Phase 4 待落地模块的统一桌面风格占位视图（带快捷键与里程碑说明）。
struct MacModulePlaceholderView: View {
  let section: AppSection

  @Environment(AppState.self) private var appState
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.openSettings) private var openSettings

  private var milestoneBadge: String {
    switch section {
    case .files, .artifacts, .shares:
      "Phase 3 规划"
    case .archives, .logs, .ageKeys, .iconLibrary:
      "Phase 4 规划"
    case .subscriptions:
      "Phase 2 已就绪"
    }
  }

  private var moduleDescription: String {
    switch section {
    case .files:
      "将提供本地/远程配置与脚本文件管理、内置 AppKit 语法高亮编辑器及直链导出。"
    case .artifacts:
      "将提供云端同步产物管理、一键触发 Gist 同步任务与构建状态追踪。"
    case .shares:
      "将提供公开分享令牌管理、到期时间控制、二维码与独立分享域名支持。"
    case .archives:
      "将提供订阅/组合/文件归档回收站浏览、一键恢复与永久清理能力。"
    case .logs:
      "将提供后端实时日志流检索、级别筛选与一键导出排查报告。"
    case .ageKeys:
      "将提供 Age 公私钥生成与密钥对管理，辅助加密订阅链路配置。"
    case .iconLibrary:
      "将提供官方图标仓库浏览、关键词检索与一键回填至订阅/文件图标。"
    case .subscriptions:
      "订阅与组合工作台已完整可用。"
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(spacing: 14) {
          SubStoreTile(systemImage: section.systemImage, tone: .blue, size: .large)

          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
              Text(section.title)
                .font(SubStoreTypography.hello)
                .foregroundStyle(SubStorePalette.ink)
              StatusPill(Text(verbatim: milestoneBadge), tone: .blue)
            }
            Text(verbatim: moduleDescription)
              .font(SubStoreTypography.banner)
              .foregroundStyle(SubStorePalette.ink2)
          }
          Spacer()
        }
        .subStoreCard(padding: 20)

        VStack(alignment: .leading, spacing: 12) {
          Text("桌面快捷导航与常用操作")
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)

          SubStoreFlowLayout(horizontalSpacing: 10, verticalSpacing: 10) {
            shortcutPill("⌘1 ~ ⌘8", label: "切换侧边栏分区")
            shortcutPill("⌘N", label: "新建资源")
            shortcutPill("⌘R", label: "刷新列表")
            shortcutPill("⇧⌘B", label: "后端管理")
            shortcutPill("⌘,", label: "偏好设置")
          }

          HStack(spacing: 10) {
            Button {
              coordinator.select(.subscriptions)
            } label: {
              Label("返回订阅工作台", systemImage: "rectangle.stack")
            }
            .buttonStyle(.primary(.regular))

            Button {
              appState.backendMenu.showsBackendManagement = true
            } label: {
              Label("管理后端", systemImage: "server.rack")
            }
            .buttonStyle(.secondary(.regular))

            Button {
              openSettings()
            } label: {
              Label("打开设置", systemImage: "gearshape")
            }
            .buttonStyle(.quiet(.regular))
          }
          .padding(.top, 4)
        }
        .subStoreCard(padding: 20)
      }
      .padding(24)
      .frame(maxWidth: 820, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .center)
    }
    .background(SubStorePalette.desk)
    .navigationTitle(section.title)
    .onChange(of: coordinator.command) { _, command in
      guard let command, coordinator.isActive(section: section) else { return }
      switch command.kind {
      case .create, .refresh:
        coordinator.consumeCommand(command.id)
        notifications.show(
          title: "该模块将在 \(milestoneBadge) 阶段接入完整读写能力",
          kind: .information,
          channel: "module.placeholder"
        )
      case .manageBackends:
        break
      }
    }
  }

  private func shortcutPill(_ shortcut: String, label: String) -> some View {
    HStack(spacing: 6) {
      Text(verbatim: shortcut)
        .font(SubStoreTypography.code)
        .foregroundStyle(SubStorePalette.ink)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
          SubStorePalette.card,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
            .strokeBorder(SubStorePalette.lineStrong, lineWidth: SubStoreMetrics.Size.hairline)
        }
      Text(verbatim: label)
        .font(SubStoreTypography.facts)
        .foregroundStyle(SubStorePalette.ink2)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(
      SubStorePalette.subtle,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
    )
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
