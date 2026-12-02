import SwiftUI

/// macOS 分享管理桌面工作台：
/// - 按单条订阅 / 组合订阅 / 文件分组展示，支持标签筛选、搜索、拖拽排序、多选批量清理（含一键选中已过期）；
/// - 支持 14 客户端分享导出、高清二维码弹窗（支持 `NSSavePanel` 保存 PNG）、右键定位原资源（经 `NavigationCoordinator` 跳转）；
/// - 支持归档删除 + 全局 Undo Toast 闭环，全面接通 `Cmd+4`、`Cmd+N`、`Cmd+R`。
struct ShareListView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(\.openURL) private var openURL

  private var store: SharesStore { tabStores.shares }
  private var isSectionActive: Bool { coordinator.isActive(section: .shares) }

  @State private var activeSheet: ActiveSheet?
  @State private var pendingEditRoute: SharesRoute?
  @State private var deletion: ShareDeletion?

  private var expiredTotalCount: Int {
    store.shares.filter(\.isExpired).count
  }

  private var subtitleText: String {
    if expiredTotalCount > 0 {
      return "\(store.shares.count) 条公开分享 · \(expiredTotalCount) 条已过期"
    }
    return "\(store.shares.count) 条公开分享链接"
  }

  var body: some View {
    @Bindable var bindableStore = store

    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载公开分享…")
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
              title: "分享加载失败",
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
    .navigationTitle("分享")
    .navigationSubtitle(subtitleText)
    .searchable(
      text: $bindableStore.searchText,
      placement: .toolbar,
      prompt: "搜索分享名称、备注或 Token"
    )
    .toolbar {
      toolbarItems
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      selectionTray
    }
    .sheet(
      item: $activeSheet,
      onDismiss: {
        if let route = pendingEditRoute {
          pendingEditRoute = nil
          activeSheet = .editor(route)
        }
      }
    ) { sheet in
      switch sheet {
      case .export(let share):
        ShareExportSheet(share: share, store: store) {
          guard let token = share.token else { return }
          pendingEditRoute = .edit(type: share.type, name: share.name, token: token)
          activeSheet = nil
        }
        .environment(preferences)
        .environment(notifications)
      case .editor(let route):
        ShareEditorView(
          route: route,
          store: store,
          onClose: { activeSheet = nil },
          onDidMutate: { syncBus.notifySharesChanged(source: .shares) }
        )
        .environment(appState)
        .environment(notifications)
      case .qr(let presentation):
        ShareQRCodeSheet(title: presentation.title, url: presentation.url)
          .environment(notifications)
      case .logs:
        BackendLogsSheet()
          .environment(appState)
          .environment(notifications)
      }
    }
    .sheet(item: $deletion) { item in
      switch item {
      case .single(let share):
        SubStoreConfirmSheet.resourceDelete(
          title: "删除分享",
          subject: SubStoreConfirmSheet.Subject(
            icon: "square.and.arrow.up",
            name: share.displayTitle,
            meta: shareDeletionMeta(share)
          ),
          reason: "移到归档后可随时一键撤销或恢复；永久删除无法撤销，原分享链接将立即失效。",
          onArchive: {
            archiveWithUndo(share)
          },
          onDelete: {
            deletePermanently(share)
          }
        )
      case .batch(let count):
        SubStoreConfirmSheet.resourceDelete(
          title: "批量删除分享",
          subject: SubStoreConfirmSheet.Subject(
            icon: "square.and.arrow.up.on.square",
            name: "已选 \(count) 条分享",
            meta: "公开分享链接"
          ),
          reason: "移到归档后可随时恢复；永久删除将使这 \(count) 条分享链接立即失效且无法撤销。",
          onArchive: {
            Task {
              await store.deleteSelected(mode: .archive)
              syncBus.notifySharesChanged(source: .shares)
            }
          },
          onDelete: {
            Task {
              await store.deleteSelected(mode: .permanent)
              syncBus.notifySharesChanged(source: .shares)
            }
          }
        )
      }
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state, message == "已移到归档" {
        return
      }
      notifications.update(state, channel: "shares.write")
      if case .succeeded = state {
        syncBus.notifySharesChanged(source: .shares)
      }
    }
    .task(id: "\(appState.connectionContextID.uuidString)-\(isSectionActive)") {
      guard isSectionActive else { return }
      store.bindContext(
        appState.connectionContextID.uuidString,
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL,
        shareBaseURL: appState.currentProfile?.shareBaseURL
      )
      await store.loadIfNeeded()
    }
    .onChange(of: coordinator.target) { _, target in
      handleNavigationTarget(target)
    }
    .onAppear {
      handleNavigationTarget(coordinator.target)
    }
    .onChange(of: coordinator.command) { _, command in
      handleCommand(command)
    }
  }

  // MARK: - 工具栏

  @ToolbarContentBuilder
  private var toolbarItems: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      if store.isSelectionMode {
        Button("完成多选") {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .accessibilityIdentifier("完成分享多选")
      } else {
        if !store.shares.isEmpty {
          Button {
            withAnimation(.snappy) {
              store.isSelectionMode = true
            }
          } label: {
            Label("批量管理", systemImage: "checkmark.circle")
          }
          .help("进入多选批量清理模式")
        }

        Button {
          activeSheet = .logs
        } label: {
          Label("查看日志", systemImage: "doc.text.magnifyingglass")
        }
        .help("打开后端实时日志")

        Button {
          Task { await store.load(force: true) }
        } label: {
          Label("刷新", systemImage: "arrow.clockwise")
        }
        .help("刷新分享列表（⌘R）")

        Button {
          activeSheet = .editor(.create)
        } label: {
          Label("新建分享", systemImage: "plus")
        }
        .help("新建公开分享（⌘N）")
        .accessibilityIdentifier("新建分享")
      }
    }
  }

  // MARK: - 主列表

  private var workspaceContent: some View {
    List {
      if !store.tags.isEmpty {
        filterChipsRow
          .padding(.top, 10)
          .padding(.bottom, 4)
          .plainRow()
      }

      if store.shares.isEmpty {
        EmptyStateCard(
          systemImage: "square.and.arrow.up",
          title: "还没有公开分享",
          message: "为单条订阅、组合订阅或文件生成带过期时间、精确日期或访问次数限制的独立分享链接。",
          tone: .blue,
          actionTitle: "新建分享",
          actionSystemImage: "plus"
        ) {
          activeSheet = .editor(.create)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 24)
        .plainRow()
      } else if store.filteredShares.isEmpty {
        EmptyStateCard(
          systemImage: "magnifyingglass",
          title: "没有匹配的分享",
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
        let visibleKnownTypes = ShareResourceType.knownCases.filter { type in
          store.filteredShares.contains { $0.type == type }
        }
        ForEach(Array(visibleKnownTypes.enumerated()), id: \.element) { index, type in
          let shares = store.filteredShares.filter { $0.type == type }
          Section {
            ForEach(shares) { share in
              shareCell(share)
                .plainRow()
            }
            .onMove { offsets, destination in
              Task { await store.move(type: type, from: offsets, to: destination) }
            }
          } header: {
            SubStoreSectionTitle(
              verbatim: type.title,
              count: shares.count,
              topPadding: index == 0
                ? SubStoreMetrics.Spacing.sectionTopFirst
                : SubStoreMetrics.Spacing.sectionTopSubsequent
            )
          }
        }

        let unknown = store.filteredShares.filter {
          if case .unknown = $0.type { return true }
          return false
        }
        if !unknown.isEmpty {
          Section {
            ForEach(unknown) { share in
              shareCell(share)
                .plainRow()
            }
          } header: {
            SubStoreSectionTitle(
              "未知类型",
              count: unknown.count,
              topPadding: visibleKnownTypes.isEmpty
                ? SubStoreMetrics.Spacing.sectionTopFirst
                : SubStoreMetrics.Spacing.sectionTopSubsequent
            )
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
        if store.hasUntaggedShares {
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

  private func shareCell(_ share: ShareRecord) -> some View {
    let url = store.publicURL(for: share)
    return ShareRowView(
      share: share,
      isSelectionMode: store.isSelectionMode,
      isSelected: store.selectedIDs.contains(share.id),
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      hasPublicURL: url != nil,
      onOpen: {
        if store.isSelectionMode {
          store.toggleSelection(share)
        } else {
          activeSheet = .export(share)
        }
      },
      onCopyLink: {
        if let url {
          copyLink(url, title: share.displayTitle)
        }
      },
      onShowQR: {
        if let url {
          activeSheet = .qr(ShareQRPresentation(title: share.displayTitle, url: url))
        }
      },
      onEdit: {
        if let token = share.token {
          activeSheet = .editor(.edit(type: share.type, name: share.name, token: token))
        }
      }
    )
    .contextMenu {
      shareContextMenu(share)
    }
  }

  @ViewBuilder
  private func shareContextMenu(_ share: ShareRecord) -> some View {
    Button("导出客户端链接…", systemImage: "square.and.arrow.up.on.square") {
      activeSheet = .export(share)
    }

    if let url = store.publicURL(for: share) {
      Button("显示二维码与保存 PNG…", systemImage: "qrcode") {
        activeSheet = .qr(ShareQRPresentation(title: share.displayTitle, url: url))
      }
      Button("复制分享链接", systemImage: "doc.on.doc") {
        copyLink(url, title: share.displayTitle)
      }
      Button("在浏览器打开", systemImage: "safari") {
        openURL(url)
      }
    }

    if let token = share.token {
      Button("编辑分享…", systemImage: "pencil") {
        activeSheet = .editor(.edit(type: share.type, name: share.name, token: token))
      }
    }

    if ShareResourceType.knownCases.contains(share.type) {
      Button("定位并打开原资源", systemImage: "arrow.up.forward.app") {
        locateOriginalResource(share)
      }
    }

    Divider()

    Button("移到归档", systemImage: "archivebox") {
      archiveWithUndo(share)
    }

    Button("删除…", systemImage: "trash", role: .destructive) {
      deletion = .single(share)
    }
  }

  // MARK: - 多选底部操作栏

  @ViewBuilder
  private var selectionTray: some View {
    if store.isSelectionMode {
      FormBottomActionBar {
        Button("全选") {
          store.toggleSelectAll()
        }
        .buttonStyle(.secondary(.regular))

        Button("选已过期\(store.expiredCount > 0 ? " (\(store.expiredCount))" : "")") {
          store.selectExpired()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(store.expiredCount == 0)
        .accessibilityIdentifier("一键选中已过期分享")

        Spacer()

        Button("取消") {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .buttonStyle(.quiet(.regular))

        Button {
          deletion = .batch(count: store.selectedCount)
        } label: {
          Label("删除所选 (\(store.selectedCount))", systemImage: "trash")
        }
        .buttonStyle(.danger(.regular))
        .disabled(store.selectedCount == 0)
      }
    }
  }

  // MARK: - 业务动作

  private func copyLink(_ url: URL, title: String) {
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: "已复制「\(title)」分享链接",
      kind: .success,
      channel: "shares.copy"
    )
  }

  private func locateOriginalResource(_ share: ShareRecord) {
    switch share.type {
    case .subscription:
      coordinator.open(.subscription(share.name))
    case .collection:
      coordinator.open(.collection(share.name))
    case .file:
      coordinator.open(.file(share.name))
    case .unknown:
      break
    }
  }

  private func shareDeletionMeta(_ share: ShareRecord) -> String {
    if let token = share.token, !token.isEmpty {
      let preview = token.count > 10 ? "\(token.prefix(6))…\(token.suffix(4))" : token
      return "\(share.type.title) · \(preview)"
    }
    return "\(share.type.title) · \(share.name)"
  }

  private func archiveWithUndo(_ share: ShareRecord) {
    Task {
      let token = await store.delete(share, mode: .archive)
      if let token {
        syncBus.notifySharesChanged(source: .shares)
        notifications.show(
          title: "已归档「\(share.displayTitle)」",
          kind: .success,
          duration: 4.5,
          channel: "shares.archive",
          actionTitle: "撤销"
        ) {
          Task { @MainActor in
            if await store.restoreArchived(token) {
              syncBus.notifySharesChanged(source: .shares)
            }
          }
        }
      }
    }
  }

  private func deletePermanently(_ share: ShareRecord) {
    Task {
      _ = await store.delete(share, mode: .permanent)
      syncBus.notifySharesChanged(source: .shares)
    }
  }

  private func handleNavigationTarget(_ target: DeepLinkTarget?) {
    guard case .share(let type, let name, let token) = target else { return }
    if let type, let name {
      let route: SharesRoute =
        token.map {
          .edit(type: type, name: name, token: $0)
        } ?? .createSource(type: type, name: name)
      activeSheet = .editor(route)
    }
    coordinator.consumeTarget {
      if case .share = $0 { return true }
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
  case export(ShareRecord)
  case editor(SharesRoute)
  case qr(ShareQRPresentation)
  case logs

  var id: String {
    switch self {
    case .export(let share): "export-\(share.id)"
    case .editor(let route): "editor-\(route)"
    case .qr(let qr): "qr-\(qr.id.uuidString)"
    case .logs: "logs"
    }
  }
}

private enum ShareDeletion: Identifiable {
  case single(ShareRecord)
  case batch(count: Int)

  var id: String {
    switch self {
    case .single(let share): "single-\(share.id)"
    case .batch(let count): "batch-\(count)"
    }
  }
}

private struct ShareQRPresentation: Identifiable {
  let id = UUID()
  let title: String
  let url: URL
}
