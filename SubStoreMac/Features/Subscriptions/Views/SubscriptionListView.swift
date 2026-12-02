import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 订阅 & 组合桌面工作台：
/// - 顶部支持全部 / 单条订阅 / 组合订阅分段切换与分类数量统计徽章；
/// - 标签横向筛选条（`all` / 自定义标签 / 远程 / 本地 / `untagged`）+ 原生 `.searchable` 搜索框；
/// - 单击行弹出 14 客户端官方彩色导出 Sheet，Hover 显现快速导出/预览/复制链接，右键 `ContextMenu` 完整覆盖桌面操作；
/// - 支持拖拽排序写回服务端 `sort` 接口、归档删除后全局 Toast 一键 Undo 撤销恢复。
struct SubscriptionListView: View {
  enum CategoryScope: String, CaseIterable, Identifiable, Sendable {
    case all
    case subscriptions
    case collections

    var id: Self { self }

    var title: String {
      switch self {
      case .all: "全部"
      case .subscriptions: "单条订阅"
      case .collections: "组合订阅"
      }
    }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(\.openURL) private var openURL

  private var store: SubscriptionsStore { tabStores.subscriptions }
  private var isSectionActive: Bool { coordinator.isActive(section: .subscriptions) }

  @State private var categoryScope: CategoryScope = .all
  @State private var activeExportItem: SubscriptionExportTargetItem?
  @State private var pendingDeletion: PendingDeletion?
  @State private var previewPresentation: ListPreviewPresentation?
  @State private var previewError: String?
  @State private var previewTask: Task<Void, Never>?
  @State private var showsImporter = false
  @State private var activeEditorSheet: SubscriptionEditorSheet?
  @State private var pendingCreateEditor: (route: SubscriptionsRoute, source: SubscriptionSource)?
  @State private var pendingImportAfterWizard = false
  @State private var createShareTarget: ShareSourceRoute?

  private var visibleSubscriptions: [Subscription] {
    categoryScope == .collections ? [] : store.filteredSubscriptions
  }

  private var visibleCollections: [Collection] {
    categoryScope == .subscriptions ? [] : store.filteredCollections
  }

  private var canReorder: Bool {
    !store.isFiltering
  }

  var body: some View {
    @Bindable var bindableStore = store

    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载订阅与组合…")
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
              title: "订阅加载失败",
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
    .navigationTitle("订阅")
    .navigationSubtitle(
      "\(store.subscriptions.count) 条单条 · \(store.collections.count) 个组合"
    )
    .searchable(
      text: $bindableStore.searchText,
      placement: .toolbar,
      prompt: "搜索订阅名称、备注或标签"
    )
    .toolbar {
      toolbarItems
    }
    .sheet(item: $activeExportItem) { item in
      SubscriptionExportSheet(item: item, store: store)
        .environment(preferences)
        .environment(notifications)
    }
    .sheet(item: $previewPresentation) { presentation in
      SubscriptionPreviewView(
        title: presentation.displayTitle,
        result: presentation.result,
        store: store
      ) {
        try await store.preview(kind: presentation.kind, name: presentation.name)
      }
      .environment(notifications)
    }
    .sheet(item: $pendingDeletion) { item in
      SubStoreConfirmSheet.resourceDelete(
        title: item.kind == .collection ? "删除组合订阅" : "删除单条订阅",
        subject: SubStoreConfirmSheet.Subject(
          icon: item.systemImage,
          name: item.displayTitle,
          meta: item.meta
        ),
        reason: "移到归档后可随时一键撤销或在归档回收站中恢复；永久删除无法撤销。",
        onArchive: {
          delete(item, mode: .archive)
        },
        onDelete: {
          delete(item, mode: .permanent)
        }
      )
    }
    .sheet(
      item: $activeEditorSheet,
      onDismiss: {
        if let pending = pendingCreateEditor {
          pendingCreateEditor = nil
          activeEditorSheet = .editor(route: pending.route, initialSource: pending.source)
        } else if pendingImportAfterWizard {
          pendingImportAfterWizard = false
          showsImporter = true
        }
      }
    ) { sheet in
      switch sheet {
      case .newTypeWizard:
        NewSubscriptionTypeSheet(
          onSelect: { route, source in
            pendingCreateEditor = (route, source)
            activeEditorSheet = nil
          },
          onImport: {
            pendingImportAfterWizard = true
            activeEditorSheet = nil
          }
        )
      case .editor(let route, let initialSource):
        SubscriptionEditorView(
          route: route,
          initialSource: initialSource,
          store: store,
          onClose: { activeEditorSheet = nil },
          onDidMutate: { syncBus.notifySubscriptionsChanged(source: .subscriptions) }
        )
        .environment(appState)
        .environment(notifications)
        .environment(syncBus)
      }
    }
    .fileImporter(
      isPresented: $showsImporter,
      allowedContentTypes: [.json],
      allowsMultipleSelection: false
    ) { result in
      Task { await importFile(result) }
    }
    .alert(
      "预览失败",
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button("好") { previewError = nil }
    } message: {
      Text(previewError ?? "")
    }
    .sheet(item: $createShareTarget) { target in
      CreateShareFromResourceView(type: target.type, name: target.name)
        .environment(appState)
        .environment(notifications)
        .environment(syncBus)
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state, message == "已移到归档" {
        return
      }
      notifications.update(state, channel: "subscriptions.write")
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
      previewTask?.cancel()
    }
  }

