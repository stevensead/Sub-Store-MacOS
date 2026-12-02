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

  private var store: ArtifactsStore { tabStores.artifacts }
  private var isSectionActive: Bool { coordinator.isActive(section: .artifacts) }

  @State private var activeSheet: ActiveSheet?
  @State private var confirmSheet: ArtifactConfirmSheet?
  @State private var syncTask: Task<Void, Never>?

  private var enabledSyncCount: Int {
    store.artifacts.filter { $0.sync == true }.count
  }

  var body: some View {
    @Bindable var bindableStore = store

    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载同步产物…")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.app)

      case .failed(let message):
        ScrollView {
          VStack(spacing: 16) {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: "同步产物加载失败",
              message: "\(message)",
              tone: .bad,
              actionTitle: "重试",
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

      default:
        workspaceContent
      }
    }
    .navigationTitle("同步产物")
    .navigationSubtitle("\(store.artifacts.count) 项同步产物 · \(enabledSyncCount) 项自动同步")
    .searchable(
      text: $bindableStore.searchText,
      placement: .toolbar,
      prompt: "搜索产物名称、备注或来源"
    )
    .toolbar {
      toolbarItems
    }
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
        .environment(notifications)
      case .logs:
        BackendLogsSheet()
          .environment(appState)
          .environment(notifications)
      }
    }
    .sheet(item: $confirmSheet) { sheet in
      switch sheet {
      case .delete(let item):
        SubStoreConfirmSheet.resourceDelete(
          title: "删除同步产物",
          subject: SubStoreConfirmSheet.Subject(
            icon: item.systemImage,
            name: item.displayTitle,
            meta: item.meta
          ),
          reason: "移到归档后可随时一键撤销或恢复；本地条目删除后，远程 Gist 清理状态会单独反馈。",
          onArchive: {
            archiveWithUndo(item.name)
          },
          onDelete: {
            deletePermanently(item.name)
          }
        )
      case .restoreGist:
        SubStoreConfirmSheet.attentionConfirm(
          title: "从云端 Gist 恢复",
          headingIcon: "icloud.and.arrow.down.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "arrow.triangle.2.circlepath",
            name: "Artifact 云端 Gist 列表",
            meta: "补充或更新本地同步产物"
          ),
          reason: "将读取后端已配置的 Artifact Gist 文件列表，并补充或更新本地条目。",
          confirmTitle: "确认恢复",
          confirmIcon: "icloud.and.arrow.down"
        ) {
          Task { await store.restore() }
        }
      }
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state, message.hasPrefix("已移到归档") {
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
    .onDisappear {
      syncTask?.cancel()
    }
  }

  // MARK: - 工具栏

  @ToolbarContentBuilder
  private var toolbarItems: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      Button {
        startSyncAll()
      } label: {
        Label("全部同步", systemImage: "icloud.and.arrow.up")
      }
      .disabled(store.artifacts.isEmpty || store.isSyncing)
      .help("立即同步所有启用自动同步的产物")
      .accessibilityIdentifier("全部立即同步")

      Menu {
        Button("从云端 Gist 恢复", systemImage: "icloud.and.arrow.down") {
          confirmSheet = .restoreGist
        }
        .disabled(store.isSyncing)

        if let repoURL = store.cloudRepositoryURL {
          Button("打开云端仓库", systemImage: "safari") {
            openURL(repoURL)
          }
        }

        Divider()

        Button("查看实时日志", systemImage: "doc.text.magnifyingglass") {
          activeSheet = .logs
        }
      } label: {
        Label("更多操作", systemImage: "ellipsis.circle")
      }
      .help("同步高级操作")
      .accessibilityIdentifier("同步更多操作")

      Button {
        Task { await store.load(force: true) }
      } label: {
        Label("刷新", systemImage: "arrow.clockwise")
      }
      .help("刷新同步产物列表（⌘R）")

      Button {
        activeSheet = .editor(.create)
      } label: {
        Label("新建同步产物", systemImage: "plus")
      }
      .help("新建 Artifact（⌘N）")
      .accessibilityIdentifier("新建 Artifact")
    }
  }

  // MARK: - 工作区主列表

  private var workspaceContent: some View {
    List {
      VStack(alignment: .leading, spacing: 10) {
        if !store.tags.isEmpty {
          filterChipsRow
        }

        if appState.environment?.backend == "Node" {
          SubStoreBanner(tone: .blue, systemImage: "clock.badge.checkmark") {
            Text("当前为 Node 后端，支持为每项同步产物配置独立 Cron 定时表达式；拖拽列表行可调整顺序。")
          }
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        }
      }
      .padding(.top, 10)
      .padding(.bottom, 4)
      .plainRow()

      if store.artifacts.isEmpty {
        EmptyStateCard(
          systemImage: "arrow.triangle.2.circlepath",
          title: "还没有同步产物",
          message: "新建 Artifact 将订阅、组合或文件自动同步至云端 Gist，或从已有 Gist 恢复。",
          tone: .blue,
          actionTitle: "新建同步产物",
          actionSystemImage: "plus"
        ) {
          activeSheet = .editor(.create)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 24)
        .plainRow()
      } else if store.filteredArtifacts.isEmpty {
        EmptyStateCard(
          systemImage: "magnifyingglass",
          title: "没有匹配的同步产物",
          message: "尝试更改搜索词或清除当前标签筛选条件。",
          tone: .neutral,
          actionTitle: "清除筛选",
          actionSystemImage: "xmark.circle"
        ) {
          store.clearFilters()
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 24)
        .plainRow()
      } else {
        Section {
          ForEach(store.filteredArtifacts) { artifact in
            artifactCell(artifact)
              .plainRow()
          }
          .onMove { offsets, destination in
            Task { await store.move(from: offsets, to: destination) }
          }
        } header: {
          SubStoreSectionTitle(
            text: Text("同步产物"),
            count: store.filteredArtifacts.count,
            topPadding: SubStoreMetrics.Spacing.sectionTopFirst
          ) {
            if store.isFiltering {
              Text("筛选态已暂停拖拽排序")
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.faint)
            }
          }
        }
      }
    }
    .plainList(bottomMargin: 64)
  }

  private var filterChipsRow: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        SubStoreFilterChip("全部", selected: store.listFilter == .all) {
          store.listFilter = .all
        }
        ForEach(store.tags, id: \.self) { tag in
          SubStoreFilterChip(verbatim: tag, selected: store.listFilter == .tag(tag)) {
            store.listFilter = .tag(tag)
          }
        }
        if store.hasUntaggedArtifacts {
          SubStoreFilterChip("未分组", selected: store.listFilter == .untagged) {
            store.listFilter = .untagged
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 2)
    }
    .scrollIndicators(.hidden)
  }

  private func artifactCell(_ artifact: Artifact) -> some View {
    let remote = remoteURL(for: artifact)
    return ArtifactRowView(
      artifact: artifact,
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      isSyncing: store.isSyncing,
      hasRemoteURL: remote != nil,
      onOpen: {
        activeSheet = .editor(.edit(artifact.name))
      },
      onSyncNow: {
        startSyncOne(artifact.name)
      },
      onCopyRemoteURL: {
        if let remote {
          copyRemoteURL(remote, title: artifact.displayTitle)
        }
      },
      onToggleSync: { enabled in
        Task {
          await store.toggleSync(for: artifact, enabled: enabled)
        }
      }
    )
    .contextMenu {
      Button("立即同步", systemImage: "icloud.and.arrow.up") {
        startSyncOne(artifact.name)
      }
      .disabled(store.isSyncing)

      if let remote {
        Button("复制远程直链", systemImage: "doc.on.doc") {
          copyRemoteURL(remote, title: artifact.displayTitle)
        }
        Button("在浏览器打开远端", systemImage: "safari") {
          openURL(remote)
        }
      }

      Button("编辑配置…", systemImage: "pencil") {
        activeSheet = .editor(.edit(artifact.name))
      }

      Button(
        artifact.sync == true ? "退出全部同步" : "加入全部同步",
        systemImage: artifact.sync == true ? "pause.circle" : "play.circle"
      ) {
        Task {
          await store.toggleSync(for: artifact, enabled: artifact.sync != true)
        }
      }

      Divider()

      Button("移到归档", systemImage: "archivebox") {
        archiveWithUndo(artifact.name)
      }

      Button("删除…", systemImage: "trash", role: .destructive) {
        confirmSheet = .delete(ArtifactDeletion(artifact: artifact))
      }
    }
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
            Text(name.map { "正在同步「\($0)」" } ?? "正在同步全部产物")
              .font(SubStoreTypography.button)
              .foregroundStyle(SubStorePalette.ink)
            Text(total > 0 ? "进度 \(completed) / \(total)" : "等待后端生成与上传…")
              .font(SubStoreTypography.facts)
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.ink2)
          }
          Spacer(minLength: 4)
          Button("取消") {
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
          Button("查看日志") {
            activeSheet = .logs
          }
          .buttonStyle(.secondary(.small))
          Button("关闭") {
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
      title: "已复制「\(title)」远程直链",
      kind: .success,
      channel: "artifacts.copy"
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
          title: "已归档「\(name)」",
          kind: .success,
          duration: 4.5,
          channel: "artifacts.archive",
          actionTitle: "撤销"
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
    case .manageBackends:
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
    let platform = artifact.platform?.title ?? "同步产物"
    let source = artifact.source ?? artifact.name
    self.meta = "\(platform) · \(source)"
    self.systemImage = artifact.type?.systemImage ?? "arrow.triangle.2.circlepath"
  }
}
