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

  private var hasActiveFilter: Bool {
    store.isFiltering || selectedItemType != nil
  }

  var body: some View {
    @Bindable var bindableStore = store

    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载归档回收站…")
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
              title: "归档加载失败",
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
    .navigationTitle("归档")
    .navigationSubtitle("\(store.entries.count) 条归档快照")
    .searchable(
      text: $bindableStore.searchText,
      placement: .toolbar,
      prompt: "搜索归档名称或备注"
    )
    .toolbar {
      toolbarItems
    }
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
          title: "恢复归档",
          headingIcon: "arrow.uturn.backward.circle.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: entry.itemType.systemImage,
            name: entry.displayTitle,
            meta: "\(entry.itemType.title) · \(entry.sourceDescription)"
          ),
          reason: "恢复后将自动同步刷新对应资源列表；如果已存在同名资源，恢复会失败并保留当前归档条目。",
          confirmTitle: "确认恢复",
          confirmIcon: "arrow.uturn.backward"
        ) {
          perform(action)
        }
      case .delete(let entry):
        SubStoreConfirmSheet.destructive(
          title: "永久删除归档",
          subject: SubStoreConfirmSheet.Subject(
            icon: entry.itemType.systemImage,
            name: entry.displayTitle,
            meta: "\(entry.itemType.title) · \(entry.sourceDescription)"
          ),
          reason: "彻底删除后无法恢复该归档快照。",
          confirmTitle: "确认永久删除"
        ) {
          perform(action)
        }
      case .deleteSelected(let count):
        SubStoreConfirmSheet.destructive(
          title: "批量永久删除归档",
          subject: SubStoreConfirmSheet.Subject(
            icon: "archivebox",
            name: "已选 \(count) 条归档",
            meta: "归档回收站清理"
          ),
          reason: "将彻底清除所选的 \(count) 条归档快照，删除后无法恢复。",
          confirmTitle: "确认永久删除"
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
      } else {
        if !store.entries.isEmpty {
          Button {
            withAnimation(.snappy) {
              store.isSelectionMode = true
            }
          } label: {
            Label("批量管理", systemImage: "checkmark.circle")
          }
          .help("进入批量恢复或彻底删除模式")
        }

        Button {
          Task { await store.load(force: true) }
        } label: {
          Label("刷新", systemImage: "arrow.clockwise")
        }
        .help("刷新归档列表（⌘R）")
      }
    }
  }

  // MARK: - 主列表

  private var workspaceContent: some View {
    List {
      VStack(alignment: .leading, spacing: 8) {
        typeFilterRow

        if !store.tags.isEmpty {
          tagFilterRow
        }
      }
      .padding(.top, 10)
      .padding(.bottom, 4)
      .plainRow()

      if store.entries.isEmpty {
        EmptyStateCard(
          systemImage: "archivebox",
          title: "归档回收站为空",
          message: "从订阅、文件、同步产物或分享列表移到归档的资源会暂存在这里，支持随时预览 JSON 快照与恢复。",
          tone: .neutral
        )
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 24)
        .plainRow()
      } else if visibleEntries.isEmpty {
        EmptyStateCard(
          systemImage: "magnifyingglass",
          title: "没有匹配的归档",
          message: "尝试更改搜索词或清除当前类型与标签筛选。",
          tone: .neutral,
          actionTitle: "清除筛选",
          actionSystemImage: "xmark.circle"
        ) {
          store.clearFilters()
          selectedItemType = nil
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.top, 24)
        .plainRow()
      } else {
        let visibleKnownTypes = ArchiveItemType.knownCases.filter { type in
          visibleEntries.contains { $0.itemType == type }
        }
        ForEach(Array(visibleKnownTypes.enumerated()), id: \.element) { index, type in
          let entries = visibleEntries.filter { $0.itemType == type }
          Section {
            ForEach(entries) { entry in
              archiveRow(entry)
                .plainRow()
            }
            .onMove { offsets, destination in
              guard !hasActiveFilter else { return }
              Task {
                await store.move(type: type, from: offsets, to: destination)
              }
            }
          } header: {
            SubStoreSectionTitle(
              verbatim: type.title,
              count: entries.count,
              topPadding: index == 0
                ? SubStoreMetrics.Spacing.sectionTopFirst
                : SubStoreMetrics.Spacing.sectionTopSubsequent
            )
          }
        }

        let unknown = visibleEntries.filter {
          if case .unknown = $0.itemType { return true }
          return false
        }
        if !unknown.isEmpty {
          Section {
            ForEach(unknown) { entry in
              archiveRow(entry)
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

  private var typeFilterRow: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        SubStoreFilterChip("全部类型", selected: selectedItemType == nil) {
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
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        SubStoreFilterChip("全部标签", selected: store.selectedTag == nil) {
          store.selectedTag = nil
        }
        ForEach(store.tags, id: \.self) { tag in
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

  private func archiveRow(_ entry: ArchiveEntry) -> some View {
    ArchiveRowItemView(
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
      Button("查看 JSON 快照…", systemImage: "curlybraces") {
        snapshotEntry = entry
      }
      Button("恢复到原列表", systemImage: "arrow.uturn.backward") {
        pendingAction = .restore(entry)
      }
      Divider()
      Button("彻底删除…", systemImage: "trash", role: .destructive) {
        pendingAction = .delete(entry)
      }
    }
  }

  // MARK: - 批量底部操作栏

  @ViewBuilder
  private var selectionTray: some View {
    if store.isSelectionMode {
      FormBottomActionBar {
        Button("全选") {
          store.toggleSelectAll()
        }
        .buttonStyle(.secondary(.regular))

        Spacer()

        Button("取消") {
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
          Label("恢复 (\(store.selectedIDs.count))", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.primary(.regular))
        .disabled(store.selectedIDs.isEmpty)

        Button {
          pendingAction = .deleteSelected(count: store.selectedIDs.count)
        } label: {
          Label("彻底删除 (\(store.selectedIDs.count))", systemImage: "trash")
        }
        .buttonStyle(.danger(.regular))
        .disabled(store.selectedIDs.isEmpty)
      }
    }
  }

  // MARK: - 动作与格式化

  private func archiveDetail(_ entry: ArchiveEntry) -> String {
    if let date = entry.archivedDate {
      return "归档于 \(date.formatted(.relative(presentation: .named)))"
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
    case .create, .manageBackends:
      return
    }
  }
}

private struct ArchiveRowItemView: View {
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

  @State private var isHovered = false

  var body: some View {
    let iconURL = snapshotString(entry, key: "icon")
    let isIconColor = snapshotBool(entry, key: "isIconColor") ?? defaultIconColor

    HStack(spacing: 12) {
      Button(action: onOpen) {
        HStack(spacing: 12) {
          if isSelectionMode {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
              .font(SubStoreTypography.icon(19, .medium))
              .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.faint)
              .frame(width: 22, height: 22)
          }

          ResourceIconView(
            urlString: showsCustomIcon ? iconURL : nil,
            name: entry.displayTitle,
            isIconColor: isIconColor,
            iconFit: defaultIconFit,
            fallbackSystemImage: entry.itemType.systemImage,
            size: 36,
            cornerRadius: 10
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(verbatim: entry.displayTitle)
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)

              KindTag(verbatim: entry.sourceDescription)

              if let tags = entry.tag, !tags.isEmpty {
                ForEach(tags.prefix(3), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
              }
            }

            HStack(spacing: 6) {
              Text(verbatim: detailText)
                .font(SubStoreTypography.facts)
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)

              if let remark = entry.remark?.trimmingCharacters(in: .whitespacesAndNewlines),
                !remark.isEmpty
              {
                Text(verbatim: "·")
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.faint)
                Text(verbatim: remark)
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink3)
                  .lineLimit(1)
              }
            }
          }

          Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("归档-\(entry.displayTitle)")

      if !isSelectionMode, isHovered {
        HStack(spacing: 4) {
          Button(action: onOpen) {
            Image(systemName: "curlybraces")
              .font(SubStoreTypography.icon(13, .medium))
              .frame(width: 26, height: 26)
          }
          .buttonStyle(.quiet(.small))
          .help("查看 JSON 快照")

          Button(action: onRestore) {
            Image(systemName: "arrow.uturn.backward")
              .font(SubStoreTypography.icon(13, .medium))
              .frame(width: 26, height: 26)
          }
          .buttonStyle(.quiet(.small))
          .help("一键恢复此归档")

          Button(action: onDelete) {
            Image(systemName: "trash")
              .font(SubStoreTypography.icon(13, .medium))
              .foregroundStyle(SubStorePalette.dangerStrong)
              .frame(width: 26, height: 26)
          }
          .buttonStyle(.quiet(.small))
          .help("彻底删除此归档")
        }
        .transition(.opacity)
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 10)
    .background(
      isSelected
        ? SubStorePalette.selected
        : (isHovered ? SubStorePalette.hover.opacity(0.65) : Color.clear),
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    )
    .padding(.horizontal, 6)
    .onHover { hovering in
      withAnimation(.easeInOut(duration: 0.14)) {
        isHovered = hovering
      }
    }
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
