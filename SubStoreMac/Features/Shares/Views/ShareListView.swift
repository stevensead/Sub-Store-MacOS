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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var store: SharesStore { tabStores.shares }
  private var isSectionActive: Bool { coordinator.isActive(section: .shares) }

  @State private var activeSheet: ActiveSheet?
  @State private var pendingEditRoute: SharesRoute?
  @State private var deletion: ShareDeletion?
  @State private var isReordering = false
  @State private var showsTagManager = false

  private var canAllowReorder: Bool {
    !store.isFiltering && !store.isSelectionMode
  }

  private var isDragReorderActive: Bool {
    isReordering && canAllowReorder
  }

  private var expiredTotalCount: Int {
    store.shares.filter(\.isExpired).count
  }

  private var subtitleText: String {
    if expiredTotalCount > 0 {
      return L10n.tr("%lld 条公开分享 · %lld 条已过期", store.shares.count, expiredTotalCount)
    }
    return L10n.tr("%lld 条公开分享链接", store.shares.count)
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      MacPageHeaderBar(
        L10n.tr("分享"),
        subtitle: subtitleText,
        searchText: $bindableStore.searchText,
        searchPrompt: L10n.tr("搜索分享名称、备注或 Token")
      ) {
        headerActions
      }

      ZStack {
        switch store.loadState {
        case .idle, .loading:
          MacCardGridSkeleton(
            cardHeight: SubStoreResourceCardHeight.share,
            cardCount: 6,
            showsFilterBar: true,
            showsMetricBand: false,
            accessibilityLabelText: L10n.tr("正在加载公开分享")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            VStack(spacing: 16) {
              EmptyStateCard(
                systemImage: "exclamationmark.triangle",
                title: L10n.tr("分享加载失败"),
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
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
      case .qr(let presentation):
        ShareQRCodeSheet(title: presentation.title, url: presentation.url)
          .environment(notifications)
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
    .sheet(item: $deletion) { item in
      switch item {
      case .single(let share):
        SubStoreConfirmSheet.resourceDelete(
          title: L10n.tr("删除分享"),
          subject: SubStoreConfirmSheet.Subject(
            icon: "square.and.arrow.up",
            name: share.displayTitle,
            meta: shareDeletionMeta(share)
          ),
          reason: L10n.tr("移到归档后可随时一键撤销或恢复；永久删除无法撤销，原分享链接将立即失效。"),
          onArchive: {
            archiveWithUndo(share)
          },
          onDelete: {
            deletePermanently(share)
          }
        )
      case .batch(let count):
        SubStoreConfirmSheet.resourceDelete(
          title: L10n.tr("批量删除分享"),
          subject: SubStoreConfirmSheet.Subject(
            icon: "square.and.arrow.up.on.square",
            name: L10n.tr("已选 %lld 条分享", count),
            meta: L10n.tr("公开分享链接")
          ),
          reason: L10n.tr("移到归档后可随时恢复；永久删除将使这 %lld 条分享链接立即失效且无法撤销。", count),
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
      if case .succeeded(let message) = state,
        store.lastWriteWasArchiveSuccess || message == L10n.tr("已移到归档")
      {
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
    .onChange(of: canAllowReorder) { _, allowed in
      if !allowed && isReordering {
        isReordering = false
      }
    }
  }

  // MARK: - 顶栏操作区

  @ViewBuilder
  private var headerActions: some View {
    if store.isSelectionMode {
      MacHeaderActionButton(
        title: L10n.tr("完成"),
        systemImage: "checklist",
        isActive: true,
        help: L10n.tr("退出多选批量清理模式"),
        accessibilityIdentifierValue: "完成分享多选"
      ) {
        withAnimation(.snappy) {
          store.exitSelectionMode()
        }
      }
    } else {
      if !store.shares.isEmpty {
        MacHeaderActionButton(
          title: L10n.tr("多选"),
          systemImage: "checklist",
          help: L10n.tr("进入多选批量清理模式"),
          accessibilityIdentifierValue: "进入分享多选"
        ) {
          withAnimation(.snappy) {
            store.isSelectionMode = true
          }
        }
      }

      MacHeaderActionButton(
        title: L10n.tr("刷新"),
        systemImage: "arrow.clockwise",
        isLoading: store.loadState == .refreshing,
        help: L10n.tr("刷新分享列表（⌘R）"),
        accessibilityIdentifierValue: "刷新分享列表"
      ) {
        Task { await store.load(force: true) }
      }

      MacHeaderActionButton(
        title: L10n.tr("新建分享"),
        systemImage: "plus",
        style: .primary,
        help: L10n.tr("新建公开分享（⌘N）"),
        accessibilityIdentifierValue: "新建分享"
      ) {
        activeSheet = .editor(.create)
      }
    }
  }

  // MARK: - 主卡片网格

  private var workspaceContent: some View {
    let filtered = store.filteredShares

    return VStack(spacing: 0) {
      if !store.tags.isEmpty {
        filterChipsRow
          .padding(.top, 12)
          .padding(.bottom, 10)
          .background(SubStorePalette.app)

        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      if store.shares.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "square.and.arrow.up",
            title: L10n.tr("还没有公开分享"),
            message: L10n.tr("为单条订阅、组合订阅或文件生成带过期时间、精确日期或访问次数限制的独立分享链接。"),
            tone: .blue,
            actionTitle: L10n.tr("新建分享"),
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
      } else if filtered.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的分享"),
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
          sections: makeNativeShareSections(filtered: filtered),
          topContentInset: 8,
          bottomContentInset: 64,
          callbacks: makeNativeShareCallbacks(filtered: filtered)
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
            .id(SharesStore.ListFilter.all)

            ForEach(orderedTags, id: \.self) { tag in
              let filter = SharesStore.ListFilter.tag(tag)
              SubStoreFilterChip(verbatim: tag, selected: store.listFilter == filter) {
                selectFilter(filter, scrollProxy: scrollProxy)
              }
              .id(filter)
            }
            if store.hasUntaggedShares {
              SubStoreFilterChip(L10n.tr("未分组"), selected: store.listFilter == .untagged) {
                selectFilter(.untagged, scrollProxy: scrollProxy)
              }
              .id(SharesStore.ListFilter.untagged)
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
      .accessibilityIdentifier("分享页管理标签按钮")
    }
  }

  private func selectFilter(_ filter: SharesStore.ListFilter, scrollProxy: ScrollViewProxy) {
    store.listFilter = filter
    withAnimation(reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut) {
      scrollProxy.scrollTo(filter, anchor: .center)
    }
  }

  // MARK: - 原生 NSCollectionView 数据与交互映射

  private func makeNativeShareSections(filtered: [ShareRecord]) -> [MacNativeGridSectionModel] {
    var sections: [MacNativeGridSectionModel] = []
    let visibleKnownTypes = ShareResourceType.knownCases.filter { type in
      filtered.contains { $0.type == type }
    }
    let firstKnownType = visibleKnownTypes.first

    for type in visibleKnownTypes {
      let shares = filtered.filter { $0.type == type }
      let showsReorder = type == firstKnownType && canAllowReorder && store.shares.count > 1
      sections.append(
        MacNativeGridSectionModel(
          id: "share-group:\(type.rawValue)",
          title: type.title,
          count: shares.count,
          topPadding: type == firstKnownType
            ? SubStoreMetrics.Spacing.sectionTopFirst
            : SubStoreMetrics.Spacing.sectionTopSubsequent,
          trailingActionTitle: showsReorder
            ? (isReordering ? L10n.tr("完成排序") : L10n.tr("排序")) : nil,
          trailingActionSystemImage: showsReorder
            ? (isReordering ? "checkmark" : "arrow.up.arrow.down") : nil,
          trailingActionIsActive: showsReorder && isReordering,
          trailingActionAccessibilityIdentifier: showsReorder ? "列表排序模式开关" : nil,
          canReorderItems: isDragReorderActive,
          items: shares.map { makeShareCardModel($0, groupType: type) }
        )
      )
    }

    let unknown = filtered.filter {
      if case .unknown = $0.type { return true }
      return false
    }
    if !unknown.isEmpty {
      sections.append(
        MacNativeGridSectionModel(
          id: "share-group:unknown",
          title: L10n.tr("未知类型"),
          count: unknown.count,
          topPadding: visibleKnownTypes.isEmpty
            ? SubStoreMetrics.Spacing.sectionTopFirst
            : SubStoreMetrics.Spacing.sectionTopSubsequent,
          canReorderItems: false,
          items: unknown.map { makeShareCardModel($0, groupType: nil) }
        )
      )
    }
    return sections
  }

  private func makeShareCardModel(
    _ share: ShareRecord,
    groupType: ShareResourceType?
  ) -> MacNativeCardModel {
    let hasPublicURL = store.publicURL(for: share) != nil
    let isSelected = store.isSelectionMode && store.selectedIDs.contains(share.id)
    let statusTone: SubStoreTone =
      switch share.expirationStatus {
      case .valid: .ok
      case .expiringSoon: .warn
      case .expired: .bad
      }

    let subtitle: String
    if let remark = share.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !remark.isEmpty {
      subtitle = remark
    } else {
      subtitle = "\(share.type.title) · \(share.name)"
    }

    let rawTags = share.tag ?? []
    var tags = rawTags.prefix(3).map { MacNativeCardTagModel(text: $0) }
    if rawTags.count > 3 {
      tags.append(MacNativeCardTagModel(text: "+\(rawTags.count - 3)"))
    }

    let progress = shareExpirationProgress(share)
    let ratioLabel: String? =
      progress.map { value in
        share.isExpired ? "100%" : "\(Int((value * 100).rounded()))%"
      }
    let metricTone: MacNativeMetricTextTone =
      switch share.expirationStatus {
      case .valid: .normal
      case .expiringSoon: .warn
      case .expired: .bad
      }
    let barColor: MacNativeProgressColorKind =
      switch share.expirationStatus {
      case .valid: .validGreen
      case .expiringSoon: .limitWarn
      case .expired: .limitBad
      }

    var buttons: [MacNativeCardFooterButtonModel] = [
      MacNativeCardFooterButtonModel(
        id: "edit",
        title: L10n.tr("编辑"),
        systemImage: "pencil",
        isPrimary: true,
        isEnabled: share.token != nil,
        helpText: share.token != nil ? L10n.tr("编辑分享策略") : L10n.tr("当前分享缺少 Token，暂不支持编辑"),
        accessibilityIdentifier: "编辑分享-\(share.name)"
      ),
      MacNativeCardFooterButtonModel(
        id: "export",
        title: L10n.tr("导出"),
        systemImage: "square.and.arrow.up",
        helpText: L10n.tr("导出客户端分享链接"),
        accessibilityIdentifier: "导出分享-\(share.name)"
      ),
    ]
    if hasPublicURL {
      buttons.append(
        MacNativeCardFooterButtonModel(
          id: "qr",
          title: L10n.tr("二维码"),
          systemImage: "qrcode",
          helpText: L10n.tr("查看二维码与保存 PNG"),
          accessibilityIdentifier: "分享二维码-\(share.name)"
        )
      )
    }
    if hasPublicURL {
      buttons.append(
        MacNativeCardFooterButtonModel(
          id: "copy",
          title: L10n.tr("复制"),
          systemImage: "doc.on.doc",
          helpText: L10n.tr("复制公开分享链接"),
          accessibilityIdentifier: "复制分享链接-\(share.name)",
          alignsTrailing: true
        )
      )
    }

    let reordering = isDragReorderActive && groupType != nil
    let dragPayload = groupType.map { "share:\($0.rawValue):\(share.id)" }

    return MacNativeCardModel(
      id: share.id,
      accessibilityIdentifier: "分享-\(share.name)",
      title: share.displayTitle,
      subtitle: subtitle,
      tags: tags,
      iconURL: preferences.showResourceIcons ? share.icon : nil,
      isIconColor: share.isIconColor ?? preferences.defaultResourceIconColor,
      iconFit: share.iconFit ?? preferences.defaultResourceIconFit,
      fallbackSystemImage: share.type.systemImage,
      trailingBadgeText: share.expirationStatus.title,
      trailingBadgeStyle: .pill(statusTone),
      selectionIndicator: store.isSelectionMode ? isSelected : nil,
      selectionFooterHint: store.isSelectionMode
        ? (isSelected ? L10n.tr("已加入批量清理队列") : L10n.tr("点击卡片选择此分享")) : nil,
      metricBand: MacNativeCardMetricBand(
        primaryText: share.expirationSummary,
        primaryTone: metricTone,
        trailingText: ratioLabel,
        progress: progress,
        progressColorKind: barColor,
        isLoading: false
      ),
      footerButtons: buttons,
      isSelected: isSelected,
      isReordering: reordering,
      fixedHeight: SubStoreResourceCardHeight.share,
      dragPayload: dragPayload
    )
  }

  private func shareExpirationProgress(_ share: ShareRecord) -> Double? {
    switch share.effectiveExpirationMode {
    case .forever, .unknown:
      return nil
    case .count:
      guard let total = share.count, total > 0 else {
        return share.isExpired ? 1 : 0
      }
      let used = max(0, share.usedCount ?? 0)
      return min(max(Double(used) / Double(total), 0), 1)
    case .duration, .dateTime:
      if share.isExpired {
        return 1
      }
      guard let expires = share.expirationDate else { return nil }
      if let created = share.createdDate, expires > created {
        let total = expires.timeIntervalSince(created)
        let elapsed = Date.now.timeIntervalSince(created)
        return min(max(elapsed / total, 0.04), 1)
      }
      let remaining = max(0, expires.timeIntervalSinceNow)
      let referenceWindow: TimeInterval = 30 * 86_400
      return min(max(1 - remaining / referenceWindow, 0.08), 0.98)
    }
  }

  private func makeNativeShareCallbacks(filtered: [ShareRecord]) -> MacNativeResourceGridCallbacks {
    let map = Dictionary(uniqueKeysWithValues: filtered.map { ($0.id, $0) })
    return MacNativeResourceGridCallbacks(
      onPrimaryTap: { itemID in
        guard let share = map[itemID] else { return }
        if store.isSelectionMode {
          store.toggleSelection(share)
        } else {
          activeSheet = .export(share)
        }
      },
      onFooterButtonTap: { itemID, buttonID in
        guard let share = map[itemID] else { return }
        switch buttonID {
        case "export": activeSheet = .export(share)
        case "qr":
          if let url = store.publicURL(for: share) {
            activeSheet = .qr(ShareQRPresentation(title: share.displayTitle, url: url))
          }
        case "edit":
          if let token = share.token {
            activeSheet = .editor(.edit(type: share.type, name: share.name, token: token))
          }
        case "copy":
          if let url = store.publicURL(for: share) {
            copyLink(url, title: share.displayTitle)
          }
        default: break
        }
      },
      onSectionTrailingAction: { _ in
        isReordering.toggle()
      },
      onContextMenu: { itemID in
        guard let share = map[itemID] else { return nil }
        let groupType = ShareResourceType.knownCases.contains(share.type) ? share.type : nil
        return makeNativeShareMenu(share, groupType: groupType)
      },
      onMoveItem: { sectionID, fromIndex, toIndex in
        let prefix = "share-group:"
        guard sectionID.hasPrefix(prefix) else { return }
        let rawType = String(sectionID.dropFirst(prefix.count))
        guard let groupType = ShareResourceType.knownCases.first(where: { $0.rawValue == rawType })
        else { return }
        Task {
          await store.move(type: groupType, from: IndexSet(integer: fromIndex), to: toIndex)
        }
      }
    )
  }

  private func makeNativeShareMenu(
    _ share: ShareRecord,
    groupType: ShareResourceType?
  ) -> NSMenu {
    let menu = NSMenu()
    let groupShares = groupType.map { type in store.shares.filter { $0.type == type } } ?? []
    let index = groupShares.firstIndex(where: { $0.id == share.id })
    let total = groupShares.count

    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("导出客户端链接…"), systemImage: "square.and.arrow.up.on.square"
      ) {
        activeSheet = .export(share)
      }
    )
    if let url = store.publicURL(for: share) {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("显示二维码与保存 PNG…"), systemImage: "qrcode") {
          activeSheet = .qr(ShareQRPresentation(title: share.displayTitle, url: url))
        }
      )
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("复制分享链接"), systemImage: "doc.on.doc") {
          copyLink(url, title: share.displayTitle)
        }
      )
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("在浏览器打开"), systemImage: "safari") {
          openURL(url)
        }
      )
    }
    if let token = share.token {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("编辑分享…"), systemImage: "pencil") {
          activeSheet = .editor(.edit(type: share.type, name: share.name, token: token))
        }
      )
    }
    if ShareResourceType.knownCases.contains(share.type) {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("定位并打开原资源"), systemImage: "arrow.up.forward.app") {
          locateOriginalResource(share)
        }
      )
    }
    if let groupType, canAllowReorder, let index, total > 1 {
      menu.addItem(.separator())
      if index > 0 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("置顶"), systemImage: "arrow.up.to.line") {
            Task { await store.move(type: groupType, from: IndexSet(integer: index), to: 0) }
          }
        )
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("上移一位"), systemImage: "arrow.up") {
            Task {
              await store.move(type: groupType, from: IndexSet(integer: index), to: index - 1)
            }
          }
        )
      }
      if index < total - 1 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("下移一位"), systemImage: "arrow.down") {
            Task {
              await store.move(type: groupType, from: IndexSet(integer: index), to: index + 2)
            }
          }
        )
      }
    }
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("移到归档"), systemImage: "archivebox") {
        archiveWithUndo(share)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("删除…"), systemImage: "trash", isDestructive: true) {
        deletion = .single(share)
      }
    )
    return menu
  }

  // MARK: - 多选底部操作栏

  @ViewBuilder
  private var selectionTray: some View {
    if store.isSelectionMode {
      FormBottomActionBar {
        Button(L10n.tr("全选")) {
          store.toggleSelectAll()
        }
        .buttonStyle(.secondary(.regular))

        Button(
          store.expiredCount > 0
            ? L10n.tr("选已过期 (%lld)", store.expiredCount)
            : L10n.tr("选已过期")
        ) {
          store.selectExpired()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(store.expiredCount == 0)
        .accessibilityIdentifier("一键选中已过期分享")

        Spacer()

        Button(L10n.tr("取消")) {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .buttonStyle(.quiet(.regular))

        Button {
          deletion = .batch(count: store.selectedCount)
        } label: {
          Label(L10n.tr("删除所选 (%lld)", store.selectedCount), systemImage: "trash")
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
      title: L10n.tr("已复制「%@」分享链接", title),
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
          title: L10n.tr("已归档「%@」", share.displayTitle),
          kind: .success,
          duration: 4.5,
          channel: "shares.archive",
          actionTitle: L10n.tr("撤销")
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
    case .manageBackends, .toggleSidebar:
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
