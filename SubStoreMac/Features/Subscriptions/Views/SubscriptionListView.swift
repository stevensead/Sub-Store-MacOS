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
      case .all: L10n.tr("全部")
      case .subscriptions: L10n.tr("单条订阅")
      case .collections: L10n.tr("组合订阅")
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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
  @State private var isReordering = false
  @State private var showsTagManager = false

  private var visibleSubscriptions: [Subscription] {
    categoryScope == .collections ? [] : store.filteredSubscriptions
  }

  private var visibleCollections: [Collection] {
    categoryScope == .subscriptions ? [] : store.filteredCollections
  }

  private var canAllowReorder: Bool {
    !store.isFiltering
  }

  private var isDragReorderActive: Bool {
    isReordering && canAllowReorder
  }

  private var supportsShare: Bool {
    appState.environment?.supportsShare == true
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      MacPageHeaderBar(
        L10n.tr("订阅"),
        subtitle: L10n.tr(
          "%lld 条单条 · %lld 个组合", store.subscriptions.count, store.collections.count),
        searchText: $bindableStore.searchText,
        searchPrompt: L10n.tr("搜索订阅名称、备注或标签")
      ) {
        headerActions
      }

      ZStack {
        switch store.loadState {
        case .idle, .loading:
          MacCardGridSkeleton(
            cardHeight: SubStoreResourceCardHeight.subscription,
            cardCount: 9,
            showsFilterBar: true,
            showsMetricBand: true,
            accessibilityLabelText: L10n.tr("正在加载订阅与组合")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            VStack(spacing: 16) {
              EmptyStateCard(
                systemImage: "exclamationmark.triangle",
                title: L10n.tr("订阅加载失败"),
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
        title: item.kind == .collection ? L10n.tr("删除组合订阅") : L10n.tr("删除单条订阅"),
        subject: SubStoreConfirmSheet.Subject(
          icon: item.systemImage,
          name: item.displayTitle,
          meta: item.meta
        ),
        reason: L10n.tr("移到归档后可随时一键撤销或在归档回收站中恢复；永久删除无法撤销。"),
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
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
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
    .fileImporter(
      isPresented: $showsImporter,
      allowedContentTypes: [.json],
      allowsMultipleSelection: false
    ) { result in
      Task { await importFile(result) }
    }
    .alert(
      L10n.tr("预览失败"),
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button(L10n.tr("好")) { previewError = nil }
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
      if case .succeeded(let message) = state, message == L10n.tr("已移到归档") {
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
    .onChange(of: canAllowReorder) { _, allowed in
      if !allowed && isReordering {
        isReordering = false
      }
    }
    .onDisappear {
      previewTask?.cancel()
    }
  }

  // MARK: - 顶栏操作区

  @ViewBuilder
  private var headerActions: some View {
    let isProgressBg = preferences.quotaDisplayMode == .progressBackground

    MacHeaderActionButton(
      title: isProgressBg ? L10n.tr("进度底色") : L10n.tr("进度细条"),
      systemImage: isProgressBg ? "rectangle.split.1x2" : "chart.bar.xaxis",
      isActive: isProgressBg,
      help: isProgressBg ? L10n.tr("切换为内嵌进度细条卡片样式") : L10n.tr("切换为流量进度底色卡片样式"),
      accessibilityIdentifierValue: "切换流量进度样式"
    ) {
      toggleQuotaBackgroundMode()
    }

    MacHeaderActionButton(
      title: L10n.tr("刷新流量"),
      systemImage: "gauge.with.dots.needle.33percent",
      help: L10n.tr("批量刷新全部远程订阅流量"),
      accessibilityIdentifierValue: "批量刷新流量"
    ) {
      store.refreshAllFlows()
    }
    .disabled(store.subscriptions.isEmpty)

    MacHeaderActionButton(
      title: L10n.tr("刷新"),
      systemImage: "arrow.clockwise",
      isLoading: store.loadState == .refreshing,
      help: L10n.tr("重新加载订阅与组合列表 (⌘R)"),
      accessibilityIdentifierValue: "刷新订阅列表"
    ) {
      Task { await store.load(force: true) }
    }

    MacHeaderActionMenu(
      title: L10n.tr("新建"),
      systemImage: "plus",
      style: .primary,
      help: L10n.tr("新建或导入订阅 (⌘N)"),
      accessibilityIdentifierValue: "新建订阅菜单"
    ) {
      Button(L10n.tr("新建单条远程订阅…"), systemImage: "link") {
        activeEditorSheet = .editor(route: .create(.subscription), initialSource: .remote)
      }
      Button(L10n.tr("新建单条本地订阅…"), systemImage: "doc.plaintext") {
        activeEditorSheet = .editor(route: .create(.subscription), initialSource: .local)
      }
      Button(L10n.tr("新建组合订阅…"), systemImage: "square.stack.3d.up") {
        activeEditorSheet = .editor(route: .create(.collection), initialSource: .remote)
      }
      Divider()
      Button(L10n.tr("导入 Sub-Store JSON 定义…"), systemImage: "square.and.arrow.down") {
        showsImporter = true
      }
      Button(L10n.tr("打开新建向导…"), systemImage: "plus.rectangle.on.rectangle") {
        activeEditorSheet = .newTypeWizard
      }
      Divider()
      Button(L10n.tr("清理后端缓存"), systemImage: "sparkles") {
        refreshBackendCache()
      }
    }
  }

  // MARK: - 主工作台卡片网格

  private var workspaceContent: some View {
    let subs = visibleSubscriptions
    let cols = visibleCollections

    return VStack(spacing: 0) {
      headerFilterBar

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      if store.subscriptions.isEmpty && store.collections.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "rectangle.stack.badge.plus",
            title: L10n.tr("还没有订阅"),
            message: L10n.tr("点击新建单条远程/本地订阅、组合订阅，或直接导入 Sub-Store JSON 定义。"),
            tone: .blue,
            actionTitle: L10n.tr("新建订阅"),
            actionSystemImage: "plus"
          ) {
            activeEditorSheet = .newTypeWizard
          }
          .frame(maxWidth: 480)
          .frame(maxWidth: .infinity)
          .padding(.top, 44)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      } else if subs.isEmpty && cols.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的订阅"),
            message: L10n.tr("尝试更改搜索词、切换分类视角或清除标签筛选。"),
            tone: .neutral,
            actionTitle: L10n.tr("重置筛选"),
            actionSystemImage: "xmark.circle"
          ) {
            categoryScope = .all
            store.clearFilters()
          }
          .frame(maxWidth: 460)
          .frame(maxWidth: .infinity)
          .padding(.top, 44)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      } else {
        MacNativeResourceGridView(
          sections: makeNativeGridSections(subs: subs, cols: cols),
          topContentInset: 8,
          bottomContentInset: SubStoreMetrics.Spacing.tabBottomClearance,
          callbacks: makeNativeGridCallbacks(subs: subs, cols: cols)
        )
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    .background(SubStorePalette.desk)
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
            Text(L10n.tr("全部 (%lld)", store.subscriptions.count + store.collections.count))
          case .subscriptions:
            Text(L10n.tr("单条订阅 (%lld)", store.subscriptions.count))
          case .collections:
            Text(L10n.tr("组合订阅 (%lld)", store.collections.count))
          }
        }
        .frame(maxWidth: 360)
        .accessibilityIdentifier("订阅分类切换")

        Spacer(minLength: 8)

        if store.isFiltering {
          Button(L10n.tr("清除筛选")) {
            store.clearFilters()
          }
          .buttonStyle(.quiet(.small))
        } else if !store.subscriptions.isEmpty || !store.collections.isEmpty {
          MacReorderToggleButton(isReordering: $isReordering)
        }
      }

      let orderedTags = store.tags(orderedBy: tabStores.settings.tagOrder)
      HStack(spacing: 8) {
        ScrollViewReader { scrollProxy in
          ScrollView(.horizontal) {
            HStack(spacing: 7) {
              SubStoreFilterChip(L10n.tr("全部标签"), selected: store.listFilter == .all) {
                selectFilter(.all, scrollProxy: scrollProxy)
              }
              .id(SubscriptionsStore.ListFilter.all)

              ForEach(orderedTags, id: \.self) { tag in
                let filter = SubscriptionsStore.ListFilter.tag(tag)
                SubStoreFilterChip(
                  Text(verbatim: tag),
                  selected: store.listFilter == filter
                ) {
                  selectFilter(filter, scrollProxy: scrollProxy)
                }
                .id(filter)
              }
              if store.hasRemoteSubscriptions && categoryScope != .collections {
                SubStoreFilterChip(L10n.tr("远程订阅"), selected: store.listFilter == .remote) {
                  selectFilter(.remote, scrollProxy: scrollProxy)
                }
                .id(SubscriptionsStore.ListFilter.remote)
              }
              if store.hasLocalSubscriptions && categoryScope != .collections {
                SubStoreFilterChip(L10n.tr("本地订阅"), selected: store.listFilter == .local) {
                  selectFilter(.local, scrollProxy: scrollProxy)
                }
                .id(SubscriptionsStore.ListFilter.local)
              }
              if !orderedTags.isEmpty && store.hasUntaggedItems {
                SubStoreFilterChip(L10n.tr("未分组"), selected: store.listFilter == .untagged) {
                  selectFilter(.untagged, scrollProxy: scrollProxy)
                }
                .id(SubscriptionsStore.ListFilter.untagged)
              }
            }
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
        .accessibilityIdentifier("订阅页管理标签按钮")
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 12)
    .background(SubStorePalette.app)
  }

  private func selectFilter(
    _ filter: SubscriptionsStore.ListFilter,
    scrollProxy: ScrollViewProxy
  ) {
    store.listFilter = filter
    withAnimation(reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut) {
      scrollProxy.scrollTo(filter, anchor: .center)
    }
  }

  // MARK: - 原生 NSCollectionView 数据与交互映射

  private static let nativeFlowDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy/MM/dd"
    return formatter
  }()

  private func makeNativeGridSections(
    subs: [Subscription],
    cols: [Collection]
  ) -> [MacNativeGridSectionModel] {
    var sections: [MacNativeGridSectionModel] = []
    let showsQuotaText = preferences.quotaDisplayMode != .hidden
    let usesProgressBackground = preferences.quotaDisplayMode == .progressBackground

    if !subs.isEmpty {
      let collapsed = preferences.subscriptionsSectionCollapsed && categoryScope == .all
      let items: [MacNativeCardModel] =
        collapsed
        ? []
        : subs.map {
          makeSubscriptionCardModel(
            $0,
            showsQuotaText: showsQuotaText,
            usesProgressBackground: usesProgressBackground
          )
        }
      sections.append(
        MacNativeGridSectionModel(
          id: "subscriptions",
          title: L10n.tr("单条订阅"),
          count: subs.count,
          isCollapsed: collapsed,
          showsCollapseToggle: categoryScope == .all,
          topPadding: SubStoreMetrics.Spacing.sectionTopFirst,
          canReorderItems: isDragReorderActive,
          items: items
        )
      )
    }

    if !cols.isEmpty {
      let collapsed = preferences.collectionsSectionCollapsed && categoryScope == .all
      let items: [MacNativeCardModel] =
        collapsed
        ? []
        : cols.map {
          makeCollectionCardModel(
            $0,
            showsQuotaText: showsQuotaText,
            usesProgressBackground: usesProgressBackground
          )
        }
      sections.append(
        MacNativeGridSectionModel(
          id: "collections",
          title: L10n.tr("组合订阅"),
          count: cols.count,
          isCollapsed: collapsed,
          showsCollapseToggle: categoryScope == .all,
          topPadding: subs.isEmpty
            ? SubStoreMetrics.Spacing.sectionTopFirst
            : SubStoreMetrics.Spacing.sectionTopSubsequent,
          canReorderItems: isDragReorderActive,
          items: items
        )
      )
    }
    return sections
  }

  private func makeSubscriptionCardModel(
    _ subscription: Subscription,
    showsQuotaText: Bool,
    usesProgressBackground: Bool
  ) -> MacNativeCardModel {
    let previewKey = SubscriptionsStore.previewKey(kind: .subscription, name: subscription.name)
    let isPreviewing = store.previewingKey == previewKey
    let title = displayTitle(for: subscription)
    let trimmedRemark = subscription.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    let subtitle: String
    if let trimmedRemark, !trimmedRemark.isEmpty {
      subtitle = trimmedRemark
    } else if subscription.source == .local {
      subtitle = L10n.tr("本地订阅")
    } else if title != subscription.name {
      subtitle = subscription.name
    } else {
      subtitle = L10n.tr("远程订阅")
    }
    let flowKey = subscription.source == .remote ? subscription.name : nil
    let flowState = flowKey.flatMap { store.flowStates[$0] }

    return MacNativeCardModel(
      id: "sub:\(subscription.name)",
      accessibilityIdentifier: "订阅资源-\(subscription.name)",
      title: title,
      subtitle: subtitle,
      tags: makeNativeTags(subscription.tag ?? []),
      iconURL: preferences.showResourceIcons ? subscription.icon : nil,
      isIconColor: subscription.isIconColor ?? preferences.defaultResourceIconColor,
      iconFit: subscription.iconFit ?? preferences.defaultResourceIconFit,
      fallbackSystemImage: subscription.source == .remote ? "link" : "doc.plaintext",
      trailingBadgeText: subscription.source == .remote ? L10n.tr("远程") : L10n.tr("本地"),
      trailingBadgeStyle: .tag,
      metricBand: makeFlowMetricBand(
        flowKey: flowKey,
        flowState: flowState,
        showsQuotaText: showsQuotaText,
        usesProgressBackground: usesProgressBackground
      ),
      progressBackground: makeProgressBackground(
        flowState: flowState,
        usesProgressBackground: usesProgressBackground
      ),
      footerButtons: makeSubscriptionFooterButtons(
        rawName: subscription.name,
        isPreviewing: isPreviewing
      ),
      isReordering: isDragReorderActive,
      fixedHeight: SubStoreResourceCardHeight.subscription,
      dragPayload: "sub:\(subscription.name)"
    )
  }

  private func makeCollectionCardModel(
    _ collection: Collection,
    showsQuotaText: Bool,
    usesProgressBackground: Bool
  ) -> MacNativeCardModel {
    let previewKey = SubscriptionsStore.previewKey(kind: .collection, name: collection.name)
    let isPreviewing = store.previewingKey == previewKey
    let title = displayTitle(for: collection)
    let trimmedRemark = collection.remark?.trimmingCharacters(in: .whitespacesAndNewlines)
    let subtitle =
      (trimmedRemark?.isEmpty == false ? trimmedRemark : nil)
      ?? L10n.tr("%lld 条关联订阅", collection.subscriptions.count)
    let flowKey = collection.firstSubFlow != false ? collection.subscriptions.first : nil
    let flowState = flowKey.flatMap { store.flowStates[$0] }

    return MacNativeCardModel(
      id: "col:\(collection.name)",
      accessibilityIdentifier: "组合订阅资源-\(collection.name)",
      title: title,
      subtitle: subtitle,
      tags: makeNativeTags(collection.tag ?? []),
      iconURL: preferences.showResourceIcons ? collection.icon : nil,
      isIconColor: collection.isIconColor ?? preferences.defaultResourceIconColor,
      iconFit: collection.iconFit ?? preferences.defaultResourceIconFit,
      fallbackSystemImage: "square.stack.3d.up",
      trailingBadgeText: L10n.tr("组合·%lld", collection.subscriptions.count),
      trailingBadgeStyle: .tag,
      metricBand: makeFlowMetricBand(
        flowKey: flowKey,
        flowState: flowState,
        showsQuotaText: showsQuotaText,
        usesProgressBackground: usesProgressBackground
      ),
      progressBackground: makeProgressBackground(
        flowState: flowState,
        usesProgressBackground: usesProgressBackground
      ),
      footerButtons: makeSubscriptionFooterButtons(
        rawName: collection.name,
        isPreviewing: isPreviewing
      ),
      isReordering: isDragReorderActive,
      fixedHeight: SubStoreResourceCardHeight.subscription,
      dragPayload: "col:\(collection.name)"
    )
  }

  private func makeNativeTags(_ rawTags: [String]) -> [MacNativeCardTagModel] {
    var result = rawTags.prefix(3).map { MacNativeCardTagModel(text: $0) }
    let overflow = max(0, rawTags.count - 3)
    if overflow > 0 {
      result.append(MacNativeCardTagModel(text: "+\(overflow)"))
    }
    return result
  }

  private func makeProgressBackground(
    flowState: FlowState?,
    usesProgressBackground: Bool
  ) -> MacNativeCardProgressBackground? {
    guard usesProgressBackground else { return nil }
    let remaining: Double? =
      if case .available(let flow) = flowState {
        flow.remainingFraction
      } else {
        nil
      }
    return MacNativeCardProgressBackground(remainingFraction: remaining)
  }

  private func makeFlowMetricBand(
    flowKey: String?,
    flowState: FlowState?,
    showsQuotaText: Bool,
    usesProgressBackground: Bool
  ) -> MacNativeCardMetricBand {
    guard showsQuotaText, flowKey != nil else {
      return MacNativeCardMetricBand(
        primaryText: flowKey == nil ? L10n.tr("本地静态订阅 · 点击一键导出") : L10n.tr("已隐藏流量配额显示"),
        primaryTone: .faint,
        trailingText: nil,
        progress: nil,
        progressColorKind: .limitOk,
        isLoading: false
      )
    }

    switch flowState {
    case .available(let flow):
      let used = SubStoreByteFormatter.string(
        fromByteCount: flow.usage.upload + flow.usage.download)
      let total = SubStoreByteFormatter.string(fromByteCount: flow.total)
      let summary: String
      let tone: MacNativeMetricTextTone
      let barColor: MacNativeProgressColorKind
      if let fraction = flow.fractionUsed {
        let percent = Int((fraction * 100).rounded())
        summary = "\(used) / \(total) · \(percent)%"
        switch QuotaLevel.level(forFraction: fraction) {
        case .ok:
          tone = .normal
          barColor = .limitOk
        case .warn:
          tone = .warn
          barColor = .limitWarn
        case .bad:
          tone = .bad
          barColor = .limitBad
        }
      } else {
        summary = "\(used) / \(total)"
        tone = .normal
        barColor = .limitOk
      }
      let expiry: String?
      if let date = flow.expiresDate {
        expiry = Self.nativeFlowDateFormatter.string(from: date)
      } else if let days = flow.remainingDays {
        expiry = L10n.tr("剩 %lld 天", days)
      } else {
        expiry = nil
      }
      return MacNativeCardMetricBand(
        primaryText: summary,
        primaryTone: tone,
        trailingText: expiry,
        progress: usesProgressBackground ? nil : flow.fractionUsed,
        progressColorKind: barColor,
        isLoading: false
      )

    case .loading:
      return MacNativeCardMetricBand(
        primaryText: L10n.tr("正在获取流量…"),
        primaryTone: .faint,
        trailingText: nil,
        progress: nil,
        progressColorKind: .limitOk,
        isLoading: true
      )

    case .failed where usesProgressBackground:
      return MacNativeCardMetricBand(
        primaryText: L10n.tr("流量信息获取失败"),
        primaryTone: .warn,
        trailingText: nil,
        progress: nil,
        progressColorKind: .limitWarn,
        isLoading: false
      )

    case .failed, .unavailable, nil:
      return MacNativeCardMetricBand(
        primaryText: L10n.tr("暂无远程流量配额信息"),
        primaryTone: .faint,
        trailingText: nil,
        progress: nil,
        progressColorKind: .limitOk,
        isLoading: false
      )
    }
  }

  private func makeSubscriptionFooterButtons(
    rawName: String,
    isPreviewing: Bool
  ) -> [MacNativeCardFooterButtonModel] {
    [
      MacNativeCardFooterButtonModel(
        id: "edit",
        title: L10n.tr("编辑"),
        systemImage: "pencil",
        isPrimary: true,
        helpText: L10n.tr("编辑订阅配置"),
        accessibilityIdentifier: "编辑订阅-\(rawName)"
      ),
      MacNativeCardFooterButtonModel(
        id: "export",
        title: L10n.tr("导出"),
        systemImage: "square.and.arrow.up",
        helpText: L10n.tr("导出 14 客户端链接"),
        accessibilityIdentifier: "导出订阅-\(rawName)"
      ),
      MacNativeCardFooterButtonModel(
        id: "preview",
        title: L10n.tr("预览"),
        systemImage: "eye",
        isBusy: isPreviewing,
        isEnabled: !isPreviewing,
        helpText: L10n.tr("节点对比预览"),
        accessibilityIdentifier: "预览订阅-\(rawName)"
      ),
      supportsShare
        ? MacNativeCardFooterButtonModel(
          id: "share",
          title: L10n.tr("分享"),
          systemImage: "paperplane",
          helpText: L10n.tr("创建公开分享链接"),
          accessibilityIdentifier: "分享订阅-\(rawName)",
          expandedOnly: true
        )
        : MacNativeCardFooterButtonModel(
          id: "clone",
          title: L10n.tr("克隆"),
          systemImage: "plus.square.on.square",
          helpText: L10n.tr("克隆当前配置"),
          accessibilityIdentifier: "克隆订阅-\(rawName)",
          expandedOnly: true
        ),
      MacNativeCardFooterButtonModel(
        id: "copy",
        title: L10n.tr("复制"),
        systemImage: "doc.on.doc",
        helpText: L10n.tr("复制通用订阅链接"),
        accessibilityIdentifier: "复制订阅链接-\(rawName)",
        alignsTrailing: true
      ),
    ]
  }

  private func makeNativeGridCallbacks(
    subs: [Subscription],
    cols: [Collection]
  ) -> MacNativeResourceGridCallbacks {
    let subMap = Dictionary(uniqueKeysWithValues: subs.map { ("sub:\($0.name)", $0) })
    let colMap = Dictionary(uniqueKeysWithValues: cols.map { ("col:\($0.name)", $0) })

    return MacNativeResourceGridCallbacks(
      onPrimaryTap: { itemID in
        if let sub = subMap[itemID] {
          openExportSheet(for: sub)
        } else if let col = colMap[itemID] {
          openExportSheet(for: col)
        }
      },
      onFooterButtonTap: { itemID, buttonID in
        if let sub = subMap[itemID] {
          handleSubscriptionFooterAction(buttonID, subscription: sub)
        } else if let col = colMap[itemID] {
          handleCollectionFooterAction(buttonID, collection: col)
        }
      },
      onToggleSectionCollapse: { sectionID in
        if sectionID == "subscriptions" {
          preferences.subscriptionsSectionCollapsed.toggle()
        } else if sectionID == "collections" {
          preferences.collectionsSectionCollapsed.toggle()
        }
      },
      onContextMenu: { itemID in
        if let sub = subMap[itemID] {
          return makeNativeSubscriptionMenu(sub)
        }
        if let col = colMap[itemID] {
          return makeNativeCollectionMenu(col)
        }
        return nil
      },
      onItemAppear: { itemID in
        if let sub = subMap[itemID], sub.source == .remote {
          store.requestFlowIfNeeded(for: sub.name)
        } else if let col = colMap[itemID], col.firstSubFlow != false,
          let first = col.subscriptions.first
        {
          store.requestFlowIfNeeded(for: first)
        }
      },
      onMoveItem: { sectionID, fromIndex, toIndex in
        if sectionID == "subscriptions" {
          Task {
            await store.moveSubscriptions(from: IndexSet(integer: fromIndex), to: toIndex)
          }
        } else if sectionID == "collections" {
          Task {
            await store.moveCollections(from: IndexSet(integer: fromIndex), to: toIndex)
          }
        }
      }
    )
  }

  private func handleSubscriptionFooterAction(_ buttonID: String, subscription: Subscription) {
    switch buttonID {
    case "export":
      openExportSheet(for: subscription)
    case "edit":
      activeEditorSheet = .editor(
        route: .editSubscription(subscription.name),
        initialSource: subscription.source
      )
    case "preview":
      preview(
        kind: .subscription,
        name: subscription.name,
        displayTitle: displayTitle(for: subscription)
      )
    case "share":
      createShareTarget = ShareSourceRoute(type: .subscription, name: subscription.name)
    case "clone":
      Task {
        if await store.cloneSubscription(subscription) != nil {
          syncBus.notifySubscriptionsChanged(source: .subscriptions)
        }
      }
    case "copy":
      copyDownloadLink(kind: .subscription, name: subscription.name)
    default:
      break
    }
  }

  private func handleCollectionFooterAction(_ buttonID: String, collection: Collection) {
    switch buttonID {
    case "export":
      openExportSheet(for: collection)
    case "edit":
      activeEditorSheet = .editor(
        route: .editCollection(collection.name),
        initialSource: .remote
      )
    case "preview":
      preview(
        kind: .collection,
        name: collection.name,
        displayTitle: displayTitle(for: collection)
      )
    case "share":
      createShareTarget = ShareSourceRoute(type: .collection, name: collection.name)
    case "clone":
      Task {
        if await store.cloneCollection(collection) != nil {
          syncBus.notifySubscriptionsChanged(source: .subscriptions)
        }
      }
    case "copy":
      copyDownloadLink(kind: .collection, name: collection.name)
    default:
      break
    }
  }

  private func makeNativeSubscriptionMenu(_ subscription: Subscription) -> NSMenu {
    let menu = NSMenu()
    let homepageURL = homepageURL(for: subscription.name)
    let index = store.subscriptions.firstIndex(where: { $0.id == subscription.id })
    let total = store.subscriptions.count

    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("导出 14 客户端链接…"), systemImage: "square.and.arrow.up.on.square"
      ) {
        openExportSheet(for: subscription)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("复制通用订阅链接"), systemImage: "doc.on.doc") {
        copyDownloadLink(kind: .subscription, name: subscription.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("节点对比预览…"), systemImage: "eye") {
        preview(
          kind: .subscription,
          name: subscription.name,
          displayTitle: displayTitle(for: subscription)
        )
      }
    )
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("编辑订阅配置…"), systemImage: "pencil") {
        activeEditorSheet = .editor(
          route: .editSubscription(subscription.name),
          initialSource: subscription.source
        )
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("创建公开分享…"), systemImage: "paperplane") {
        createShareTarget = ShareSourceRoute(type: .subscription, name: subscription.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("克隆配置"), systemImage: "plus.square.on.square") {
        Task {
          if await store.cloneSubscription(subscription) != nil {
            syncBus.notifySubscriptionsChanged(source: .subscriptions)
          }
        }
      }
    )
    if subscription.source == .remote {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("刷新单条流量"), systemImage: "arrow.clockwise") {
          Task { await store.refreshFlow(name: subscription.name) }
        }
      )
    }
    if let homepageURL {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("打开官网"), systemImage: "safari") {
          openURL(homepageURL)
        }
      )
    }
    if canAllowReorder, let index, total > 1 {
      menu.addItem(.separator())
      if index > 0 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("置顶"), systemImage: "arrow.up.to.line") {
            Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: 0) }
          }
        )
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("上移一位"), systemImage: "arrow.up") {
            Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: index - 1) }
          }
        )
      }
      if index < total - 1 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("下移一位"), systemImage: "arrow.down") {
            Task { await store.moveSubscriptions(from: IndexSet(integer: index), to: index + 2) }
          }
        )
      }
    }
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("保存原始 JSON 定义…"), systemImage: "curlybraces") {
        saveDefinitionJSON(kind: .subscription, name: subscription.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("归档 / 删除…"), systemImage: "trash", isDestructive: true
      ) {
        pendingDeletion = PendingDeletion(subscription: subscription)
      }
    )
    return menu
  }

  private func makeNativeCollectionMenu(_ collection: Collection) -> NSMenu {
    let menu = NSMenu()
    let flowName = collection.firstSubFlow != false ? collection.subscriptions.first : nil
    let homepageURL = flowName.flatMap { homepageURL(for: $0) }
    let index = store.collections.firstIndex(where: { $0.id == collection.id })
    let total = store.collections.count

    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("导出 14 客户端链接…"), systemImage: "square.and.arrow.up.on.square"
      ) {
        openExportSheet(for: collection)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("复制通用订阅链接"), systemImage: "doc.on.doc") {
        copyDownloadLink(kind: .collection, name: collection.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("节点对比预览…"), systemImage: "eye") {
        preview(
          kind: .collection,
          name: collection.name,
          displayTitle: displayTitle(for: collection)
        )
      }
    )
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("编辑组合配置…"), systemImage: "pencil") {
        activeEditorSheet = .editor(
          route: .editCollection(collection.name),
          initialSource: .remote
        )
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("创建公开分享…"), systemImage: "paperplane") {
        createShareTarget = ShareSourceRoute(type: .collection, name: collection.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("克隆配置"), systemImage: "plus.square.on.square") {
        Task {
          if await store.cloneCollection(collection) != nil {
            syncBus.notifySubscriptionsChanged(source: .subscriptions)
          }
        }
      }
    )
    if let flowName {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("刷新首个来源流量"), systemImage: "arrow.clockwise") {
          Task { await store.refreshFlow(name: flowName) }
        }
      )
    }
    if let homepageURL {
      menu.addItem(
        MacNativeClosureMenuItem(title: L10n.tr("打开官网"), systemImage: "safari") {
          openURL(homepageURL)
        }
      )
    }
    if canAllowReorder, let index, total > 1 {
      menu.addItem(.separator())
      if index > 0 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("置顶"), systemImage: "arrow.up.to.line") {
            Task { await store.moveCollections(from: IndexSet(integer: index), to: 0) }
          }
        )
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("上移一位"), systemImage: "arrow.up") {
            Task { await store.moveCollections(from: IndexSet(integer: index), to: index - 1) }
          }
        )
      }
      if index < total - 1 {
        menu.addItem(
          MacNativeClosureMenuItem(title: L10n.tr("下移一位"), systemImage: "arrow.down") {
            Task { await store.moveCollections(from: IndexSet(integer: index), to: index + 2) }
          }
        )
      }
    }
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("保存原始 JSON 定义…"), systemImage: "curlybraces") {
        saveDefinitionJSON(kind: .collection, name: collection.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("归档 / 删除…"), systemImage: "trash", isDestructive: true
      ) {
        pendingDeletion = PendingDeletion(collection: collection)
      }
    )
    return menu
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
      subtitle = subscription.source == .remote ? L10n.tr("远程单条订阅") : L10n.tr("本地单条订阅")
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
      subtitle = L10n.tr("组合订阅 · %lld 条来源", collection.subscriptions.count)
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
          title: L10n.tr("已归档「%@」", name),
          kind: .success,
          duration: 4.8,
          channel: "subscriptions.archive",
          actionTitle: L10n.tr("撤销")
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
      title: L10n.tr("已复制通用订阅链接"),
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
          title: L10n.tr("已保存原始 JSON 至 %@", destination.lastPathComponent),
          kind: .success,
          channel: "subscriptions.export"
        )
      } catch {
        notifications.show(
          title: L10n.tr("保存失败：%@", error.localizedDescription),
          kind: .error,
          channel: "subscriptions.export"
        )
      }
    }
  }

  private func refreshBackendCache() {
    notifications.show(
      title: L10n.tr("正在清理后端缓存…"),
      kind: .progress,
      channel: "backend.cache"
    )
    Task { @MainActor in
      do {
        try await appState.refreshBackendCache()
        syncBus.notifyAllChanged()
        await store.load(force: true)
        notifications.show(
          title: L10n.tr("后端缓存已清理并刷新"),
          kind: .success,
          channel: "backend.cache"
        )
      } catch {
        notifications.show(
          title: L10n.tr("清理缓存失败：%@", error.localizedDescription),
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
    case .manageBackends, .toggleSidebar:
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
      ? L10n.tr("远程单条订阅 · %@", subscription.name)
      : L10n.tr("本地单条订阅 · %@", subscription.name)
    self.systemImage = subscription.source == .remote ? "link" : "doc.plaintext"
  }

  init(collection: Collection) {
    self.kind = .collection
    self.name = collection.name
    let trimmed = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.displayTitle = (trimmed?.isEmpty == false ? trimmed : nil) ?? collection.name
    self.meta = L10n.tr("组合订阅（%lld 条来源）· %@", collection.subscriptions.count, collection.name)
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
