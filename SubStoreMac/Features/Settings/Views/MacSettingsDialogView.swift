import AppKit
import SwiftUI

/// 双栏设置视图的承载方式：主窗口内模态弹窗或独立 macOS `Settings` 窗口。
enum MacSettingsPresentationMode: Equatable, Sendable {
  case modal
  case window
}

/// 主窗口顶层模态设置覆盖层：
/// - 半透明 `scrim` 遮罩 + 点击外部遮罩或按 `Esc` 关闭；
/// - 自适应尺寸 `min(960, 窗宽 - 56) × min(700, 窗高 - 72)`，圆角 `16pt .continuous`，`0.5pt lineStrong` 外描边 + 柔影；
/// - `220ms` 轻微缩放淡入淡出，遵循系统 `accessibilityReduceMotion`。
struct MacSettingsModalOverlay: View {
  @Binding var isPresented: Bool
  var initialSection: MacSettingsSection = .general

  @Environment(AppPreferences.self) private var preferences
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var isAppeared = false
  @State private var escapeMonitor: Any?

  private var isPureLiquidGlass: Bool {
    preferences.backdropMode.isThemed
      && preferences.cardMaterial == .liquidGlass
      && !reduceTransparency
  }

  var body: some View {
    GeometryReader { proxy in
      let dialogSize = SubStoreMetrics.Shell.settingsModalSize(forWindowSize: proxy.size)
      let dialogShape = RoundedRectangle(
        cornerRadius: SubStoreMetrics.Shell.settingsDialogCornerRadius,
        style: .continuous
      )

      ZStack {
        SubStorePalette.scrim
          .ignoresSafeArea()
          .opacity(isAppeared ? 1 : 0)
          .onTapGesture {
            closeModal()
          }
          .accessibilityAddTraits(.isButton)
          .accessibilityLabel(L10n.tr("关闭设置弹窗"))

        MacSettingsDialogView(
          presentation: .modal,
          initialSection: initialSection,
          onClose: closeModal
        )
        .frame(width: dialogSize.width, height: dialogSize.height)
        .modifier(
          MacSettingsModalSurfaceModifier(
            shape: dialogShape,
            isPureLiquidGlass: isPureLiquidGlass
          )
        )
        .shadow(color: SubStorePalette.raisePopoverDeepShadow, radius: 24, x: 0, y: 14)
        .shadow(color: SubStorePalette.raisePopoverMidShadow, radius: 5, x: 0, y: 2)
        .scaleEffect(isAppeared || reduceMotion ? 1 : 0.97)
        .opacity(isAppeared ? 1 : 0)
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .onAppear {
      if reduceMotion {
        isAppeared = true
      } else {
        withAnimation(SubStoreMetrics.Motion.modalEaseOut) {
          isAppeared = true
        }
      }
      installEscapeMonitor()
    }
    .onDisappear {
      removeEscapeMonitor()
    }
    .onKeyPress(.escape) {
      closeModal()
      return .handled
    }
    .accessibilityIdentifier("主窗口双栏设置弹窗")
  }

  private func installEscapeMonitor() {
    guard escapeMonitor == nil else { return }
    escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard event.keyCode == 53 else { return event }
      // 若当前存在二级子 Sheet，把 Esc 留给子 Sheet 关闭
      if NSApp.keyWindow?.attachedSheet != nil {
        return event
      }
      Task { @MainActor in
        closeModal()
      }
      return nil
    }
  }

  private func removeEscapeMonitor() {
    if let monitor = escapeMonitor {
      NSEvent.removeMonitor(monitor)
      escapeMonitor = nil
    }
  }

  private func closeModal() {
    removeEscapeMonitor()
    if reduceMotion {
      isPresented = false
      return
    }
    withAnimation(SubStoreMetrics.Motion.modalEaseOut) {
      isAppeared = false
    }
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(210))
      isPresented = false
    }
  }
}

/// 保持 `MacSettingsDialogView` 身份恒定的模态外壳表面修饰器：
/// 切换纯色默认 / 静谧渐变 / 缓流渐变 / 四档材质时仅更新外层背景与描边，
/// 绝不重建内部 `MacSettingsDialogView`（确保停留在原设置页与原滚动位置）。
private struct MacSettingsModalSurfaceModifier<S: InsettableShape>: ViewModifier {
  let shape: S
  let isPureLiquidGlass: Bool

