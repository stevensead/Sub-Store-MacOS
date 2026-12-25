import SwiftUI

/// macOS 云端同步产物（Artifact）桌面工作台：
/// - 支持标签筛选、搜索、拖拽排序写回 `sort`、单项同步、一键全量同步（Sync All）、从 Gist 恢复；
/// - 展示实时同步进度与结果横幅，支持复制远程直链、打开云端仓库、查看后端实时日志；
/// - 支持右键菜单与归档删除 + 全局 Toast 一键撤销，全面接通 `Cmd+3`、`Cmd+N`、`Cmd+R`。
struct ArtifactListView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(\.openURL) private var openURL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var store: ArtifactsStore { tabStores.artifacts }
  private var isSectionActive: Bool { coordinator.isActive(section: .artifacts) }

  @State private var activeSheet: ActiveSheet?
  @State private var confirmSheet: ArtifactConfirmSheet?
  @State private var syncTask: Task<Void, Never>?
  @State private var isReordering = false
  @State private var showsTagManager = false

  private var canAllowReorder: Bool {
    !store.isFiltering
  }

  private var isDragReorderActive: Bool {
    isReordering && canAllowReorder
  }

  private var enabledSyncCount: Int {
    store.artifacts.filter { $0.sync == true }.count
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      MacPageHeaderBar(
        L10n.tr("同步产物"),
        subtitle: L10n.tr(
          "%lld 项同步产物 · %lld 项自动同步",
          store.artifacts.count,
          enabledSyncCount
        ),
        searchText: $bindableStore.searchText,
        searchPrompt: L10n.tr("搜索产物名称、备注或来源")
      ) {
        headerActions
      }

      ZStack {
        switch store.loadState {
        case .idle, .loading:
          MacCardGridSkeleton(
            cardHeight: SubStoreResourceCardHeight.artifact,
            cardCount: 6,
            showsFilterBar: false,
            showsMetricBand: false,
            accessibilityLabelText: L10n.tr("正在加载同步产物")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            VStack(spacing: 16) {
              EmptyStateCard(
                systemImage: "exclamationmark.triangle",
                title: L10n.tr("同步产物加载失败"),
                message: "\(message)",
                tone: .bad,
                actionTitle: L10n.tr("重试"),
                actionSystemImage: "arrow.clockwise"
              ) {
                Task { await store.load(force: true) }
              }
              .frame(maxWidth: 460)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
          }
          .background(SubStorePalette.app)
          .transition(.opacity)

        default:
          workspaceContent
            .transition(.opacity)
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    .background(SubStorePalette.app)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      syncStatusBanner
    }
    .sheet(item: $activeSheet) { sheet in
      switch sheet {
      case .editor(let route):
        ArtifactEditorView(
          route: route,
          store: store,
          isNodeBackend: appState.environment?.backend == "Node",
          onClose: { activeSheet = nil },
          onDidMutate: { syncBus.notifyArtifactsChanged(source: .artifacts) }
        )
        .environment(appState)
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
      case .logs:
        BackendLogsSheet()
          .environment(appState)
          .environment(notifications)
      }
    }
    .sheet(isPresented: $showsTagManager) {
      TagManagerSheet()
        .environment(appState)
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
    }
    .sheet(item: $confirmSheet) { sheet in
      switch sheet {
      case .delete(let item):
        SubStoreConfirmSheet.resourceDelete(
          title: L10n.tr("删除同步产物"),
          subject: SubStoreConfirmSheet.Subject(
            icon: item.systemImage,
            name: item.displayTitle,
            meta: item.meta
          ),
          reason: L10n.tr("移到归档后可随时一键撤销或恢复；本地条目删除后，远程 Gist 清理状态会单独反馈。"),
          onArchive: {
            archiveWithUndo(item.name)
          },
          onDelete: {
            deletePermanently(item.name)
          }
        )
      case .restoreGist:
        SubStoreConfirmSheet.attentionConfirm(
          title: L10n.tr("从云端 Gist 恢复"),
          headingIcon: "icloud.and.arrow.down.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "arrow.triangle.2.circlepath",
            name: L10n.tr("Artifact 云端 Gist 列表"),
            meta: L10n.tr("补充或更新本地同步产物")
          ),
          reason: L10n.tr("将读取后端已配置的 Artifact Gist 文件列表，并补充或更新本地条目。"),
          confirmTitle: L10n.tr("确认恢复"),
          confirmIcon: "icloud.and.arrow.down"
        ) {
          Task { await store.restore() }
        }
      }
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state,
        store.lastWriteWasArchiveSuccess || message.hasPrefix(L10n.tr("已移到归档"))
      {
        return
      }
      notifications.update(state, channel: "artifacts.write")
      if case .succeeded = state {
        syncBus.notifyArtifactsChanged(source: .artifacts)
      }
    }
    .task(id: "\(appState.connectionContextID.uuidString)-\(isSectionActive)") {
      guard isSectionActive else { return }
      store.bindContext(
        appState.connectionContextID.uuidString,
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL
      )
      await store.loadIfNeeded()
    }
    .onChange(of: coordinator.command) { _, command in
      handleCommand(command)
    }
    .onChange(of: coordinator.target) { _, _ in
      handleNavigationTarget()
    }
    .onAppear(perform: handleNavigationTarget)
    .onChange(of: canAllowReorder) { _, allowed in
      if !allowed && isReordering {
        isReordering = false
      }
    }
    .onDisappear {
      syncTask?.cancel()
    }
  }

  // MARK: - 顶栏操作区

  @ViewBuilder
  private var headerActions: some View {
    MacHeaderActionButton(
      title: L10n.tr("全部同步"),
      systemImage: "arrow.triangle.2.circlepath",
      isLoading: store.isSyncing,
      help: L10n.tr("立即同步所有启用自动同步的产物"),
      accessibilityIdentifierValue: "全部立即同步"
    ) {
      startSyncAll()
    }
    .disabled(store.artifacts.isEmpty || store.isSyncing)

    MacHeaderActionMenu(
      title: L10n.tr("更多"),
      systemImage: "ellipsis",
      style: .secondary,
      help: L10n.tr("同步高级操作"),
      accessibilityIdentifierValue: "同步更多操作"
    ) {
      Button(L10n.tr("从云端 Gist 恢复"), systemImage: "icloud.and.arrow.down") {
        confirmSheet = .restoreGist
      }
      .disabled(store.isSyncing)

      if let repoURL = store.cloudRepositoryURL {
        Button(L10n.tr("打开云端仓库"), systemImage: "safari") {
          openURL(repoURL)
        }
      }

      Divider()

      Button(L10n.tr("查看实时日志"), systemImage: "doc.text.magnifyingglass") {
        activeSheet = .logs
      }
    }

    MacHeaderActionButton(
      title: L10n.tr("刷新"),
      systemImage: "arrow.clockwise",
      isLoading: store.loadState == .refreshing,
      help: L10n.tr("刷新同步产物列表（⌘R）"),
      accessibilityIdentifierValue: "刷新产物列表"
    ) {
      Task { await store.load(force: true) }
    }

    MacHeaderActionButton(
      title: L10n.tr("新建产物"),
      systemImage: "plus",
      style: .primary,
      help: L10n.tr("新建 Artifact（⌘N）"),
      accessibilityIdentifierValue: "新建 Artifact"
    ) {
      activeSheet = .editor(.create)
    }
  }

  // MARK: - 工作区卡片网格

  private var workspaceContent: some View {
    let artifacts = store.filteredArtifacts

    return VStack(spacing: 0) {
      if !store.tags.isEmpty || appState.environment?.backend == "Node" {
        VStack(alignment: .leading, spacing: 10) {
          if !store.tags.isEmpty {
            filterChipsRow
          }

          if appState.environment?.backend == "Node" {
            SubStoreBanner(tone: .blue, systemImage: "clock.badge.checkmark") {
              Text(L10n.tr("当前为 Node 后端，支持为每项同步产物配置独立 Cron 定时表达式；拖拽卡片可调整顺序。"))
            }
            .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(SubStorePalette.app)

        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      if store.artifacts.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "arrow.triangle.2.circlepath",
            title: L10n.tr("还没有同步产物"),
            message: L10n.tr("新建 Artifact 将订阅、组合或文件自动同步至云端 Gist，或从已有 Gist 恢复。"),
            tone: .blue,
            actionTitle: L10n.tr("新建同步产物"),
            actionSystemImage: "plus"
          ) {
            activeSheet = .editor(.create)
          }
          .frame(maxWidth: 520)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.top, 36)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      } else if artifacts.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的同步产物"),
            message: L10n.tr("尝试更改搜索词或清除当前标签筛选条件。"),
            tone: .neutral,
            actionTitle: L10n.tr("清除筛选"),
            actionSystemImage: "xmark.circle"
          ) {
            store.clearFilters()
          }
          .frame(maxWidth: 520)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.top, 36)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      } else {
        MacNativeResourceGridView(
          sections: makeNativeArtifactSections(artifacts: artifacts),
          topContentInset: 8,
          bottomContentInset: 64,
          callbacks: makeNativeArtifactCallbacks(artifacts: artifacts)
        )
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    .background(SubStorePalette.desk)
  }

  private var filterChipsRow: some View {
    let orderedTags = store.tags(orderedBy: tabStores.settings.tagOrder)
    return HStack(spacing: 8) {
      ScrollViewReader { scrollProxy in
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            SubStoreFilterChip(L10n.tr("全部"), selected: store.listFilter == .all) {
              selectFilter(.all, scrollProxy: scrollProxy)
            }
            .id(ArtifactsStore.ListFilter.all)

            ForEach(orderedTags, id: \.self) { tag in
              let filter = ArtifactsStore.ListFilter.tag(tag)
              SubStoreFilterChip(verbatim: tag, selected: store.listFilter == filter) {
                selectFilter(filter, scrollProxy: scrollProxy)
              }
              .id(filter)
            }
            if store.hasUntaggedArtifacts {
              SubStoreFilterChip(L10n.tr("未分组"), selected: store.listFilter == .untagged) {
                selectFilter(.untagged, scrollProxy: scrollProxy)
              }
              .id(ArtifactsStore.ListFilter.untagged)
            }
          }
          .padding(.leading, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
      }

      Button {
        showsTagManager = true
      } label: {
        Label(L10n.tr("管理标签"), systemImage: "slider.horizontal.3")
      }
      .buttonStyle(.quiet(.small))
      .fixedSize()
      .padding(.trailing, SubStoreMetrics.Spacing.flatListHorizontal)
      .accessibilityIdentifier("同步产物页管理标签按钮")
    }
  }

  private func selectFilter(_ filter: ArtifactsStore.ListFilter, scrollProxy: ScrollViewProxy) {
    store.listFilter = filter
    withAnimation(reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut) {
      scrollProxy.scrollTo(filter, anchor: .center)
    }
  }

  // MARK: - 原生 NSCollectionView 数据与交互映射

  private func makeNativeArtifactSections(artifacts: [Artifact]) -> [MacNativeGridSectionModel] {
    let trailingTitle: String?
    let trailingIcon: String?
    let trailingActive: Bool
    let trailingAccessibilityID: String?
    if store.isFiltering {
      trailingTitle = L10n.tr("清除筛选")
      trailingIcon = nil
      trailingActive = false
      trailingAccessibilityID = "清除同步产物筛选"
    } else if artifacts.count > 1 {
      trailingTitle = isReordering ? L10n.tr("完成排序") : L10n.tr("排序")
      trailingIcon = isReordering ? "checkmark" : "arrow.up.arrow.down"
      trailingActive = isReordering
      trailingAccessibilityID = "列表排序模式开关"
    } else {
      trailingTitle = nil
      trailingIcon = nil
      trailingActive = false
      trailingAccessibilityID = nil
    }

    return [
      MacNativeGridSectionModel(
        id: "artifacts",
        title: L10n.tr("同步产物"),
        count: artifacts.count,
        topPadding: SubStoreMetrics.Spacing.sectionTopFirst,
        trailingActionTitle: trailingTitle,
        trailingActionSystemImage: trailingIcon,
        trailingActionIsActive: trailingActive,
        trailingActionAccessibilityIdentifier: trailingAccessibilityID,
        canReorderItems: isDragReorderActive,
        items: artifacts.map(makeArtifactCardModel)
      )
    ]
  }

  private func makeArtifactCardModel(_ artifact: Artifact) -> MacNativeCardModel {
    let hasRemoteURL = remoteURL(for: artifact) != nil
    let trimmedCron = artifact.cron?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let rawTags = artifact.tag ?? []
    let showsLocalOnly = artifact.upload == false

    var tags: [MacNativeCardTagModel] = []
    if showsLocalOnly {
      tags.append(MacNativeCardTagModel(text: L10n.tr("仅本地")))
    }
    if !trimmedCron.isEmpty {
      tags.append(MacNativeCardTagModel(text: trimmedCron, systemImage: "clock"))
    }
    let allowedTags = max(0, 3 - tags.count)
    for tag in rawTags.prefix(allowedTags) {
      tags.append(MacNativeCardTagModel(text: tag))
    }
    if rawTags.count > allowedTags {
      tags.append(MacNativeCardTagModel(text: "+\(rawTags.count - allowedTags)"))
    }

    let sourcePart: String
    if let type = artifact.type {
      let sourceName = artifact.source?.trimmingCharacters(in: .whitespacesAndNewlines)
      sourcePart = L10n.tr(
        "%@「%@」",
        type.title,
        sourceName?.isEmpty == false ? sourceName! : L10n.tr("未设置")
      )
    } else {
      sourcePart = L10n.tr("从 Gist 恢复 · 待补全")
    }
    let subtitle: String
    if let date = artifact.lastUpdated {
      subtitle =
        "\(sourcePart) · \(date.formatted(.relative(presentation: .named).locale(L10n.currentLocale)))"
    } else {
      subtitle = L10n.tr("%@ · 尚未同步", sourcePart)
    }

    var buttons: [MacNativeCardFooterButtonModel] = [
      MacNativeCardFooterButtonModel(
        id: "edit",
        title: L10n.tr("编辑"),
        systemImage: "pencil",
        isPrimary: true,
        helpText: L10n.tr("编辑同步产物配置"),
        accessibilityIdentifier: "编辑Artifact-\(artifact.name)"
      ),
      MacNativeCardFooterButtonModel(
        id: "sync",
        title: L10n.tr("立即同步"),
        systemImage: "arrow.triangle.2.circlepath",
        isBusy: store.isSyncing,
        isEnabled: !store.isSyncing,
        helpText: L10n.tr("立即同步此产物"),
        accessibilityIdentifier: "立即同步Artifact-\(artifact.name)"
      ),
    ]
    if hasRemoteURL {
      buttons.append(
        MacNativeCardFooterButtonModel(
          id: "directLink",
          title: L10n.tr("直链"),
          systemImage: "link",
          helpText: L10n.tr("复制远程直链"),
          accessibilityIdentifier: "复制Artifact直链-\(artifact.name)"
        )
      )
    }
    buttons.append(
      MacNativeCardFooterButtonModel(
        id: "copyConfig",
        title: L10n.tr("复制"),
        systemImage: "doc.on.doc",
        helpText: L10n.tr("复制产物 JSON 配置"),
        accessibilityIdentifier: "复制Artifact配置-\(artifact.name)",
        alignsTrailing: true
      )
    )

    return MacNativeCardModel(
      id: "artifact:\(artifact.name)",
      accessibilityIdentifier: "Artifact-\(artifact.name)",
      title: artifact.displayTitle,
      subtitle: subtitle,
      tags: tags,
      iconURL: preferences.showResourceIcons ? artifact.icon : nil,
      isIconColor: artifact.isIconColor ?? preferences.defaultResourceIconColor,
      iconFit: artifact.iconFit ?? preferences.defaultResourceIconFit,
      fallbackSystemImage: artifact.type?.systemImage ?? "arrow.triangle.2.circlepath",
      trailingBadgeText: artifact.platform?.title ?? L10n.tr("待补全"),
      trailingBadgeStyle: .tag,
      toggleState: artifact.sync == true,
      toggleAccessibilityIdentifier: "Artifact同步开关-\(artifact.name)",
      footerButtons: buttons,
      isReordering: isDragReorderActive,
      fixedHeight: SubStoreResourceCardHeight.artifact,
      dragPayload: "artifact:\(artifact.name)"
    )
  }

  private func makeNativeArtifactCallbacks(artifacts: [Artifact]) -> MacNativeResourceGridCallbacks
  {
    let map = Dictionary(uniqueKeysWithValues: artifacts.map { ("artifact:\($0.name)", $0) })
    return MacNativeResourceGridCallbacks(
      onPrimaryTap: { itemID in
        guard let artifact = map[itemID] else { return }
        activeSheet = .editor(.edit(artifact.name))
      },
      onFooterButtonTap: { itemID, buttonID in
        guard let artifact = map[itemID] else { return }
        switch buttonID {
        case "sync": startSyncOne(artifact.name)
        case "edit": activeSheet = .editor(.edit(artifact.name))
        case "directLink":
          if let remote = remoteURL(for: artifact) {
            copyRemoteURL(remote, title: artifact.displayTitle)
          }
        case "copyConfig": copyArtifactConfig(artifact)
        default: break
        }
      },
      onToggleSwitch: { itemID, enabled in
        guard let artifact = map[itemID] else { return }
        Task {
          await store.toggleSync(for: artifact, enabled: enabled)
        }
      },
      onSectionTrailingAction: { _ in
        if store.isFiltering {
          store.clearFilters()
        } else {
          isReordering.toggle()
        }
      },
      onContextMenu: { itemID in
        guard let artifact = map[itemID] else { return nil }
        return makeNativeArtifactMenu(artifact, remote: remoteURL(for: artifact))
      },
      onMoveItem: { _, fromIndex, toIndex in
        Task {
          await store.move(from: IndexSet(integer: fromIndex), to: toIndex)
        }
      }
    )
  }

  private func makeNativeArtifactMenu(_ artifact: Artifact, remote: URL?) -> NSMenu {
    let menu = NSMenu()
    let index = store.artifacts.firstIndex(where: { $0.id == artifact.id })
    let total = store.artifacts.count

    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("立即同步"),
        systemImage: "icloud.and.arrow.up",
        isEnabled: !store.isSyncing
      ) {
        startSyncOne(artifact.name)
      }
    )
    if let remote {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("复制远程直链"), systemImage: "doc.on.doc") {
          copyRemoteURL(remote, title: artifact.displayTitle)
        }
      )
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("在浏览器打开远端"), systemImage: "safari") {
          openURL(remote)
        }
      )
    }
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("编辑配置…"), systemImage: "pencil") {
        activeSheet = .editor(.edit(artifact.name))
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(
        title: artifact.sync == true ? L10n.tr("退出全部同步") : L10n.tr("加入全部同步"),
        systemImage: artifact.sync == true ? "pause.circle" : "play.circle"
      ) {
        Task {
          await store.toggleSync(for: artifact, enabled: artifact.sync != true)
        }
      }
    )
    if canAllowReorder, let index, total > 1 {
      menu.addItem(.separator())
      if index > 0 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("置顶"), systemImage: "arrow.up.to.line") {
            Task { await store.move(from: IndexSet(integer: index), to: 0) }
          }
        )
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("上移一位"), systemImage: "arrow.up") {
            Task { await store.move(from: IndexSet(integer: index), to: index - 1) }
          }
        )
      }
      if index < total - 1 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("下移一位"), systemImage: "arrow.down") {
            Task { await store.move(from: IndexSet(integer: index), to: index + 2) }
          }
        )
      }
    }
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("移到归档"), systemImage: "archivebox") {
        archiveWithUndo(artifact.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("删除…"), systemImage: "trash", isDestructive: true) {
        confirmSheet = .delete(ArtifactDeletion(artifact: artifact))
      }
    )
    return menu
  }

  // MARK: - 同步进度与结果 Banner

  @ViewBuilder
  private var syncStatusBanner: some View {
    switch store.syncState {
    case .idle:
      EmptyView()
    case .running(let name, let completed, let total):
      SubStoreBanner(tone: .blue, systemImage: "icloud.and.arrow.up") {
        HStack(spacing: 10) {
          ProgressView()
            .controlSize(.small)
          VStack(alignment: .leading, spacing: 2) {
            Text(name.map { L10n.tr("正在同步「%@」", $0) } ?? L10n.tr("正在同步全部产物"))
              .font(SubStoreTypography.button)
              .foregroundStyle(SubStorePalette.ink)
            Text(
              total > 0
                ? L10n.tr("进度 %lld / %lld", completed, total)
                : L10n.tr("等待后端生成与上传…")
            )
            .font(SubStoreTypography.facts)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink2)
          }
          Spacer(minLength: 4)
          Button(L10n.tr("取消")) {
            syncTask?.cancel()
          }
          .buttonStyle(.secondary(.small))
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 10)
      .background(SubStorePalette.app)
      .accessibilityIdentifier("Artifact 同步进度")
    case .finished(let summary):
      let tone: SubStoreTone =
        switch summary.outcome {
        case .succeeded: .ok
        case .canceled, .partiallyFailed: .warn
        case .failed: .bad
        }
      let icon =
        switch summary.outcome {
        case .succeeded: "checkmark.circle.fill"
        case .canceled: "xmark.circle.fill"
        case .partiallyFailed, .failed: "exclamationmark.triangle.fill"
        }
      SubStoreBanner(tone: tone, systemImage: icon) {
        HStack(spacing: 8) {
          Text(verbatim: summary.message)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink)
          Spacer(minLength: 4)
          Button(L10n.tr("查看日志")) {
            activeSheet = .logs
          }
          .buttonStyle(.secondary(.small))
          Button(L10n.tr("关闭")) {
            store.clearSyncState()
          }
          .buttonStyle(.quiet(.small))
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 10)
      .background(SubStorePalette.app)
      .accessibilityIdentifier("Artifact 同步结果")
    }
  }

  // MARK: - 业务动作

  private func remoteURL(for artifact: Artifact) -> URL? {
    guard artifact.upload != false, let raw = artifact.url, !raw.isEmpty else { return nil }
    return URL(string: raw)
  }

  private func copyRemoteURL(_ url: URL, title: String) {
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: L10n.tr("已复制「%@」远程直链", title),
      kind: .success,
      channel: "artifacts.copy"
    )
  }

  private func copyArtifactConfig(_ artifact: Artifact) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(artifact),
      let json = String(data: data, encoding: .utf8)
    else {
      notifications.show(title: L10n.tr("无法序列化产物配置"), kind: .error, channel: "artifacts.copyConfig")
      return
    }
    ClipboardService.copy(json)
    notifications.show(
      title: L10n.tr("已复制「%@」配置 JSON", artifact.displayTitle),
      kind: .success,
      channel: "artifacts.copyConfig"
    )
  }

  private func startSyncOne(_ name: String) {
    syncTask?.cancel()
    syncTask = Task { await store.syncOne(name: name) }
  }

  private func startSyncAll() {
    syncTask?.cancel()
    syncTask = Task { await store.syncAll() }
  }

  private func archiveWithUndo(_ name: String) {
    Task {
      let token = await store.delete(name: name, mode: .archive)
      if let token {
        syncBus.notifyArtifactsChanged(source: .artifacts)
        notifications.show(
          title: L10n.tr("已归档「%@」", name),
          kind: .success,
          duration: 4.5,
          channel: "artifacts.archive",
          actionTitle: L10n.tr("撤销")
        ) {
          Task { @MainActor in
            if await store.restoreArchived(token) {
              syncBus.notifyArtifactsChanged(source: .artifacts)
            }
          }
        }
      }
    }
  }

  private func deletePermanently(_ name: String) {
    Task {
      _ = await store.delete(name: name, mode: .permanent)
      syncBus.notifyArtifactsChanged(source: .artifacts)
    }
  }

  private func handleNavigationTarget() {
    guard case .artifact(let name) = coordinator.target else { return }
    activeSheet = .editor(.edit(name))
    coordinator.consumeTarget {
      if case .artifact = $0 { return true }
      return false
    }
  }

  private func handleCommand(_ command: NavigationCommand?) {
    guard isSectionActive, let command else { return }
    switch command.kind {
    case .create:
      activeSheet = .editor(.create)
    case .refresh:
      Task { await store.load(force: true) }
    case .manageBackends, .toggleSidebar:
      return
    }
    coordinator.consumeCommand(command.id)
  }
}

private enum ActiveSheet: Identifiable {
  case editor(ArtifactsRoute)
  case logs

  var id: String {
    switch self {
    case .editor(let route): "editor-\(route)"
    case .logs: "logs"
    }
  }
}

private enum ArtifactConfirmSheet: Identifiable {
  case delete(ArtifactDeletion)
  case restoreGist

  var id: String {
    switch self {
    case .delete(let deletion): "delete-\(deletion.id.uuidString)"
    case .restoreGist: "restore-gist"
    }
  }
}

private struct ArtifactDeletion: Identifiable {
  let id = UUID()
  let name: String
  let displayTitle: String
  let meta: String
  let systemImage: String

  init(artifact: Artifact) {
    self.name = artifact.name
    self.displayTitle = artifact.displayTitle
    let platform = artifact.platform?.title ?? L10n.tr("同步产物")
    let source = artifact.source ?? artifact.name
    self.meta = "\(platform) · \(source)"
    self.systemImage = artifact.type?.systemImage ?? "arrow.triangle.2.circlepath"
  }
}