  // MARK: - 桌面工具栏

  @ToolbarContentBuilder
  private var toolbarItems: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      Button {
        toggleQuotaBackgroundMode()
      } label: {
        Label(
          preferences.quotaDisplayMode == .progressBackground ? "配额环视图" : "流量进度卡片",
          systemImage: preferences.quotaDisplayMode == .progressBackground
            ? "circle.dashed" : "rectangle.fill.on.rectangle.fill"
        )
      }
      .help(
        preferences.quotaDisplayMode == .progressBackground
          ? "切换为配额环卡片样式"
          : "切换为流量进度背景卡片样式"
      )

      Button {
        store.refreshAllFlows()
      } label: {
        Label("刷新流量", systemImage: "gauge.with.dots.needle.33percent")
      }
      .help("批量刷新全部远程订阅流量")
      .disabled(store.subscriptions.isEmpty)

      Button {
        Task { await store.load(force: true) }
      } label: {
        if store.loadState == .refreshing {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("刷新列表", systemImage: "arrow.clockwise")
        }
      }
      .help("重新加载订阅与组合列表 (⌘R)")

      Menu {
        Button("新建单条远程订阅…", systemImage: "link") {
          activeEditorSheet = .editor(route: .create(.subscription), initialSource: .remote)
        }
        Button("新建单条本地订阅…", systemImage: "doc.plaintext") {
          activeEditorSheet = .editor(route: .create(.subscription), initialSource: .local)
        }
        Button("新建组合订阅…", systemImage: "square.stack.3d.up") {
          activeEditorSheet = .editor(route: .create(.collection), initialSource: .remote)
        }
        Divider()
        Button("导入 Sub-Store JSON 定义…", systemImage: "square.and.arrow.down") {
          showsImporter = true
        }
        Button("打开新建向导…", systemImage: "plus.rectangle.on.rectangle") {
          activeEditorSheet = .newTypeWizard
        }
        Divider()
        Button("清理后端缓存", systemImage: "sparkles") {
          refreshBackendCache()
        }
      } label: {
        Label("新建与导入", systemImage: "plus")
      }
      .help("新建或导入订阅 (⌘N)")
    }
  }

  // MARK: - 主工作台列表

  private var workspaceContent: some View {
    VStack(spacing: 0) {
      headerFilterBar

      Divider()
        .overlay(SubStorePalette.line)

      List {
        if store.subscriptions.isEmpty && store.collections.isEmpty {
          EmptyStateCard(
            systemImage: "rectangle.stack.badge.plus",
            title: "还没有订阅",
            message: "点击新建单条远程/本地订阅、组合订阅，或直接导入 Sub-Store JSON 定义。",
            tone: .blue,
            actionTitle: "新建订阅",
            actionSystemImage: "plus"
          ) {
            activeEditorSheet = .newTypeWizard
          }
          .frame(maxWidth: 480)
          .frame(maxWidth: .infinity)
          .padding(.top, 36)
          .plainRow()
        } else if visibleSubscriptions.isEmpty && visibleCollections.isEmpty {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: "没有匹配的订阅",
            message: "尝试更改搜索词、切换分类视角或清除标签筛选。",
            tone: .neutral,
            actionTitle: "重置筛选",
            actionSystemImage: "xmark.circle"
          ) {
            categoryScope = .all
            store.clearFilters()
          }
          .frame(maxWidth: 460)
          .frame(maxWidth: .infinity)
          .padding(.top, 36)
          .plainRow()
        } else {
          if !visibleSubscriptions.isEmpty {
            Section {
              if !preferences.subscriptionsSectionCollapsed || categoryScope == .subscriptions {
                ForEach(Array(visibleSubscriptions.enumerated()), id: \.element.id) {
                  index, subscription in
                  subscriptionRow(subscription, index: index, total: visibleSubscriptions.count)
                    .plainRow()
                }
                .onMove { offsets, destination in
                  guard canReorder else { return }
                  Task { await store.moveSubscriptions(from: offsets, to: destination) }
                }
              }
            } header: {
              collapsibleSectionHeader(
                title: "单条订阅",
                count: visibleSubscriptions.count,
                collapsed: preferences.subscriptionsSectionCollapsed && categoryScope == .all,
                showsCollapseToggle: categoryScope == .all,
                topPadding: SubStoreMetrics.Spacing.sectionTopFirst
              ) {
                withAnimation(.snappy(duration: 0.2)) {
                  preferences.subscriptionsSectionCollapsed.toggle()
                }
              }
            }
          }

          if !visibleCollections.isEmpty {
            Section {
              if !preferences.collectionsSectionCollapsed || categoryScope == .collections {
                ForEach(Array(visibleCollections.enumerated()), id: \.element.id) {
                  index, collection in
                  collectionRow(collection, index: index, total: visibleCollections.count)
                    .plainRow()
                }
                .onMove { offsets, destination in
                  guard canReorder else { return }
                  Task { await store.moveCollections(from: offsets, to: destination) }
                }
              }
            } header: {
              collapsibleSectionHeader(
                title: "组合订阅",
                count: visibleCollections.count,
                collapsed: preferences.collectionsSectionCollapsed && categoryScope == .all,
                showsCollapseToggle: categoryScope == .all,
                topPadding: visibleSubscriptions.isEmpty
                  ? SubStoreMetrics.Spacing.sectionTopFirst
                  : SubStoreMetrics.Spacing.sectionTopSubsequent
              ) {
                withAnimation(.snappy(duration: 0.2)) {
                  preferences.collectionsSectionCollapsed.toggle()
                }
              }
            }
          }
        }
      }
      .plainList(bottomMargin: SubStoreMetrics.Spacing.tabBottomClearance)
    }
    .background(SubStorePalette.app)
  }

  private var headerFilterBar: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        SubStoreSegmented(
          selection: $categoryScope,
          options: CategoryScope.allCases,
          small: true
        ) { scope in
          switch scope {
          case .all:
            Text("全部 (\(store.subscriptions.count + store.collections.count))")
          case .subscriptions:
            Text("单条订阅 (\(store.subscriptions.count))")
          case .collections:
            Text("组合订阅 (\(store.collections.count))")
          }
        }
        .frame(maxWidth: 360)
        .accessibilityIdentifier("订阅分类切换")

        Spacer(minLength: 8)

        if canReorder && (!store.subscriptions.isEmpty || !store.collections.isEmpty) {
          Label("支持拖拽排序 · 单击行导出 14 客户端", systemImage: "hand.draw")
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        } else if store.isFiltering {
          Button("清除筛选") {
            store.clearFilters()
          }
          .buttonStyle(.quiet(.small))
        }
      }

      ScrollView(.horizontal) {
        HStack(spacing: 7) {
          SubStoreFilterChip("全部标签", selected: store.listFilter == .all) {
            store.listFilter = .all
          }
          ForEach(store.tags, id: \.self) { tag in
            SubStoreFilterChip(
              Text(verbatim: tag),
              selected: store.listFilter == .tag(tag)
            ) {
              store.listFilter = .tag(tag)
            }
          }
          if store.hasRemoteSubscriptions && categoryScope != .collections {
            SubStoreFilterChip("远程订阅", selected: store.listFilter == .remote) {
              store.listFilter = .remote
            }
          }
          if store.hasLocalSubscriptions && categoryScope != .collections {
            SubStoreFilterChip("本地订阅", selected: store.listFilter == .local) {
              store.listFilter = .local
            }
          }
          if !store.tags.isEmpty && store.hasUntaggedItems {
            SubStoreFilterChip("未分组", selected: store.listFilter == .untagged) {
              store.listFilter = .untagged
            }
          }
        }
        .padding(.vertical, 2)
      }
      .scrollIndicators(.hidden)
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 12)
    .background(SubStorePalette.app)
  }

  private func collapsibleSectionHeader(
    title: LocalizedStringKey,
    count: Int,
    collapsed: Bool,
    showsCollapseToggle: Bool,
    topPadding: CGFloat,
    action: @escaping () -> Void
  ) -> some View {
    SubStoreSectionTitle(text: Text(title), count: count, topPadding: topPadding) {
      if showsCollapseToggle {
        Button(action: action) {
          Image(systemName: collapsed ? "chevron.right" : "chevron.down")
            .font(SubStoreTypography.icon(11, .semibold))
            .foregroundStyle(SubStorePalette.faint)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(collapsed ? "展开分组" : "折叠分组")
      }
    }
  }

  // MARK: - 单条与组合行构造

  private func subscriptionRow(_ subscription: Subscription, index: Int, total: Int) -> some View {
    let previewKey = SubscriptionsStore.previewKey(kind: .subscription, name: subscription.name)
    let isPreviewing = store.previewingKey == previewKey
    let showsRing = preferences.quotaDisplayMode == .ringAndText
    let showsText = preferences.quotaDisplayMode != .hidden
    let usesProgressBackground = preferences.quotaDisplayMode == .progressBackground

    return SubscriptionRowView(
      subscription: subscription,
      flowStates: store.flowStates,
      isPreviewing: isPreviewing,
      showsQuotaRing: showsRing,
      showsQuotaText: showsText,
      usesProgressBackground: usesProgressBackground,
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      onExport: { openExportSheet(for: subscription) },
      onPreview: {
        preview(
          kind: .subscription, name: subscription.name,
          displayTitle: displayTitle(for: subscription))
      },
      onCopyLink: { copyDownloadLink(kind: .subscription, name: subscription.name) }
    )
    .onTapGesture {
      openExportSheet(for: subscription)
    }
    .accessibilityIdentifier("订阅资源-\(subscription.name)")
    .contextMenu {
      subscriptionContextMenu(subscription, index: index, total: total)
    }
    .onAppear {
      if subscription.source == .remote {
        store.requestFlowIfNeeded(for: subscription.name)
      }
    }
  }

  private func collectionRow(_ collection: Collection, index: Int, total: Int) -> some View {
    let previewKey = SubscriptionsStore.previewKey(kind: .collection, name: collection.name)
    let isPreviewing = store.previewingKey == previewKey
    let showsRing = preferences.quotaDisplayMode == .ringAndText
    let showsText = preferences.quotaDisplayMode != .hidden
    let usesProgressBackground = preferences.quotaDisplayMode == .progressBackground

    return SubscriptionRowView(
      collection: collection,
      flowStates: store.flowStates,
      isPreviewing: isPreviewing,
      showsQuotaRing: showsRing,
      showsQuotaText: showsText,
      usesProgressBackground: usesProgressBackground,
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      onExport: { openExportSheet(for: collection) },
      onPreview: {
        preview(
          kind: .collection, name: collection.name, displayTitle: displayTitle(for: collection))
      },
      onCopyLink: { copyDownloadLink(kind: .collection, name: collection.name) }
    )
    .onTapGesture {
      openExportSheet(for: collection)
    }
    .accessibilityIdentifier("组合订阅资源-\(collection.name)")
    .contextMenu {
      collectionContextMenu(collection, index: index, total: total)
    }
    .onAppear {
      if collection.firstSubFlow != false, let first = collection.subscriptions.first {
        store.requestFlowIfNeeded(for: first)
      }
    }
  }

  // MARK: - 右键菜单

  @ViewBuilder
  private func subscriptionContextMenu(_ subscription: Subscription, index: Int, total: Int)
    -> some View
  {
    let homepageURL = homepageURL(for: subscription.name)

    Button("导出 14 客户端链接…", systemImage: "square.and.arrow.up.on.square") {
      openExportSheet(for: subscription)
    }
    Button("复制通用订阅链接", systemImage: "doc.on.doc") {
      copyDownloadLink(kind: .subscription, name: subscription.name)
    }
    Button("节点对比预览…", systemImage: "eye") {
      preview(
        kind: .subscription,
        name: subscription.name,
        displayTitle: displayTitle(for: subscription)
      )
    }
    Divider()
    Button("编辑订阅配置…", systemImage: "pencil") {
      activeEditorSheet = .editor(
        route: .editSubscription(subscription.name),
        initialSource: subscription.source
      )
    }
    Button("创建公开分享…", systemImage: "paperplane") {
      createShareTarget = ShareSourceRoute(type: .subscription, name: subscription.name)
    }
    Button("克隆配置", systemImage: "plus.square.on.square") {
      Task {
        if await store.cloneSubscription(subscription) != nil {
          syncBus.notifySubscriptionsChanged(source: .subscriptions)
        }
      }
    }
    if subscription.source == .remote {
      Button("刷新单条流量", systemImage: "arrow.clockwise") {
        Task { await store.refreshFlow(name: subscription.name) }
      }
    }
    if let homepageURL {
      Button("打开官网", systemImage: "safari") {
        openURL(homepageURL)
      }
    }
    if canReorder && total > 1 {
      Divider()
      if index > 0 {
        Button("置顶", systemImage: "arrow.up.to.line") {
          Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: 0) }
        }
        Button("上移一位", systemImage: "arrow.up") {
          Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: index - 1) }
        }
      }
      if index < total - 1 {
        Button("下移一位", systemImage: "arrow.down") {
          Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: index + 2) }
        }
      }
    }
    Divider()
    Button("保存原始 JSON 定义…", systemImage: "curlybraces") {
      saveDefinitionJSON(kind: .subscription, name: subscription.name)
    }
    Button("归档 / 删除…", systemImage: "trash", role: .destructive) {
      pendingDeletion = PendingDeletion(subscription: subscription)
    }
  }

  @ViewBuilder
  private func collectionContextMenu(_ collection: Collection, index: Int, total: Int) -> some View
  {
    let flowName = collection.firstSubFlow != false ? collection.subscriptions.first : nil
    let homepageURL = flowName.flatMap { homepageURL(for: $0) }

    Button("导出 14 客户端链接…", systemImage: "square.and.arrow.up.on.square") {
      openExportSheet(for: collection)
    }
    Button("复制通用订阅链接", systemImage: "doc.on.doc") {
      copyDownloadLink(kind: .collection, name: collection.name)
    }
    Button("节点对比预览…", systemImage: "eye") {
      preview(
        kind: .collection,
        name: collection.name,
        displayTitle: displayTitle(for: collection)
      )
    }
    Divider()
    Button("编辑组合配置…", systemImage: "pencil") {
      activeEditorSheet = .editor(
        route: .editCollection(collection.name),
        initialSource: .remote
      )
    }
    Button("创建公开分享…", systemImage: "paperplane") {
      createShareTarget = ShareSourceRoute(type: .collection, name: collection.name)
    }
    Button("克隆配置", systemImage: "plus.square.on.square") {
      Task {
        if await store.cloneCollection(collection) != nil {
          syncBus.notifySubscriptionsChanged(source: .subscriptions)
        }
      }
    }
    if let flowName {
      Button("刷新首个来源流量", systemImage: "arrow.clockwise") {
        Task { await store.refreshFlow(name: flowName) }
      }
    }
    if let homepageURL {
      Button("打开官网", systemImage: "safari") {
        openURL(homepageURL)
      }
    }
    if canReorder && total > 1 {
      Divider()
      if index > 0 {
        Button("置顶", systemImage: "arrow.up.to.line") {
          Task { await store.moveCollections(from: IndexSet(integer: index), to: 0) }
        }
        Button("上移一位", systemImage: "arrow.up") {
          Task { await store.moveCollections(from: IndexSet(integer: index), to: index - 1) }
        }
      }
      if index < total - 1 {
        Button("下移一位", systemImage: "arrow.down") {
          Task { await store.moveCollections(from: IndexSet(integer: index), to: index + 2) }
        }
      }
    }
    Divider()
    Button("保存原始 JSON 定义…", systemImage: "curlybraces") {
      saveDefinitionJSON(kind: .collection, name: collection.name)
    }
    Button("归档 / 删除…", systemImage: "trash", role: .destructive) {
      pendingDeletion = PendingDeletion(collection: collection)
    }
  }

  // MARK: - 业务动作

  private func toggleQuotaBackgroundMode() {
    withAnimation(.snappy(duration: 0.2)) {
      preferences.quotaDisplayMode =
        preferences.quotaDisplayMode == .progressBackground ? .ringAndText : .progressBackground
    }
  }

  private func displayTitle(for subscription: Subscription) -> String {
    let trimmed = subscription.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed?.isEmpty == false ? trimmed : nil) ?? subscription.name
  }

  private func displayTitle(for collection: Collection) -> String {
    let trimmed = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed?.isEmpty == false ? trimmed : nil) ?? collection.name
  }

  private func openExportSheet(for subscription: Subscription) {
    let title = displayTitle(for: subscription)
    let subtitle: String
    if case .available(let flow) = store.flowStates[subscription.name] {
      subtitle = SubscriptionFlowCaption.formatFlowSummary(flow)
    } else {
      subtitle = subscription.source == .remote ? "远程单条订阅" : "本地单条订阅"
    }
    activeExportItem = SubscriptionExportTargetItem(
      kind: .subscription,
      name: subscription.name,
      displayTitle: title,
      subtitle: subtitle,
      iconURL: subscription.icon,
      isIconColor: subscription.isIconColor != false,
      iconFit: subscription.iconFit ?? .contain,
      fallbackSystemImage: subscription.source == .remote ? "link" : "doc.plaintext"
    )
  }

  private func openExportSheet(for collection: Collection) {
    let title = displayTitle(for: collection)
    let subtitle: String
    if collection.firstSubFlow != false,
      let first = collection.subscriptions.first,
      case .available(let flow) = store.flowStates[first]
    {
      subtitle = SubscriptionFlowCaption.formatFlowSummary(flow)
    } else {
      subtitle = "组合订阅 · \(collection.subscriptions.count) 条来源"
    }
    activeExportItem = SubscriptionExportTargetItem(
      kind: .collection,
      name: collection.name,
      displayTitle: title,
      subtitle: subtitle,
      iconURL: collection.icon,
      isIconColor: collection.isIconColor != false,
      iconFit: collection.iconFit ?? .contain,
      fallbackSystemImage: "square.stack.3d.up"
    )
  }

  private func homepageURL(for flowName: String) -> URL? {
    guard
      !preferences.hideSubscriptionHomepageButton,
      case .available(let flow) = store.flowStates[flowName],
      let value = flow.appURL,
      let url = URL(string: value),
      ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    else {
      return nil
    }
    return url
  }

  private func archiveWithUndo(kind: SubscriptionResourceKind, name: String) {
    Task { @MainActor in
      let token = await store.delete(kind: kind, name: name, mode: .archive)
      if let token {
        syncBus.notifySubscriptionsChanged(source: .subscriptions)
        notifications.show(
          title: "已归档「\(name)」",
          kind: .success,
          duration: 4.8,
          channel: "subscriptions.archive",
          actionTitle: "撤销"
        ) {
          Task { @MainActor in
            if await store.restoreArchived(token) {
              syncBus.notifySubscriptionsChanged(source: .subscriptions)
            }
          }
        }
      }
    }
  }

  private func delete(_ value: PendingDeletion, mode: DeleteMode) {
    if mode == .archive {
      archiveWithUndo(kind: value.kind, name: value.name)
    } else {
      Task { @MainActor in
        _ = await store.delete(kind: value.kind, name: value.name, mode: .permanent)
        syncBus.notifySubscriptionsChanged(source: .subscriptions)
      }
    }
  }

  private func preview(kind: SubscriptionResourceKind, name: String, displayTitle: String) {
    previewTask?.cancel()
    previewError = nil
    previewTask = Task { @MainActor in
      do {
        let result = try await store.beginPreview(kind: kind, name: name)
        try Task.checkCancellation()
        previewPresentation = ListPreviewPresentation(
          result: result,
          kind: kind,
          name: name,
          displayTitle: displayTitle
        )
      } catch is CancellationError {
        return
      } catch {
        previewError = error.localizedDescription
      }
      previewTask = nil
    }
  }

  private func copyDownloadLink(kind: SubscriptionResourceKind, name: String) {
    guard
      let url = store.downloadURL(
        kind: kind,
        name: name,
        target: .universal,
        options: preferences.subscriptionDownloadOptions
      )
    else { return }
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: "已复制通用订阅链接",
      kind: .success,
      channel: "subscriptions.copy"
    )
  }

  private func saveDefinitionJSON(kind: SubscriptionResourceKind, name: String) {
    Task { @MainActor in
      guard let tempURL = await store.export(kind: kind, name: name, processed: false) else {
        return
      }
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "\(name).json"
      panel.allowedContentTypes = [.json]
      panel.canCreateDirectories = true
      guard panel.runModal() == .OK, let destination = panel.url else { return }
      do {
        let data = try Data(contentsOf: tempURL)
        try data.write(to: destination, options: .atomic)
        notifications.show(
          title: "已保存原始 JSON 至 \(destination.lastPathComponent)",
          kind: .success,
          channel: "subscriptions.export"
        )
      } catch {
        notifications.show(
          title: "保存失败：\(error.localizedDescription)",
          kind: .error,
          channel: "subscriptions.export"
        )
      }
    }
  }

  private func refreshBackendCache() {
    notifications.show(
      title: "正在清理后端缓存…",
      kind: .progress,
      channel: "backend.cache"
    )
    Task { @MainActor in
      do {
        try await appState.refreshBackendCache()
        syncBus.notifyAllChanged()
        await store.load(force: true)
        notifications.show(
          title: "后端缓存已清理并刷新",
          kind: .success,
          channel: "backend.cache"
        )
      } catch {
        notifications.show(
          title: "清理缓存失败：\(error.localizedDescription)",
          kind: .error,
          channel: "backend.cache"
        )
      }
    }
  }

  private func importFile(_ result: Result<[URL], Error>) async {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      do {
        let data = try Data(contentsOf: url)
        let imported = await store.importDefinitions(data: data)
        if imported > 0 {
          syncBus.notifySubscriptionsChanged(source: .subscriptions)
        }
      } catch {
        store.reportWriteError(error)
      }
    case .failure(let error):
      store.reportWriteError(error)
    }
  }

  private func handleCommand(_ command: NavigationCommand?) {
    guard let command, isSectionActive else { return }
    switch command.kind {
    case .create:
      coordinator.consumeCommand(command.id)
      activeEditorSheet = .newTypeWizard
    case .refresh:
      coordinator.consumeCommand(command.id)
      Task { await store.load(force: true) }
    case .manageBackends:
      break
    }
  }

  private func handleNavigationTarget() {
    guard let target = coordinator.target else { return }
    switch target {
    case .subscription(let name):
      coordinator.consumeTarget { $0 == target }
      if let sub = store.subscriptions.first(where: { $0.name == name }) {
        openExportSheet(for: sub)
      } else {
        store.searchText = name
      }
    case .collection(let name):
      coordinator.consumeTarget { $0 == target }
      if let col = store.collections.first(where: { $0.name == name }) {
        openExportSheet(for: col)
      } else {
        store.searchText = name
      }
    case .importedFile(let url, .subscriptions):
      coordinator.consumeTarget { $0 == target }
      Task {
        if let data = try? Data(contentsOf: url) {
          let imported = await store.importDefinitions(data: data)
          if imported > 0 {
            syncBus.notifySubscriptionsChanged(source: .subscriptions)
          }
        }
      }
    default:
      break
    }
  }
}