  func body(content: Content) -> some View {
    // 先按 dialogShape 裁切弹窗内部内容与双栏底色（彻底消除四周直角），
    // 再于外层绘制流光/液态玻璃背景与发丝描边，既保持原生玻璃折射边无损，又维持恒定结构身份。
    content
      .clipShape(shape)
      .background {
        if !isPureLiquidGlass {
          SubStorePageBackdrop(fallbackColor: SubStorePalette.solidApp)
            .clipShape(shape)
        }
      }
      .subStoreThemedSurface(
        in: shape,
        solidFill: Color.clear,
        isMainSheet: false,
        allowsNativeGlass: isPureLiquidGlass
      )
      .overlay {
        if !isPureLiquidGlass {
          shape.strokeBorder(
            SubStorePalette.lineStrong,
            lineWidth: SubStoreMetrics.Size.hairline
          )
          .allowsHitTesting(false)
        }
      }
  }
}

/// 统一双栏桌面设置视图（主窗口模态弹窗与系统 `Settings` 场景共用同一实现）：
/// - 左侧固定宽 `232pt` 导航栏（标题 + `⌘F` 实时搜索 + 客户端分组 + 「当前后端」作用域切换器 + 远端后端分组 + 关于）；
/// - 右侧纯白/暗色内容主区（右上角固定 `×` 关闭按钮，正文居中 `maxWidth: 640pt`，内边距 `top: 36, horizontal: 32, bottom: 44`）。
struct MacSettingsDialogView: View {
  let presentation: MacSettingsPresentationMode
  var initialSection: MacSettingsSection = .general
  var onClose: (() -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores

  @State private var selectedSection: MacSettingsSection
  @State private var searchQuery = ""
  @State private var selectedBackendID: UUID?
  @State private var alternateBackendStore = SettingsStore()
  @State private var incomingBackupURL: URL?
  @FocusState private var isSearchFocused: Bool

  init(
    presentation: MacSettingsPresentationMode,
    initialSection: MacSettingsSection = .general,
    onClose: (() -> Void)? = nil
  ) {
    self.presentation = presentation
    self.initialSection = initialSection
    self.onClose = onClose
    _selectedSection = State(initialValue: initialSection)
  }

  private var searchResult: MacSettingsSearchResult {
    MacSettingsSearchCatalog.search(searchQuery)
  }

  private var scopedProfile: BackendProfile? {
    if let selectedBackendID,
      let matched = appState.profiles.first(where: { $0.id == selectedBackendID })
    {
      return matched
    }
    return appState.currentProfile ?? appState.profiles.first
  }

  private var isUsingActiveBackendStore: Bool {
    guard let scopedProfile else { return true }
    return scopedProfile.id == appState.currentProfile?.id
  }

  private var activeSettingsStore: SettingsStore {
    isUsingActiveBackendStore ? tabStores.settings : alternateBackendStore
  }

  private var scopedStoreTaskKey: String {
    let profilePart = scopedProfile?.id.uuidString ?? "none"
    let contextPart = appState.connectionContextID.uuidString
    return "\(contextPart)-\(profilePart)"
  }

  var body: some View {
    let _ = preferences.themeRevision
    let isThemed = preferences.backdropMode.isThemed
    let isLiquidGlass = isThemed && preferences.cardMaterial == .liquidGlass

    HStack(spacing: 0) {
      navigationSidebar
        .frame(width: SubStoreMetrics.Shell.settingsNavWidth)
        .frame(maxHeight: .infinity)
        .background {
          if isThemed {
            Color.clear
          } else {
            SubStorePalette.solidSidebar
          }
        }
        .overlay(alignment: .trailing) {
          Rectangle()
            .fill(SubStorePalette.lineSubtle)
            .frame(width: SubStoreMetrics.Size.hairline)
        }

      detailPane
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          if isLiquidGlass {
            Color.clear
          } else if isThemed {
            Rectangle()
              .fill(.ultraThinMaterial)
              .overlay(SubStorePalette.solidApp.opacity(0.62))
          } else {
            SubStorePalette.solidApp
          }
        }
    }
    .background {
      if presentation == .window {
        SubStorePageBackdrop(fallbackColor: SubStorePalette.solidSidebar)
      }
    }
    .background {
      // 隐藏快捷键触发器：⌘F 聚焦左侧搜索框
      Button("") {
        isSearchFocused = true
      }
      .keyboardShortcut("f", modifiers: .command)
      .opacity(0)
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
    }
    .onChange(of: initialSection) { _, newValue in
      selectedSection = newValue
    }
    .onChange(of: appState.currentProfile?.id, initial: true) { _, currentID in
      if selectedBackendID == nil
        || !appState.profiles.contains(where: { $0.id == selectedBackendID })
      {
        selectedBackendID = currentID ?? appState.profiles.first?.id
      }
    }
    .onChange(of: searchQuery) { _, newValue in
      let result = MacSettingsSearchCatalog.search(newValue)
      if result.isSearching,
        !result.matchingSections.contains(selectedSection),
        let firstMatch = MacSettingsSection.allCases.first(where: {
          result.matchingSections.contains($0)
        })
      {
        selectedSection = firstMatch
      }
    }
    .onChange(of: activeSettingsStore.writeState) { _, state in
      notifications.update(state, channel: "settings.write")
    }
    .task(id: scopedStoreTaskKey) {
      await syncScopedSettingsStore()
    }
    .onChange(of: coordinator.target, initial: true) { _, target in
      handleIncomingBackupTarget(target)
    }
    .environment(\.locale, preferences.effectiveLocale)
  }

