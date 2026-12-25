import SwiftUI

/// macOS 归档回收站桌面工作台：
/// - 支持关键词搜索、资源类型筛选、标签筛选与拖拽排序；
/// - 点击条目打开 `ArchiveSnapshotSheet` 查看语法高亮 JSON 快照与复制；
/// - 支持一键恢复（自动通过 `ResourceSyncBus` 刷新对应业务模块）、批量恢复/删除与彻底删除二次确认；
/// - 接通侧边栏 `AppSection.archives`（`Cmd+5`）与 `Cmd+R`。
struct ArchiveListView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores

  @State private var store = ArchivesStore()
  @State private var selectedItemType: ArchiveItemType?
  @State private var snapshotEntry: ArchiveEntry?
  @State private var pendingAction: ArchiveAction?

  private var isSectionActive: Bool {
    coordinator.isActive(section: .archives)
  }

  private var visibleEntries: [ArchiveEntry] {
    guard let selectedItemType else { return store.filteredEntries }
    return store.filteredEntries.filter { $0.itemType == selectedItemType }
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      MacPageHeaderBar(
        L10n.tr("归档"),
        subtitle: L10n.tr("%lld 条归档快照", store.entries.count),
        searchText: $bindableStore.searchText,
        searchPrompt: L10n.tr("搜索归档名称或备注")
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
            accessibilityLabelText: L10n.tr("正在加载归档回收站")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            VStack(spacing: 16) {
              EmptyStateCard(
                systemImage: "exclamationmark.triangle",
                title: L10n.tr("归档加载失败"),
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
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .background(SubStorePalette.app)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      selectionTray
    }
    .sheet(item: $snapshotEntry) { entry in
      ArchiveSnapshotSheet(entry: entry, store: store)
        .environment(notifications)
        .environment(syncBus)
    }
    .sheet(item: $pendingAction) { action in
      switch action {
      case .restore(let entry):
        SubStoreConfirmSheet.attentionConfirm(
          title: L10n.tr("恢复归档"),
          headingIcon: "arrow.uturn.backward.circle.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: entry.itemType.systemImage,
            name: entry.displayTitle,
            meta: "\(entry.itemType.title) · \(entry.sourceDescription)"
          ),
          reason: L10n.tr("恢复后将自动同步刷新对应资源列表；如果已存在同名资源，恢复会失败并保留当前归档条目。"),
          confirmTitle: L10n.tr("确认恢复"),
          confirmIcon: "arrow.uturn.backward"
        ) {
          perform(action)
        }
      case .delete(let entry):
        SubStoreConfirmSheet.destructive(
          title: L10n.tr("永久删除归档"),
          subject: SubStoreConfirmSheet.Subject(
            icon: entry.itemType.systemImage,
            name: entry.displayTitle,
            meta: "\(entry.itemType.title) · \(entry.sourceDescription)"
          ),
          reason: L10n.tr("彻底删除后无法恢复该归档快照。"),
          confirmTitle: L10n.tr("确认永久删除")
        ) {
          perform(action)
        }
      case .deleteSelected(let count):
        SubStoreConfirmSheet.destructive(
          title: L10n.tr("批量永久删除归档"),
          subject: SubStoreConfirmSheet.Subject(
            icon: "archivebox",
            name: L10n.tr("已选 %lld 条归档", count),
            meta: L10n.tr("归档回收站清理")
          ),
          reason: L10n.tr("将彻底清除所选的 %lld 条归档快照，删除后无法恢复。", count),
          confirmTitle: L10n.tr("确认永久删除")
        ) {
          perform(action)
        }
      }
    }
    .onChange(of: store.writeState) { _, state in
      notifications.update(state, channel: "archives.write")
    }
    .task(id: "\(appState.connectionContextID.uuidString)-\(isSectionActive)") {
      guard isSectionActive else { return }
      store.configure(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL
      )
      await store.load(force: true)
    }
    .onChange(of: coordinator.command) { _, command in
      handleCommand(command)
    }
  }

  // MARK: - 顶栏操作区

  @ViewBuilder
  private var headerActions: some View {
    if store.isSelectionMode {
      Button(L10n.tr("完成多选")) {
        withAnimation(.snappy) {
          store.exitSelectionMode()
        }
      }
      .buttonStyle(.secondary(.small))
    } else {
      if !store.entries.isEmpty {
        MacHeaderActionButton(
          title: L10n.tr("批量管理"),
          systemImage: "checkmark.circle",
          help: L10n.tr("进入批量恢复或彻底删除模式"),
          accessibilityIdentifierValue: "归档批量管理"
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
        help: L10n.tr("刷新归档列表（⌘R）"),
        accessibilityIdentifierValue: "刷新归档列表"
      ) {
        Task { await store.load(force: true) }
      }
    }
  }

  // MARK: - 主卡片网格工作台

  private var workspaceContent: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        typeFilterRow

        if !store.tags.isEmpty {
          tagFilterRow
        }
      }
      .padding(.top, 10)
      .padding(.bottom, 10)
      .background(SubStorePalette.desk)

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      if store.entries.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "archivebox",
            title: L10n.tr("归档回收站为空"),
            message: L10n.tr("从订阅、文件、同步产物或分享列表移到归档的资源会暂存在这里，支持随时预览 JSON 快照与恢复。"),
            tone: .neutral
          )
          .frame(maxWidth: 520)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.top, 32)
        }
      } else if visibleEntries.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的归档"),
            message: L10n.tr("尝试更改搜索词或清除当前类型与标签筛选。"),
            tone: .neutral,
            actionTitle: L10n.tr("清除筛选"),
            actionSystemImage: "xmark.circle"
          ) {
            store.clearFilters()
            selectedItemType = nil
          }
          .frame(maxWidth: 520)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.top, 32)
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            let visibleKnownTypes = ArchiveItemType.knownCases.filter { type in
              visibleEntries.contains { $0.itemType == type }
            }
            ForEach(Array(visibleKnownTypes.enumerated()), id: \.element) { index, type in
              let entries = visibleEntries.filter { $0.itemType == type }
              SubStoreSectionTitle(
                verbatim: type.title,
                count: entries.count,
                topPadding: index == 0
                  ? SubStoreMetrics.Spacing.sectionTopFirst
                  : SubStoreMetrics.Spacing.sectionTopSubsequent
              )
              SubStoreAdaptiveCardGrid {
                ForEach(entries) { entry in
                  archiveCard(entry)
                }
              }
            }

            let unknown = visibleEntries.filter {
              if case .unknown = $0.itemType { return true }
              return false
            }
            if !unknown.isEmpty {
              SubStoreSectionTitle(
                L10n.tr("未知类型"),
                count: unknown.count,
                topPadding: visibleKnownTypes.isEmpty
                  ? SubStoreMetrics.Spacing.sectionTopFirst
                  : SubStoreMetrics.Spacing.sectionTopSubsequent
              )
              SubStoreAdaptiveCardGrid {
                ForEach(unknown) { entry in
                  archiveCard(entry)
                }
              }
            }
          }
          .padding(.bottom, 64)
        }
      }
    }
    .background(SubStorePalette.desk)
  }

  private var typeFilterRow: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        SubStoreFilterChip(L10n.tr("全部类型"), selected: selectedItemType == nil) {
          selectedItemType = nil
        }
        ForEach(ArchiveItemType.knownCases, id: \.self) { type in
          let count = store.entries.filter { $0.itemType == type }.count
          if count > 0 || selectedItemType == type {
            SubStoreFilterChip(
              verbatim: "\(type.title) (\(count))",
              systemImage: type.systemImage,
              selected: selectedItemType == type
            ) {
              selectedItemType = selectedItemType == type ? nil : type
            }
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 2)
    }
    .scrollIndicators(.hidden)
  }

  private var tagFilterRow: some View {
    let orderedTags = store.tags(orderedBy: tabStores.settings.tagOrder)
    return ScrollView(.horizontal) {
      HStack(spacing: 8) {
        SubStoreFilterChip(L10n.tr("全部标签"), selected: store.selectedTag == nil) {
          store.selectedTag = nil
        }
        ForEach(orderedTags, id: \.self) { tag in
          SubStoreFilterChip(verbatim: tag, selected: store.selectedTag == tag) {
            store.selectedTag = tag
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 2)
    }
    .scrollIndicators(.hidden)
  }

  private func archiveCard(_ entry: ArchiveEntry) -> some View {
    ArchiveCardItemView(
      entry: entry,
      isSelectionMode: store.isSelectionMode,
      isSelected: store.selectedIDs.contains(entry.id),
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      detailText: archiveDetail(entry),
      onOpen: {
        if store.isSelectionMode {
          store.toggleSelection(entry)
        } else {
          snapshotEntry = entry
        }
      },
      onRestore: {
        pendingAction = .restore(entry)
      },
      onDelete: {
        pendingAction = .delete(entry)
      }
    )
    .contextMenu {
      Button(L10n.tr("查看 JSON 快照…"), systemImage: "curlybraces") {
        snapshotEntry = entry
      }
      Button(L10n.tr("恢复到原列表"), systemImage: "arrow.uturn.backward") {
        pendingAction = .restore(entry)
      }
      Divider()
      Button(L10n.tr("彻底删除…"), systemImage: "trash", role: .destructive) {
        pendingAction = .delete(entry)
      }
    }
  }

  // MARK: - 批量底部操作栏

  @ViewBuilder
  private var selectionTray: some View {
    if store.isSelectionMode {
      FormBottomActionBar {
        Button(L10n.tr("全选")) {
          store.toggleSelectAll()
        }
        .buttonStyle(.secondary(.regular))

        Spacer()

        Button(L10n.tr("取消")) {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .buttonStyle(.quiet(.regular))

        Button {
          Task {
            let restoredTypes = await store.restoreSelected()
            for type in Set(restoredTypes) {
              ArchivesStore.notifySyncBus(syncBus, for: type)
            }
          }
        } label: {
          Label(L10n.tr("恢复 (%lld)", store.selectedIDs.count), systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.primary(.regular))
        .disabled(store.selectedIDs.isEmpty)

        Button {
          pendingAction = .deleteSelected(count: store.selectedIDs.count)
        } label: {
          Label(L10n.tr("彻底删除 (%lld)", store.selectedIDs.count), systemImage: "trash")
        }
        .buttonStyle(.danger(.regular))
        .disabled(store.selectedIDs.isEmpty)
      }
    }
  }

  // MARK: - 动作与格式化

  private func archiveDetail(_ entry: ArchiveEntry) -> String {
    if let date = entry.archivedDate {
      return L10n.tr(
        "归档于 %@",
        date.formatted(
          Date.RelativeFormatStyle(presentation: .named, locale: AppLocalization.currentLocale)
        )
      )
    }
    return entry.sourceDescription
  }

  private func perform(_ action: ArchiveAction) {
    Task {
      switch action {
      case .restore(let entry):
        if await store.restore(entry) {
          ArchivesStore.notifySyncBus(syncBus, for: entry.itemType)
        }
      case .delete(let entry):
        _ = await store.delete(entry)
      case .deleteSelected:
        await store.deleteSelected()
      }
    }
  }

  private func handleCommand(_ command: NavigationCommand?) {
    guard isSectionActive, let command else { return }
    switch command.kind {
    case .refresh:
      Task { await store.load(force: true) }
      coordinator.consumeCommand(command.id)
    case .create, .manageBackends, .toggleSidebar:
      return
    }
  }
}

private struct ArchiveCardItemView: View {
  let entry: ArchiveEntry
  let isSelectionMode: Bool
  let isSelected: Bool
  let showsCustomIcon: Bool
  let defaultIconColor: Bool
  let defaultIconFit: ImageFitMode
  let detailText: String
  let onOpen: () -> Void
  let onRestore: () -> Void
  let onDelete: () -> Void

  var body: some View {
    let iconURL = snapshotString(entry, key: "icon")
    let isIconColor = snapshotBool(entry, key: "isIconColor") ?? defaultIconColor
    let remark = entry.remark?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let tags = entry.tag ?? []

    SubStoreResourceCard(
      fixedHeight: SubStoreResourceCardHeight.share,
      isSelected: isSelected,
      onPrimaryTap: onOpen,
      primaryTapAccessibilityLabel: L10n.tr("查看归档 %@ 快照", entry.displayTitle)
    ) {
      HStack(alignment: .center, spacing: 10) {
        if isSelectionMode {
          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(SubStoreTypography.icon(17, .medium))
            .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.faint)
            .frame(width: 20, height: 20)
        }

        ResourceIconView(
          urlString: showsCustomIcon ? iconURL : nil,
          name: entry.displayTitle,
          isIconColor: isIconColor,
          iconFit: defaultIconFit,
          fallbackSystemImage: entry.itemType.systemImage,
          size: 34,
          cornerRadius: 9
        )

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(verbatim: entry.displayTitle)
              .font(SubStoreTypography.rowTitle)
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)

            Spacer(minLength: 4)

            KindTag(verbatim: entry.sourceDescription)
          }

          HStack(spacing: 5) {
            Text(verbatim: entry.itemType.title)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)

            if !tags.isEmpty {
              ForEach(tags.prefix(2), id: \.self) { tag in
                KindTag(verbatim: tag)
              }
            }
          }
        }
      }
    } bodyContent: {
      HStack(spacing: 6) {
        Text(verbatim: detailText)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)

        if !remark.isEmpty {
          Text(verbatim: "·")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.faint)
          Text(verbatim: remark)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } footer: {
      if isSelectionMode {
        HStack(spacing: 6) {
          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(SubStoreTypography.icon(12, .medium))
            .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.ink3)
          Text(isSelected ? L10n.tr("已加入批量操作") : L10n.tr("点击卡片勾选"))
            .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
            .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.ink3)
          Spacer(minLength: 4)
        }
      } else {
        HStack(spacing: 4) {
          ResourceCardFooterButton(
            L10n.tr("恢复"),
            systemImage: "arrow.uturn.backward",
            style: .primary,
            helpText: L10n.tr("一键恢复此归档"),
            action: onRestore
          )

          ResourceCardFooterButton(
            L10n.tr("快照"),
            systemImage: "curlybraces",
            style: .secondary,
            helpText: L10n.tr("查看 JSON 快照"),
            action: onOpen
          )

          Spacer(minLength: 4)

          ResourceCardFooterButton(
            L10n.tr("删除"),
            systemImage: "trash",
            style: .secondary,
            helpText: L10n.tr("彻底删除此归档"),
            action: onDelete
          )
        }
      }
    }
    .accessibilityIdentifier("归档-\(entry.displayTitle)")
  }

  private func snapshotString(_ entry: ArchiveEntry, key: String) -> String? {
    guard case .object(let map) = entry.snapshot,
      case .string(let value) = map[key],
      !value.isEmpty
    else { return nil }
    return value
  }

  private func snapshotBool(_ entry: ArchiveEntry, key: String) -> Bool? {
    guard case .object(let map) = entry.snapshot,
      case .bool(let value) = map[key]
    else { return nil }
    return value
  }
}

private enum ArchiveAction: Identifiable {
  case restore(ArchiveEntry)
  case delete(ArchiveEntry)
  case deleteSelected(count: Int)

  var id: String {
    switch self {
    case .restore(let entry): "restore-\(entry.id)"
    case .delete(let entry): "delete-\(entry.id)"
    case .deleteSelected(let count): "delete-selected-\(count)"
    }
  }
}
