import AppKit
import SwiftUI

/// Sub-Store macOS 原生边缘浮卡 App Shell 主窗口壳：
/// - 整窗工作台铺满 `SubStorePalette.sidebar`；
/// - 左侧固定宽 `228pt` 侧边栏（支持 `200ms` 顺滑折叠/展开，绝不随缩放被压扁），选中态使用中性淡灰与深炭黑字；
/// - 右侧主内容区完整包裹于 `12pt .continuous` 圆角纯白/暗色主浮卡，严格执行 `8pt` 边缘留白与发丝描边；
/// - 顶层承载主窗内双栏设置模态弹窗（`⌘,` 或左下角齿轮直达）与全局 `SubStoreToastHost`。
struct MacRootView: View {
  private static var isRunningUnitTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(AppUpdateService.self) private var updateService
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var isSidebarCollapsed = false
  @State private var showsSettingsModal = false
  @State private var settingsInitialSection: MacSettingsSection = .general

  var body: some View {
    @Bindable var backendMenu = appState.backendMenu
    @Bindable var bindableUpdate = updateService

    ZStack(alignment: .bottom) {
      phaseContent
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

      if showsSettingsModal {
        MacSettingsModalOverlay(
          isPresented: $showsSettingsModal,
          initialSection: settingsInitialSection
        )
        .zIndex(800)
      }

      SubStoreToastHost(bottomPadding: 20)
        .zIndex(900)
    }
    .background(SubStorePageBackdrop(fallbackColor: SubStorePalette.solidSidebar))
    .tint(SubStorePalette.controlColor(for: colorScheme, palette: preferences.themePalette))
    .onChange(of: appState.connectionContextID, initial: true) { _, contextID in
      tabStores.bindContext(
        contextID.uuidString,
        client: appState.apiClient,
        profile: appState.currentProfile
      )
      updateService.bindGistTokenContext(
        appState: appState,
        settingsStore: tabStores.settings
      )
    }
    .onChange(of: tabStores.settings.loadState) { _, _ in
      updateService.notifyGistTokenContextChanged()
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
    .onChange(of: tabStores.settings.writeState) { _, state in
      updateService.notifyGistTokenContextChanged()
      if !showsSettingsModal {
        notifications.update(state, channel: "settings.write")
      }
    }
    .task(id: "\(appState.phase == .connected)-\(appState.connectionContextID.uuidString)") {
      guard appState.phase == .connected else { return }
      updateService.checkOnLaunchIfNeeded()
      await tabStores.settings.loadIfNeeded()
    }
    .task {
      guard !Self.isRunningUnitTests else { return }
      await appState.handleMainWindowOpened()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification))
    { _ in
      guard !Self.isRunningUnitTests else { return }
      appState.handleApplicationDidResignActive()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      guard !Self.isRunningUnitTests else { return }
      Task {
        await appState.handleApplicationDidBecomeActive()
      }
    }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
    ) { _ in
      guard !Self.isRunningUnitTests else { return }
      Task {
        await appState.handleSystemDidWake()
      }
    }
    .onChange(of: appState.environment?.supportsTags) { oldValue, newValue in
      guard oldValue == false, newValue == true,
        let baseURL = appState.currentProfile?.baseURL
      else { return }
      let client = appState.apiClient
      let expectedProfileID = appState.currentProfile?.id
      Task {
        if let summary = try? await TagService(client: client).getSummary(baseURL: baseURL),
          appState.currentProfile?.id == expectedProfileID
        {
          tabStores.settings.setTagOrderLocal(summary.tagOrder)
          tabStores.settings.setCustomTagsLocal(summary.customTags)
        }
      }
    }
    .onChange(of: updateService.hasAvailableUpdate, initial: true) { _, hasUpdate in
      appState.hasAvailableUpdate = hasUpdate
    }
    .onChange(of: coordinator.settingsRequestCount) { _, _ in
      if let requestedID = coordinator.consumeRequestedSettingsSection(),
        let section = MacSettingsSection(rawValue: requestedID)
      {
        openSettingsModal(section: section)
      } else {
        openSettingsModal(section: settingsInitialSection)
      }
    }
    .onChange(of: coordinator.selectedSection) { _, _ in
      appState.backendMenu.close()
    }
    .onChange(of: coordinator.target) { _, target in
      if case .connect = target {
        appState.showConnectionSetup()
      } else if case .importedFile(_, .backup) = target {
        openSettingsModal(section: .syncBackup)
      }
    }
    .onChange(of: coordinator.command) { _, command in
      guard let command else { return }
      switch command.kind {
      case .manageBackends:
        coordinator.consumeCommand(command.id)
        appState.backendMenu.showsBackendManagement = true
      case .toggleSidebar:
        coordinator.consumeCommand(command.id)
        toggleSidebar()
      case .create, .refresh:
        break
      }
    }
    .alert(
      L10n.tr("无法打开链接"),
      isPresented: Binding(
        get: { coordinator.errorMessage != nil },
        set: { if !$0 { coordinator.dismissError() } }
      )
    ) {
      Button(L10n.tr("好")) { coordinator.dismissError() }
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
        .environment(\.locale, preferences.effectiveLocale)
    }
    .sheet(isPresented: $backendMenu.showsAddBackend) {
      ConnectionSetupView(mode: .addBackend)
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(\.locale, preferences.effectiveLocale)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 520, idealHeight: 560)
    }
    .sheet(isPresented: $bindableUpdate.showsUpdateSheet) {
      AppUpdateSheetView()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(tabStores)
        .environment(updateService)
        .environment(\.locale, preferences.effectiveLocale)
    }
  }

  // MARK: - 阶段内容分发

  private var splashTransition: AnyTransition {
    reduceMotion
      ? .opacity
      : .asymmetric(
        insertion: .opacity,
        removal: .opacity.combined(with: .scale(scale: 1.04))
      )
  }

  private var mainTransition: AnyTransition {
    reduceMotion
      ? .opacity
      : .asymmetric(
        insertion: .opacity.combined(with: .scale(scale: 0.98)),
        removal: .opacity
      )
  }

  @ViewBuilder
  private var phaseContent: some View {
    ZStack {
      switch appState.rootStage {
      case .main:
        appShellView
          .id(preferences.themeRevision)
          .transition(mainTransition)
          .zIndex(1)

      case .connection:
        ConnectionSetupView(mode: .onboarding)
          .transition(.opacity)
          .zIndex(2)

      case .splash:
        SubStoreLaunchSplashView(backendName: appState.currentProfile?.name)
          .transition(splashTransition)
          .zIndex(3)
      }
    }
    .animation(
      reduceMotion ? nil : SubStoreMetrics.Motion.launchReveal,
      value: appState.rootStage
    )
  }

  // MARK: - 边缘浮卡双栏 App Shell

  private var appShellView: some View {
    HStack(spacing: 0) {
      if !isSidebarCollapsed {
        sidebarColumn
          .frame(width: SubStoreMetrics.Shell.sidebarWidth)
          .frame(maxHeight: .infinity)
          .transition(.move(edge: .leading).combined(with: .opacity))
      }

      mainEdgeSheet
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, SubStoreMetrics.Shell.sheetGap)
        .padding(.trailing, SubStoreMetrics.Shell.sheetGap)
        .padding(.bottom, SubStoreMetrics.Shell.sheetGap)
        .padding(.leading, isSidebarCollapsed ? SubStoreMetrics.Shell.sheetGap : 0)
    }
    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    .ignoresSafeArea(.container, edges: .top)
    .background {
      if !preferences.backdropMode.isThemed {
        SubStorePalette.solidSidebar.ignoresSafeArea()
      }
    }
    .animation(reduceMotion ? nil : SubStoreMetrics.Motion.sidebarEase, value: isSidebarCollapsed)
  }

  private var sidebarColumn: some View {
    VStack(spacing: 0) {
      sidebarTopChrome

      SubStoreBrandNameplate(
        version: updateService.currentVersion,
        availableUpdateVersion: updateService.availableRelease?.version,
        onIconTap: {
          openSettingsModal(section: .appearance)
        },
        onVersionTap: {
          updateService.presentUpdateSheet()
        }
      )
      .padding(.horizontal, 12)
      .padding(.top, 2)
      .padding(.bottom, 10)

      BackendScopeMenu()
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 10)

      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(AppSidebarGroup.allCases) { group in
            VStack(alignment: .leading, spacing: 2) {
              Text(group.title)
                .font(
                  SubStoreTypography.scaled(
                    11.5,
                    preferences.backdropMode.isThemed ? .semibold : .medium,
                    relativeTo: .caption
                  )
                )
                .foregroundStyle(SubStorePalette.ink3)
                .padding(.horizontal, 10)
                .padding(.bottom, 3)

              ForEach(group.sections) { section in
                MacSidebarNavigationItem(
                  section: section,
                  isSelected: coordinator.selectedSection == section,
                  badgeCount: sidebarCount(for: section)
                ) {
                  coordinator.select(section)
                }
              }
            }
          }
        }
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 10)
      }

      SidebarCloudSyncCard(
        store: tabStores.settings,
        onOpenSyncSettings: {
          openSettingsModal(section: .syncBackup)
        },
        onDidDownloadSync: {
          syncBus.notifyAllChanged()
        }
      )
      .padding(.horizontal, 10)
      .padding(.bottom, 8)

      sidebarCompactFooter
    }
    .background {
      if !preferences.backdropMode.isThemed {
        SubStorePalette.solidSidebar
      }
    }
  }

  private var sidebarTopChrome: some View {
    ZStack {
      MacWindowDragRegion()
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      HStack(spacing: 4) {
        Spacer(minLength: SubStoreMetrics.Shell.trafficLightLeadingClearance)

        MacChromeIconButton(
          systemImage: "arrow.clockwise",
          help: L10n.tr("刷新当前页面 (⌘R)"),
          accessibilityLabel: L10n.tr("刷新当前页面")
        ) {
          coordinator.send(.refresh)
        }

        MacChromeIconButton(
          systemImage: "sidebar.left",
          help: L10n.tr("折叠侧边栏 (⌥⌘S)"),
          accessibilityLabel: L10n.tr("折叠侧边栏")
        ) {
          toggleSidebar()
        }
        .accessibilityIdentifier("折叠侧边栏按钮")
      }
      .padding(.trailing, 8)
    }
    .frame(height: SubStoreMetrics.Shell.sidebarTopSafeHeight)
  }

  private var sidebarCompactFooter: some View {
    VStack(spacing: 0) {
      Rectangle()
        .fill(SubStorePalette.lineSubtle)
        .frame(height: SubStoreMetrics.Size.hairline)

      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          // 第 1 行：状态圆点 + 完整后端运行时与版本号（不拼接域名，绝不截断）
          HStack(spacing: 6) {
            Circle()
              .fill(appState.backendStatusColor)
              .frame(width: 6, height: 6)

            Text(verbatim: appState.backendEnvironmentSummary)
              .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
              .foregroundStyle(SubStorePalette.ink2)
              .lineLimit(1)
              .truncationMode(.tail)
              .contentTransition(.numericText())
              .animation(
                reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut,
                value: appState.backendEnvironmentSummary
              )
          }
          .help(footerBackendHelpText)
          .accessibilityIdentifier("侧边栏后端版本信息")

          // 第 2 行：App 版本号 + 发现新版本时醒目可点击更新胶囊
          HStack(spacing: 5) {
            Button {
              updateService.presentUpdateSheet()
            } label: {
              Text(verbatim: "v\(updateService.currentVersion)")
                .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help(L10n.tr("当前应用版本 v%@，点击查看更新详情", updateService.currentVersion))
            .accessibilityIdentifier("侧边栏应用版本号")

            if let release = updateService.availableRelease {
              SidebarUpdatePillButton(version: release.version) {
                updateService.presentUpdateSheet()
              }
            }
          }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

        MacChromeIconButton(
          systemImage: "gearshape",
          help: L10n.tr("设置 (⌘,)"),
          accessibilityLabel: L10n.tr("打开设置"),
          isActive: showsSettingsModal
        ) {
          openSettingsModal(section: settingsInitialSection)
        }
        .accessibilityIdentifier("侧边栏设置入口")
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
    }
  }

  private var footerBackendHelpText: String {
    "\(appState.backendDisplayTitle) · \(appState.backendEnvironmentSummary) · \(appState.backendSummarySubtitle)"
  }

  @ViewBuilder
  private var mainEdgeSheet: some View {
    let cornerRadius = SubStoreMetrics.Shell.sheetCornerRadius
    let sheetShape = RoundedRectangle(
      cornerRadius: cornerRadius,
      style: .continuous
    )
    let isThemed = preferences.backdropMode.isThemed

    if isThemed {
      detailWorkspace
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .subStoreThemedSurface(
          in: sheetShape,
          solidFill: SubStorePalette.solidApp,
          isMainSheet: true,
          allowsNativeGlass: false
        )
        .clipShape(sheetShape)
        .environment(
          \.macShellChrome,
          MacShellChromeContext(
            isSidebarCollapsed: isSidebarCollapsed,
            onToggleSidebar: toggleSidebar
          )
        )
    } else {
      detailWorkspace
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background {
          // 零全屏离屏阴影与零全屏 SwiftUI clipShape：
          // 默认纯色模式下严格沿用原纯色圆角底板 + 极轻量四角遮罩方案，性能与观感零变化。
          sheetShape.fill(SubStorePalette.solidApp)
        }
        .overlay {
          MacEdgeSheetCornerFrame(
            cornerRadius: cornerRadius,
            outerFill: SubStorePalette.solidSidebar,
            borderColor: SubStorePalette.lineSubtle,
            borderWidth: SubStoreMetrics.Size.hairline
          )
          .allowsHitTesting(false)
        }
        .environment(
          \.macShellChrome,
          MacShellChromeContext(
            isSidebarCollapsed: isSidebarCollapsed,
            onToggleSidebar: toggleSidebar
          )
        )
    }
  }

  @ViewBuilder
  private var detailWorkspace: some View {
    VStack(spacing: 0) {
      if let warning = appState.securityWarning {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: warning)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(SubStorePalette.app)
      }

      ZStack {
        switch coordinator.selectedSection {
        case .subscriptions:
          SubscriptionListView()
            .transition(.opacity)
        case .files:
          FileListView()
            .transition(.opacity)
        case .artifacts:
          ArtifactListView()
            .transition(.opacity)
        case .shares:
          ShareListView()
            .transition(.opacity)
        case .archives:
          ArchiveListView()
            .transition(.opacity)
        case .logs:
          LogsView()
            .transition(.opacity)
        case .ageKeys:
          AgeKeyWorkspaceView()
            .transition(.opacity)
        case .iconLibrary:
          IconLibraryWorkspaceView()
            .transition(.opacity)
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
      .animation(
        reduceMotion ? nil : SubStoreMetrics.Motion.pageFade,
        value: coordinator.selectedSection
      )
    }
    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
  }

  // MARK: - 侧栏计数与操作

  private func sidebarCount(for section: AppSection) -> Int? {
    let count: Int? =
      switch section {
      case .subscriptions:
        tabStores.subscriptions.subscriptions.count + tabStores.subscriptions.collections.count
      case .files:
        tabStores.files.files.count
      case .artifacts:
        tabStores.artifacts.artifacts.count
      case .shares:
        tabStores.shares.shares.count
      case .archives:
        tabStores.settings.archiveCount
      case .logs, .ageKeys, .iconLibrary:
        nil
      }
    guard let count, count > 0 else { return nil }
    return count
  }

  private func toggleSidebar() {
    if reduceMotion {
      isSidebarCollapsed.toggle()
    } else {
      withAnimation(SubStoreMetrics.Motion.sidebarEase) {
        isSidebarCollapsed.toggle()
      }
    }
  }

  private func openSettingsModal(section: MacSettingsSection) {
    settingsInitialSection = section
    appState.backendMenu.close()
    if reduceMotion {
      showsSettingsModal = true
    } else {
      withAnimation(SubStoreMetrics.Motion.modalEaseOut) {
        showsSettingsModal = true
      }
    }
  }
}

enum SidebarUpdatePillPolicy {
  nonisolated static let frameInterval: TimeInterval = 1.0 / 20.0
  nonisolated static let cycleDuration: TimeInterval = 2.8

  nonisolated static func shouldAnimate(
    controlActiveState: ControlActiveState,
    isWindowVisible: Bool,
    reduceMotion: Bool,
    isLowPowerMode: Bool
  ) -> Bool {
    controlActiveState == .key
      && isWindowVisible
      && !reduceMotion
      && !isLowPowerMode
  }

  nonisolated static func dotOpacity(for date: Date, animating: Bool) -> Double {
    guard animating else { return 1.0 }
    let seconds = date.timeIntervalSinceReferenceDate
    let remainder = seconds.truncatingRemainder(dividingBy: cycleDuration)
    let normalized = (remainder < 0 ? remainder + cycleDuration : remainder) / cycleDuration
    return 0.7 + 0.3 * cos(normalized * .pi * 2)
  }
}

/// 左下角发现新版本提示胶囊：淡蓝底 + 细小呼吸圆点（仅在前台活跃且可见时以低频 TimelineView 渲染，后台彻底暂停），点击直达更新详情弹窗。
private struct SidebarUpdatePillButton: View {
  let version: String
  let action: () -> Void

  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isWindowVisible = false
  @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

  private var shouldAnimate: Bool {
    SidebarUpdatePillPolicy.shouldAnimate(
      controlActiveState: controlActiveState,
      isWindowVisible: isWindowVisible,
      reduceMotion: reduceMotion,
      isLowPowerMode: isLowPowerMode
    )
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        if shouldAnimate {
          TimelineView(.animation(minimumInterval: SidebarUpdatePillPolicy.frameInterval)) {
            timeline in
            Circle()
              .fill(SubStorePalette.attentionDot)
              .frame(width: 5, height: 5)
              .opacity(SidebarUpdatePillPolicy.dotOpacity(for: timeline.date, animating: true))
          }
        } else {
          Circle()
            .fill(SubStorePalette.attentionDot)
            .frame(width: 5, height: 5)
        }

        Text(L10n.tr("更新 v%@", version))
          .font(SubStoreTypography.scaled(10.5, .medium, relativeTo: .caption2))
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.primaryInk)
          .lineLimit(1)
      }
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(SubStorePalette.primaryBg, in: Capsule())
      .overlay {
        Capsule()
          .strokeBorder(SubStorePalette.primaryBorder, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .buttonStyle(.plain)
    .help(L10n.tr("发现新版本 v%@，点击查看更新内容并安装", version))
    .accessibilityIdentifier("侧边栏新版本提示胶囊")
    .onWindowVisibilityChange { visible in
      isWindowVisible = visible
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
      isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
  }
}

/// 侧边栏单行导航项：高度 `30pt`、圆角 `8pt`、细线 `14pt` 图标 + `13pt` 文字 + 右侧柔和计数；
/// 选中态采用中性淡灰底 `SubStorePalette.selected` + 深炭黑字 `SubStorePalette.ink`。
private struct MacSidebarNavigationItem: View {
  let section: AppSection
  let isSelected: Bool
  let badgeCount: Int?
  let action: () -> Void

  @Environment(AppPreferences.self) private var preferences
  @Environment(\.colorScheme) private var colorScheme
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.menuRow, style: .continuous)
    let isThemed = preferences.backdropMode.isThemed
    let accent = SubStorePalette.controlColor(for: colorScheme, palette: preferences.themePalette)
    let hasColorTheme = preferences.themePalette != .system

    // 方案 A：流光模式下侧栏文字统一用清脆主墨色，图标统一用主题色，计数清晰不发灰；
    // 默认纯色模式下 100% 沿用原始配色。
    let iconColor: Color =
      if isThemed {
        hasColorTheme
          ? (isSelected ? accent : accent.opacity(colorScheme == .dark ? 0.90 : 0.84))
          : (isSelected ? SubStorePalette.ink : SubStorePalette.ink.opacity(0.76))
      } else if isSelected && hasColorTheme {
        accent
      } else {
        isSelected ? SubStorePalette.ink : SubStorePalette.iconInk
      }

    let labelColor: Color =
      if isThemed {
        isSelected ? SubStorePalette.ink : SubStorePalette.ink.opacity(0.90)
      } else {
        isSelected ? SubStorePalette.ink : SubStorePalette.ink2
      }

    let badgeColor: Color =
      if isThemed {
        if isSelected && hasColorTheme {
          accent
        } else {
          SubStorePalette.ink2
        }
      } else {
        isSelected ? SubStorePalette.ink2 : SubStorePalette.faint
      }

    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: section.systemImage)
          .font(SubStoreTypography.icon(14, isSelected ? .medium : .regular))
          .foregroundStyle(iconColor)
          .frame(width: 18, alignment: .center)

        Text(section.title)
          .font(
            SubStoreTypography.scaled(
              13,
              isSelected ? (isThemed ? .semibold : .medium) : .regular,
              relativeTo: .subheadline
            )
          )
          .foregroundStyle(labelColor)
          .lineLimit(1)

        Spacer(minLength: 4)

        if let badgeCount {
          Text(badgeCount, format: .number)
            .font(
              SubStoreTypography.scaled(
                11,
                isSelected && isThemed ? .semibold : .medium,
                relativeTo: .caption2
              )
            )
            .monospacedDigit()
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 4)
        }
      }
      .padding(.horizontal, 9)
      .frame(height: SubStoreMetrics.Shell.sidebarItemHeight)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        if isSelected {
          if isThemed {
            shape.fill(
              colorScheme == .dark
                ? Color.white.opacity(0.16)
                : Color.white.opacity(0.78)
            )
            .overlay {
              shape.strokeBorder(
                accent.opacity(colorScheme == .dark ? 0.36 : 0.30),
                lineWidth: 0.75
              )
            }
          } else {
            shape.fill(SubStorePalette.selected)
          }
        } else if isHovered {
          shape.fill(
            isThemed
              ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.36))
              : SubStorePalette.hover
          )
        }
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
    .accessibilityIdentifier("侧边栏-\(section.rawValue)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// 零全屏离屏渲染 Pass 的主浮卡圆角边框遮罩：
/// 仅在四个 `cornerRadius × cornerRadius` 极小角区绘制反向圆角填充（与外侧 `sidebar` 无缝融合）并叠加发丝描边，
/// 彻底消灭包裹全屏滚动工作区的 SwiftUI `.clipShape` 离屏重算。
private struct MacEdgeSheetCornerFrame: View {
  let cornerRadius: CGFloat
  let outerFill: Color
  let borderColor: Color
  let borderWidth: CGFloat

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    ZStack {
      InverseRoundedCornerShape(cornerRadius: cornerRadius)
        .fill(outerFill, style: FillStyle(eoFill: true))
      shape.strokeBorder(borderColor, lineWidth: borderWidth)
    }
  }
}

private nonisolated struct InverseRoundedCornerShape: Shape {
  let cornerRadius: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.addRect(rect)
    path.addPath(
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
    )
    return path
  }
}

/// 后端管理弹窗容器（响应侧边栏顶部胶囊「管理全部后端」与 `Cmd+Shift+B`）。
private struct BackendManagementSheetContainer: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.tr("后端管理"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("切换、新增、编辑或测试已保存的 Sub-Store 后端实例"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("完成")) {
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
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk, cornerRadius: 14)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 16)
    }
  }
}