  // MARK: - 左侧固定 232pt 导航栏

  private var navigationSidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      if presentation == .window {
        Color.clear
          .frame(height: 22)
          .background(MacWindowDragRegion())
      }

      Text(L10n.tr("设置"))
        .font(SubStoreTypography.scaled(14, .semibold, relativeTo: .headline))
        .foregroundStyle(SubStorePalette.ink)
        .padding(.horizontal, 16)
        .padding(.top, presentation == .modal ? 16 : 6)
        .padding(.bottom, 10)

      settingsSearchField
        .padding(.horizontal, 12)
        .padding(.bottom, 10)

      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          // 客户端分组
          VStack(alignment: .leading, spacing: 2) {
            ForEach(MacSettingsSidebarGroup.client.sections) { section in
              navItem(section)
            }
          }

          sidebarDivider

          // 当前后端作用域切换器
          backendScopePicker
            .padding(.horizontal, 4)
            .padding(.top, 4)
            .padding(.bottom, 8)

          // 当前后端分组
          VStack(alignment: .leading, spacing: 2) {
            ForEach(MacSettingsSidebarGroup.backend.sections) { section in
              navItem(section)
            }
          }

          sidebarDivider

          // 关于分组
          VStack(alignment: .leading, spacing: 2) {
            ForEach(MacSettingsSidebarGroup.about.sections) { section in
              navItem(section)
            }
          }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
      }
    }
  }

  private var settingsSearchField: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    return HStack(spacing: 7) {
      Image(systemName: "magnifyingglass")
        .font(SubStoreTypography.icon(12.5, .medium))
        .foregroundStyle(isSearchFocused ? SubStorePalette.ink2 : SubStorePalette.faint)

      TextField(L10n.tr("搜索设置"), text: $searchQuery)
        .textFieldStyle(.plain)
        .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
        .foregroundStyle(SubStorePalette.ink)
        .focused($isSearchFocused)
        .accessibilityIdentifier("设置搜索输入框")

      if !searchQuery.isEmpty {
        Button {
          searchQuery = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(SubStoreTypography.icon(13, .medium))
            .foregroundStyle(SubStorePalette.faint)
        }
        .buttonStyle(.plain)
        .help(L10n.tr("清除搜索"))
      } else {
        Text(verbatim: "⌘F")
          .font(SubStoreTypography.scaled(11, .medium, relativeTo: .caption2))
          .foregroundStyle(SubStorePalette.faint)
          .padding(.horizontal, 5)
          .padding(.vertical, 2)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
          )
      }
    }
    .padding(.horizontal, 9)
    .frame(height: 32)
    .background(SubStorePalette.card, in: shape)
    .overlay {
      shape.strokeBorder(
        isSearchFocused ? SubStorePalette.control.opacity(0.6) : SubStorePalette.line,
        lineWidth: isSearchFocused ? 1 : SubStoreMetrics.Size.hairline
      )
    }
  }

  private var sidebarDivider: some View {
    Rectangle()
      .fill(SubStorePalette.lineSubtle)
      .frame(height: SubStoreMetrics.Size.hairline)
      .padding(.horizontal, 4)
      .padding(.vertical, 8)
  }

  private var backendScopePicker: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.tr("当前后端"))
        .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
        .foregroundStyle(SubStorePalette.ink3)
        .padding(.horizontal, 4)

      if appState.profiles.isEmpty {
        HStack(spacing: 6) {
          Circle()
            .fill(SubStorePalette.faint)
            .frame(width: 6, height: 6)
          Text(L10n.tr("未连接后端"))
            .font(SubStoreTypography.scaled(12.5, .regular, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink3)
          Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: SubStoreMetrics.Size.menuSelectHeight)
        .background(
          SubStorePalette.card,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
            .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
        }
      } else {
        let profileIDs = appState.profiles.map(\.id)
        let selectionBinding = Binding<UUID>(
          get: { scopedProfile?.id ?? profileIDs[0] },
          set: { selectedBackendID = $0 }
        )

        SubStoreMenuSelect(
          selection: selectionBinding,
          options: profileIDs,
          fillsWidth: true
        ) { profileID in
          guard let profile = appState.profiles.first(where: { $0.id == profileID }) else {
            return L10n.tr("后端实例")
          }
          if profile.id == appState.currentProfile?.id {
            return L10n.tr("%@（当前）", profile.name)
          }
          return profile.name
        }
        .accessibilityIdentifier("设置后端作用域切换器")
      }
    }
  }

  private func navItem(_ section: MacSettingsSection) -> some View {
    let isSelected = selectedSection == section
    let matchCount = searchResult.matchCount(for: section)
    let isDimmed = searchResult.isSearching && matchCount == 0

    return MacSettingsNavItemRow(
      section: section,
      isSelected: isSelected,
      matchCount: searchResult.isSearching ? matchCount : nil,
      isDimmed: isDimmed
    ) {
      selectedSection = section
    }
  }

  // MARK: - 右侧纯白居中内容主区

  private var detailPane: some View {
    ZStack(alignment: .topTrailing) {
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 0) {
          if searchResult.isSearching && searchResult.matchedItems.isEmpty {
            emptySearchState
              .transition(.opacity)
          } else {
            ZStack(alignment: .topLeading) {
              sectionBody
                .id(selectedSection)
                .transition(.opacity)
            }
            .animation(
              reduceMotion ? nil : SubStoreMetrics.Motion.pageFade,
              value: selectedSection
            )
          }
        }
        .frame(maxWidth: SubStoreMetrics.Shell.settingsBodyMaxWidth, alignment: .leading)
        .padding(.top, 36)
        .padding(.horizontal, 32)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollContentBackground(.hidden)

      // 右上角固定关闭按钮（×）
      HStack(spacing: 6) {
        if selectedSection.isBackendScoped && scopedProfile != nil {
          MacChromeIconButton(
            systemImage: "arrow.clockwise",
            help: L10n.tr("重新拉取所选后端远端配置"),
            accessibilityLabel: L10n.tr("刷新远端配置"),
            isLoading: activeSettingsStore.loadState == .refreshing
              || activeSettingsStore.loadState == .loading
          ) {
            Task { await activeSettingsStore.load(force: true) }
          }
        }

        MacChromeIconButton(
          systemImage: "xmark",
          help: L10n.tr("关闭设置 (Esc)"),
          accessibilityLabel: L10n.tr("关闭设置")
        ) {
          closeAction()
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("关闭设置弹窗按钮")
      }
      .padding(.top, 12)
      .padding(.trailing, 14)
    }
  }

  @ViewBuilder
  private var sectionBody: some View {
    switch selectedSection {
    case .general:
      MacGeneralSettingsPane(searchResult: searchResult)
    case .appearance:
      MacAppearanceSettingsPane(store: activeSettingsStore, searchResult: searchResult)
    case .backends:
      MacBackendsSettingsPane(searchResult: searchResult)
    case .tags:
      MacTagsSettingsPane(
        store: activeSettingsStore,
        scopedProfile: scopedProfile,
        searchResult: searchResult
      )
    case .syncBackup:
      MacSyncBackupSettingsPane(
        store: activeSettingsStore,
        scopedProfile: scopedProfile,
        searchResult: searchResult,
        incomingBackupURL: incomingBackupURL,
        onConsumeIncomingBackup: { incomingBackupURL = nil }
      )
    case .requestNetwork:
      MacRequestNetworkSettingsPane(
        store: activeSettingsStore,
        scopedProfile: scopedProfile,
        searchResult: searchResult
      )
    case .cacheLogs:
      MacCacheLogsSettingsPane(
        store: activeSettingsStore,
        scopedProfile: scopedProfile,
        searchResult: searchResult,
        onDismissModal: closeAction
      )
    case .about:
      MacAboutSettingsPane(searchResult: searchResult) { section in
        selectedSection = section
      }
    }
  }

  private var emptySearchState: some View {
    VStack(alignment: .center, spacing: 12) {
      EmptyStateCard(
        systemImage: "magnifyingglass",
        title: L10n.tr("未找到匹配的设置项"),
        message: L10n.tr(
          "没有与「%@」相关的设置，请尝试搜索“语言”“深色”“代理”“Gist”或“缓存”。",
          searchResult.normalizedQuery
        ),
        tone: .neutral,
        actionTitle: L10n.tr("清除搜索"),
        actionSystemImage: "xmark.circle"
      ) {
        searchQuery = ""
      }
    }
    .padding(.top, 24)
  }

  // MARK: - 辅助行为

  private func closeAction() {
    if let onClose {
      onClose()
    } else {
      dismiss()
    }
  }

  private func syncScopedSettingsStore() async {
    guard let scopedProfile else { return }
    if scopedProfile.id == appState.currentProfile?.id {
      tabStores.settings.bindContext(
        appState.connectionContextID.uuidString,
        client: appState.apiClient,
        baseURL: scopedProfile.baseURL,
        profileID: scopedProfile.id
      )
      await tabStores.settings.loadIfNeeded()
    } else {
      alternateBackendStore.bindContext(
        "scoped-\(scopedProfile.id.uuidString)",
        client: appState.apiClient,
        baseURL: scopedProfile.baseURL,
        profileID: scopedProfile.id
      )
      await alternateBackendStore.loadIfNeeded()
    }
  }

  private func handleIncomingBackupTarget(_ target: DeepLinkTarget?) {
    guard case .importedFile(let url, .backup) = target else { return }
    selectedSection = .syncBackup
    incomingBackupURL = url
    coordinator.consumeTarget { $0 == target }
  }
}