// MARK: - 内部状态载体与新建向导弹窗

private struct PendingDeletion: Identifiable {
  let kind: SubscriptionResourceKind
  let name: String
  let displayTitle: String
  let meta: String
  let systemImage: String

  var id: String { "\(kind.rawValue):\(name)" }

  init(subscription: Subscription) {
    self.kind = .subscription
    self.name = subscription.name
    let trimmed = subscription.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.displayTitle = (trimmed?.isEmpty == false ? trimmed : nil) ?? subscription.name
    self.meta =
      subscription.source == .remote
      ? "远程单条订阅 · \(subscription.name)" : "本地单条订阅 · \(subscription.name)"
    self.systemImage = subscription.source == .remote ? "link" : "doc.plaintext"
  }

  init(collection: Collection) {
    self.kind = .collection
    self.name = collection.name
    let trimmed = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.displayTitle = (trimmed?.isEmpty == false ? trimmed : nil) ?? collection.name
    self.meta = "组合订阅（\(collection.subscriptions.count) 条来源）· \(collection.name)"
    self.systemImage = "square.stack.3d.up"
  }
}

private struct ListPreviewPresentation: Identifiable {
  let id = UUID()
  let result: SubscriptionPreviewResult
  let kind: SubscriptionResourceKind
  let name: String
  let displayTitle: String
}

private enum SubscriptionEditorSheet: Identifiable {
  case newTypeWizard
  case editor(route: SubscriptionsRoute, initialSource: SubscriptionSource)

  var id: String {
    switch self {
    case .newTypeWizard:
      "newTypeWizard"
    case .editor(let route, let source):
      "editor-\(route.id)-\(source.rawValue)"
    }
  }
}