/// 左侧设置导航项：高 `30pt`、圆角 `8pt`、`15pt` 细线图标 + `13pt` 文字，
/// 选中态圆角淡灰底 `SubStorePalette.selected` + 淡蓝聚焦描边。
private struct MacSettingsNavItemRow: View {
  let section: MacSettingsSection
  let isSelected: Bool
  let matchCount: Int?
  let isDimmed: Bool
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.menuRow, style: .continuous)

    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: section.systemImage)
          .font(SubStoreTypography.icon(15, isSelected ? .medium : .regular))
          .foregroundStyle(isSelected ? SubStorePalette.ink : SubStorePalette.iconInk)
          .frame(width: 18, alignment: .center)

        Text(verbatim: section.title)
          .font(
            SubStoreTypography.scaled(
              13,
              isSelected ? .medium : .regular,
              relativeTo: .subheadline
            )
          )
          .foregroundStyle(isSelected ? SubStorePalette.ink : SubStorePalette.ink2)
          .lineLimit(1)

        Spacer(minLength: 4)

        if let matchCount, matchCount > 0 {
          Text(matchCount, format: .number)
            .font(SubStoreTypography.scaled(11, .medium, relativeTo: .caption2))
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.primaryInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(SubStorePalette.primaryBg, in: Capsule())
        }
      }
      .padding(.horizontal, 9)
      .frame(height: SubStoreMetrics.Shell.sidebarItemHeight)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        if isSelected {
          shape.fill(SubStorePalette.selected)
        } else if isHovered {
          shape.fill(SubStorePalette.hover)
        }
      }
      .overlay {
        if isSelected {
          shape.strokeBorder(
            SubStorePalette.control.opacity(0.45),
            lineWidth: 1
          )
        }
      }
      .contentShape(shape)
      .opacity(isDimmed ? 0.42 : 1)
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
    .accessibilityIdentifier("设置导航-\(section.rawValue)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
