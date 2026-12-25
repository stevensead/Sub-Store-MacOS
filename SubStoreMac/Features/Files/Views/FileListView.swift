import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// macOS 文件 & Mihomo 配置桌面工作台：
/// - 替换 `MacRootView` 中 `.files` 占位页，接入 `FilesStore` 与 `ResourceSyncBus`；
/// - 支持普通文件 / Mihomo 配置分类分段、标签与来源筛选、搜索、拖拽排序写回 `sort` 接口；
/// - 右键 `ContextMenu` 与 Hover 快捷操作（预览原文、编辑配置、代码编辑、复制原始下载链接、克隆、导出、归档删除 + 全局 Toast 一键撤销）；
/// - 全面打通 `Cmd+2`、`Cmd+N` 新建与 `Cmd+R` 刷新。
struct FileListView: View {
  enum KindScope: String, CaseIterable, Identifiable, Sendable {
    case all
    case regular
    case mihomo

    var id: Self { self }

    var title: String {
      switch self {
      case .all: L10n.tr("全部")
      case .regular: L10n.tr("普通文件")
      case .mihomo: L10n.tr("Mihomo 配置")
      }
    }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var store: FilesStore { tabStores.files }
  private var isSectionActive: Bool { coordinator.isActive(section: .files) }

  @State private var kindScope: KindScope = .all
  @State private var activeSheet: ActiveSheet?
  @State private var pendingCreateRoute: FilesRoute?
  @State private var pendingImportFromCreateSheet = false
  @State private var showsImporter = false
  @State private var deletion: FileDeletion?
  @State private var previewPresentation: FileListPreviewPresentation?
  @State private var quickCodePresentation: QuickCodeEditorPresentation?
  @State private var previewError: String?
  @State private var previewTask: Task<Void, Never>?
  @State private var isReordering = false
  @State private var showsTagManager = false

  private var visibleFiles: [FileDefinition] {
    store.filteredFiles.filter { file in
      switch kindScope {
      case .all: true
      case .regular: file.normalizedType == .regular
      case .mihomo: file.normalizedType == .mihomo
      }
    }
  }

  private var regularCount: Int {
    store.files.filter { $0.normalizedType == .regular }.count
  }

  private var mihomoCount: Int {
    store.files.filter { $0.normalizedType == .mihomo }.count
  }

  private var canAllowReorder: Bool {
    !store.isFiltering && kindScope == .all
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
        L10n.tr("文件"),
        subtitle: L10n.tr("%lld 个普通文件 · %lld 个 Mihomo 配置", regularCount, mihomoCount),
        searchText: $bindableStore.searchText,
        searchPrompt: L10n.tr("搜索文件名称、备注或标签")
      ) {
        headerActions
      }

      ZStack {
        switch store.loadState {
        case .idle, .loading:
          MacCardGridSkeleton(
            cardHeight: SubStoreResourceCardHeight.file,
            cardCount: 9,
            showsFilterBar: true,
            showsMetricBand: false,
            accessibilityLabelText: L10n.tr("正在加载文件与 Mihomo 配置")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            VStack(spacing: 16) {
              EmptyStateCard(
                systemImage: "exclamationmark.triangle",
                title: L10n.tr("文件加载失败"),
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
    .sheet(
      item: $activeSheet,
      onDismiss: {
        if let route = pendingCreateRoute {
          pendingCreateRoute = nil
          activeSheet = .editor(route)
        } else if pendingImportFromCreateSheet {
          pendingImportFromCreateSheet = false
          showsImporter = true
        }
      }
    ) { sheet in
      switch sheet {
      case .createType:
        NewFileTypeSheet(
          onSelect: { route in
            pendingCreateRoute = route
            activeSheet = nil
          },
          onImport: {
            pendingImportFromCreateSheet = true
            activeSheet = nil
          }
        )
      case .editor(let route):
        FileEditorView(
          route: route,
          store: store,
          onClose: { activeSheet = nil },
          onDidMutate: { syncBus.notifyFilesChanged(source: .files) }
        )
        .environment(appState)
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
      case .createShare(let fileName):
        CreateShareFromResourceView(type: .file, name: fileName)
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
    .sheet(item: $previewPresentation) { presentation in
      FilePreviewView(
        fileName: presentation.name,
        downloadURL: store.downloadURL(name: presentation.name),
        result: presentation.result,
        language: presentation.language,
        onRefresh: {
          let draft = try await store.draft(for: .edit(presentation.name))
          return try await store.preview(draft)
        },
        onLanguageChange: { newLanguage in
          await store.persistPreviewLanguage(name: presentation.name, language: newLanguage)
        }
      )
      .environment(notifications)
    }
    .sheet(item: $quickCodePresentation) { presentation in
      CodeEditorSheet(
        title: presentation.draft.normalizedName,
        initialLanguage: presentation.draft.kind == .mihomo
          ? .yaml : presentation.draft.editorLanguage,
        initialContent: presentation.draft.content
      ) { updatedContent, updatedLanguage in
        var updatedDraft = presentation.draft
        updatedDraft.content = updatedContent
        updatedDraft.editorLanguage = updatedLanguage
        let ok = await store.save(updatedDraft, successMessage: L10n.tr("代码修改已保存"))
        if ok {
          syncBus.notifyFilesChanged(source: .files)
        }
        return ok
      }
    }
    .sheet(item: $deletion) { item in
      SubStoreConfirmSheet.resourceDelete(
        title: L10n.tr("删除文件"),
        subject: SubStoreConfirmSheet.Subject(
          icon: item.systemImage,
          name: item.displayTitle,
          meta: item.meta
        ),
        reason: L10n.tr("移到归档后可随时一键撤销或在归档回收站中恢复；永久删除无法撤销。"),
        onArchive: {
          archiveWithUndo(item.name)
        },
        onDelete: {
          deletePermanently(item.name)
        }
      )
    }
    .fileImporter(
      isPresented: $showsImporter,
      allowedContentTypes: [.json],
      allowsMultipleSelection: false
    ) { result in
      Task { await importFile(result) }
    }
    .alert(
      L10n.tr("操作失败"),
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button(L10n.tr("好")) { previewError = nil }
    } message: {
      Text(previewError ?? "")
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state,
        store.lastWriteWasArchiveSuccess || message == L10n.tr("已移到归档")
      {
        return
      }
      notifications.update(state, channel: "files.write")
      if case .succeeded = state {
        syncBus.notifyFilesChanged(source: .files)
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
      previewTask?.cancel()
    }
  }

  // MARK: - 顶栏操作区

  @ViewBuilder
  private var headerActions: some View {
    MacHeaderActionButton(
      title: L10n.tr("刷新"),
      systemImage: "arrow.clockwise",
      isLoading: store.loadState == .refreshing,
      help: L10n.tr("重新加载文件与 Mihomo 配置列表 (⌘R)"),
      accessibilityIdentifierValue: "刷新文件列表"
    ) {
      Task { await store.load(force: true) }
    }

    MacHeaderActionMenu(
      title: L10n.tr("新建文件"),
      systemImage: "plus",
      style: .primary,
      help: L10n.tr("新建或导入文件 (⌘N)"),
      accessibilityIdentifierValue: "新建文件菜单"
    ) {
      Button(L10n.tr("新建普通文件…"), systemImage: "doc.text") {
        activeSheet = .editor(.create(.regular))
      }
      Button(L10n.tr("新建 Mihomo 配置…"), systemImage: "slider.horizontal.3") {
        activeSheet = .editor(.create(.mihomo))
      }
      Divider()
      Button(L10n.tr("导入 Sub-Store JSON 定义…"), systemImage: "square.and.arrow.down") {
        showsImporter = true
      }
      Button(L10n.tr("打开新建向导…"), systemImage: "plus.rectangle.on.rectangle") {
        activeSheet = .createType
      }
      Divider()
      Button(L10n.tr("清理后端缓存"), systemImage: "sparkles") {
        refreshBackendCache()
      }
    }
  }

  // MARK: - 主工作台卡片网格

  private var workspaceContent: some View {
    let files = visibleFiles

    return VStack(spacing: 0) {
      headerFilterBar

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      if store.files.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "doc.badge.plus",
            title: L10n.tr("还没有文件"),
            message: L10n.tr("创建普通配置文件、Mihomo Profile 模板，或导入 Sub-Store JSON 定义。"),
            tone: .blue,
            actionTitle: L10n.tr("新建文件"),
            actionSystemImage: "plus"
          ) {
            activeSheet = .createType
          }
          .frame(maxWidth: 480)
          .frame(maxWidth: .infinity)
          .padding(.top, 44)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
      } else if files.isEmpty {
        ScrollView {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的文件"),
            message: L10n.tr("尝试更改搜索词、切换分类视角或清除标签筛选。"),
            tone: .neutral,
            actionTitle: L10n.tr("重置筛选"),
            actionSystemImage: "xmark.circle"
          ) {
            kindScope = .all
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
          sections: makeNativeFileSections(files: files),
          topContentInset: 8,
          bottomContentInset: SubStoreMetrics.Spacing.tabBottomClearance,
          callbacks: makeNativeFileCallbacks(files: files)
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
          selection: $kindScope,
          options: KindScope.allCases,
          small: true
        ) { scope in
          switch scope {
          case .all:
            Text(L10n.tr("全部 (%lld)", store.files.count))
          case .regular:
            Text(L10n.tr("普通文件 (%lld)", regularCount))
          case .mihomo:
            Text(L10n.tr("Mihomo (%lld)", mihomoCount))
          }
        }
        .frame(maxWidth: 360)
        .accessibilityIdentifier("文件类型分类切换")

        Spacer(minLength: 8)

        if store.isFiltering || kindScope != .all {
          Button(L10n.tr("清除筛选")) {
            kindScope = .all
            store.clearFilters()
          }
          .buttonStyle(.quiet(.small))
        } else if !store.files.isEmpty {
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
              .id(FilesStore.ListFilter.all)

              ForEach(orderedTags, id: \.self) { tag in
                let filter = FilesStore.ListFilter.tag(tag)
                SubStoreFilterChip(
                  Text(verbatim: tag),
                  selected: store.listFilter == filter
                ) {
                  selectFilter(filter, scrollProxy: scrollProxy)
                }
                .id(filter)
              }
              if store.hasRemoteFiles {
                SubStoreFilterChip(L10n.tr("远程来源"), selected: store.listFilter == .remote) {
                  selectFilter(.remote, scrollProxy: scrollProxy)
                }
                .id(FilesStore.ListFilter.remote)
              }
              if store.hasLocalFiles {
                SubStoreFilterChip(L10n.tr("本地来源"), selected: store.listFilter == .local) {
                  selectFilter(.local, scrollProxy: scrollProxy)
                }
                .id(FilesStore.ListFilter.local)
              }
              if !orderedTags.isEmpty && store.hasUntaggedFiles {
                SubStoreFilterChip(L10n.tr("未分组"), selected: store.listFilter == .untagged) {
                  selectFilter(.untagged, scrollProxy: scrollProxy)
                }
                .id(FilesStore.ListFilter.untagged)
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
        .accessibilityIdentifier("文件页管理标签按钮")
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 12)
    .background(SubStorePalette.app)
  }

  private func selectFilter(_ filter: FilesStore.ListFilter, scrollProxy: ScrollViewProxy) {
    store.listFilter = filter
    withAnimation(reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut) {
      scrollProxy.scrollTo(filter, anchor: .center)
    }
  }

  // MARK: - 原生 NSCollectionView 数据与交互映射

  private func makeNativeFileSections(files: [FileDefinition]) -> [MacNativeGridSectionModel] {
    [
      MacNativeGridSectionModel(
        id: "files",
        title: kindScope == .all ? L10n.tr("全部文件") : kindScope.title,
        count: files.count,
        topPadding: SubStoreMetrics.Spacing.sectionTopFirst,
        canReorderItems: isDragReorderActive,
        items: files.map(makeFileCardModel)
      )
    ]
  }

  private func makeFileCardModel(_ file: FileDefinition) -> MacNativeCardModel {
    let isLocalEditable: Bool
    if file.normalizedType == .mihomo {
      let sourceType = FileSourceType(rawValue: file.sourceType ?? "") ?? .collection
      isLocalEditable = sourceType == .local
    } else {
      isLocalEditable = file.source != "remote"
    }
    let processStepCount = file.process?.filter { $0.type != "Quick Setting Operator" }.count ?? 0
    let badge: String
    if file.normalizedType == .mihomo {
      badge = "Mihomo"
    } else if let language = file.editorLanguage.flatMap({ EditorLanguage(rawValue: $0) }),
      language != .auto
    {
      badge = language.title
    } else {
      badge = L10n.tr("文件")
    }

    var tags: [MacNativeCardTagModel] = []
    if processStepCount > 0 {
      tags.append(MacNativeCardTagModel(text: L10n.tr("%lld 步", processStepCount)))
    }
    let rawTags = file.tag ?? []
    for tag in rawTags.prefix(3) {
      tags.append(MacNativeCardTagModel(text: tag))
    }
    if rawTags.count > 3 {
      tags.append(MacNativeCardTagModel(text: "+\(rawTags.count - 3)"))
    }

    let isPreviewing = store.previewingFileName == file.name
    var buttons: [MacNativeCardFooterButtonModel] = [
      MacNativeCardFooterButtonModel(
        id: "edit",
        title: L10n.tr("编辑"),
        systemImage: "pencil",
        isPrimary: true,
        helpText: L10n.tr("编辑文件与来源配置"),
        accessibilityIdentifier: "编辑文件-\(file.name)"
      ),
      MacNativeCardFooterButtonModel(
        id: "preview",
        title: L10n.tr("预览"),
        systemImage: "eye",
        isBusy: isPreviewing,
        isEnabled: !isPreviewing,
        helpText: L10n.tr("预览处理后的文件内容"),
        accessibilityIdentifier: "预览文件-\(file.name)"
      ),
    ]
    if isLocalEditable {
      buttons.append(
        MacNativeCardFooterButtonModel(
          id: "code",
          title: L10n.tr("代码"),
          systemImage: "chevron.left.forwardslash.chevron.right",
          helpText: L10n.tr("直接打开宽屏代码编辑器"),
          accessibilityIdentifier: "代码编辑文件-\(file.name)"
        )
      )
    }
    if supportsShare {
      buttons.append(
        MacNativeCardFooterButtonModel(
          id: "share",
          title: L10n.tr("分享"),
          systemImage: "paperplane",
          helpText: L10n.tr("创建公开分享链接"),
          accessibilityIdentifier: "分享文件-\(file.name)",
          expandedOnly: true
        )
      )
    }
    buttons.append(
      MacNativeCardFooterButtonModel(
        id: "copy",
        title: L10n.tr("复制"),
        systemImage: "doc.on.doc",
        helpText: L10n.tr("复制原始下载直链"),
        accessibilityIdentifier: "复制文件链接-\(file.name)",
        alignsTrailing: true
      )
    )

    return MacNativeCardModel(
      id: "file:\(file.name)",
      accessibilityIdentifier: "文件资源-\(file.name)",
      title: file.displayTitle,
      subtitle: makeFileSubtitle(file),
      tags: tags,
      iconURL: preferences.showResourceIcons ? file.icon : nil,
      isIconColor: file.isIconColor ?? preferences.defaultResourceIconColor,
      iconFit: file.iconFit ?? preferences.defaultResourceIconFit,
      fallbackSystemImage: file.normalizedType == .mihomo ? "slider.horizontal.3" : "doc.text",
      trailingBadgeText: badge,
      trailingBadgeStyle: .tag,
      footerButtons: buttons,
      isReordering: isDragReorderActive,
      fixedHeight: SubStoreResourceCardHeight.file,
      dragPayload: "file:\(file.name)"
    )
  }

  private func makeFileSubtitle(_ file: FileDefinition) -> String {
    if let remark = file.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !remark.isEmpty {
      return remark
    }
    var parts: [String] = []
    if file.normalizedType == .mihomo {
      let sourceType = FileSourceType(rawValue: file.sourceType ?? "") ?? .collection
      switch sourceType {
      case .subscription:
        parts.append(
          file.sourceName?.isEmpty == false
            ? L10n.tr("单条「%@」", file.sourceName!)
            : L10n.tr("单条订阅")
        )
      case .collection:
        parts.append(
          file.sourceName?.isEmpty == false
            ? L10n.tr("组合「%@」", file.sourceName!)
            : L10n.tr("组合订阅")
        )
      case .remote: parts.append(L10n.tr("远程模板"))
      case .local: parts.append(L10n.tr("本地模板"))
      case .none: parts.append(L10n.tr("无外部来源"))
      }
    } else {
      parts.append(file.source == "remote" ? L10n.tr("远程文件") : L10n.tr("本地文件"))
    }
    if file.download?.boolValue == true {
      parts.append(L10n.tr("附件下载"))
    }
    return parts.joined(separator: " · ")
  }

  private func makeNativeFileCallbacks(files: [FileDefinition]) -> MacNativeResourceGridCallbacks {
    let map = Dictionary(uniqueKeysWithValues: files.map { ("file:\($0.name)", $0) })
    return MacNativeResourceGridCallbacks(
      onPrimaryTap: { itemID in
        guard let file = map[itemID] else { return }
        preview(file.name)
      },
      onFooterButtonTap: { itemID, buttonID in
        guard let file = map[itemID] else { return }
        switch buttonID {
        case "edit": activeSheet = .editor(.edit(file.name))
        case "code": openQuickCodeEditor(for: file.name)
        case "preview": preview(file.name)
        case "share": activeSheet = .createShare(file.name)
        case "copy": copyDirectLink(for: file)
        default: break
        }
      },
      onContextMenu: { itemID in
        guard let file = map[itemID] else { return nil }
        return makeNativeFileMenu(for: file)
      },
      onMoveItem: { _, fromIndex, toIndex in
        Task {
          await store.move(from: IndexSet(integer: fromIndex), to: toIndex)
        }
      }
    )
  }

  private func makeNativeFileMenu(for file: FileDefinition) -> NSMenu {
    let menu = NSMenu()
    let index = store.files.firstIndex(where: { $0.id == file.id })
    let total = store.files.count

    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("预览处理后原文…"), systemImage: "eye") {
        preview(file.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("编辑文件配置…"), systemImage: "pencil") {
        activeSheet = .editor(.edit(file.name))
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("代码编辑器打开…"),
        systemImage: "chevron.left.forwardslash.chevron.right"
      ) {
        openQuickCodeEditor(for: file.name)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("复制原始下载链接"), systemImage: "doc.on.doc") {
        copyDirectLink(for: file)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("创建公开分享…"), systemImage: "paperplane") {
        activeSheet = .createShare(file.name)
      }
    )
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("一键克隆文件"), systemImage: "plus.square.on.square") {
        Task {
          if await store.cloneFile(file) != nil {
            syncBus.notifyFilesChanged(source: .files)
          }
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
      MacNativeClosureMenuItem(title: L10n.tr("下载处理后文件…"), systemImage: "arrow.down.circle") {
        saveExportedFile(name: file.name, processed: true)
      }
    )
    menu.addItem(
      MacNativeClosureMenuItem(title: L10n.tr("导出原始 JSON 定义…"), systemImage: "curlybraces") {
        saveExportedFile(name: file.name, processed: false)
      }
    )
    menu.addItem(.separator())
    menu.addItem(
      MacNativeClosureMenuItem(
        title: L10n.tr("归档 / 删除…"), systemImage: "trash", isDestructive: true
      ) {
        deletion = FileDeletion(file: file)
      }
    )
    return menu
  }

  // MARK: - 业务动作

  private func copyDirectLink(for file: FileDefinition) {
    guard let url = store.downloadURL(name: file.name) else {
      notifications.show(title: L10n.tr("无法生成下载直链"), kind: .error, channel: "files.copy")
      return
    }
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: L10n.tr("已复制「%@」原始下载链接", file.displayTitle),
      kind: .success,
      channel: "files.copy"
    )
  }

  private func openQuickCodeEditor(for name: String) {
    Task { @MainActor in
      do {
        let fullDraft = try await store.draft(for: .edit(name))
        quickCodePresentation = QuickCodeEditorPresentation(draft: fullDraft)
      } catch {
        previewError = L10n.tr("无法加载文件内容：%@", error.localizedDescription)
      }
    }
  }

  private func preview(_ name: String) {
    previewTask?.cancel()
    previewError = nil
    previewTask = Task { @MainActor in
      do {
        let (draft, result) = try await store.beginPreview(name: name)
        try Task.checkCancellation()
        previewPresentation = FileListPreviewPresentation(
          name: name,
          result: result,
          language: draft.kind == .mihomo ? .yaml : draft.editorLanguage
        )
      } catch NetworkError.canceled {
        return
      } catch is CancellationError {
        return
      } catch {
        previewError = error.localizedDescription
      }
      previewTask = nil
    }
  }

  private func archiveWithUndo(_ name: String) {
    Task { @MainActor in
      let token = await store.delete(name: name, mode: .archive)
      if let token {
        syncBus.notifyFilesChanged(source: .files)
        notifications.show(
          title: L10n.tr("已归档「%@」", name),
          kind: .success,
          duration: 4.8,
          channel: "files.archive",
          actionTitle: L10n.tr("撤销")
        ) {
          Task { @MainActor in
            if await store.restoreArchived(token) {
              syncBus.notifyFilesChanged(source: .files)
            }
          }
        }
      }
    }
  }

  private func deletePermanently(_ name: String) {
    Task { @MainActor in
      _ = await store.delete(name: name, mode: .permanent)
      syncBus.notifyFilesChanged(source: .files)
    }
  }

  private func saveExportedFile(name: String, processed: Bool) {
    Task { @MainActor in
      guard let tempURL = await store.export(name: name, processed: processed) else { return }
      let panel = NSSavePanel()
      panel.nameFieldStringValue = tempURL.lastPathComponent
      panel.allowedContentTypes = processed ? [.plainText, .yaml, .json] : [.json]
      panel.canCreateDirectories = true
      guard panel.runModal() == .OK, let destination = panel.url else { return }
      do {
        let data = try Data(contentsOf: tempURL)
        try data.write(to: destination, options: .atomic)
        notifications.show(
          title: L10n.tr("已保存至 %@", destination.lastPathComponent),
          kind: .success,
          channel: "files.export"
        )
      } catch {
        notifications.show(
          title: L10n.tr("保存失败：%@", error.localizedDescription),
          kind: .error,
          channel: "files.export"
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
    do {
      guard let url = try result.get().first else { return }
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      let count = await store.importDefinitions(try Data(contentsOf: url))
      if count > 0 {
        syncBus.notifyFilesChanged(source: .files)
      }
    } catch {
      store.report(error)
    }
  }

  private func handleCommand(_ command: NavigationCommand?) {
    guard let command, isSectionActive else { return }
    switch command.kind {
    case .create:
      coordinator.consumeCommand(command.id)
      activeSheet = .createType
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
    case .file(let name):
      coordinator.consumeTarget { $0 == target }
      activeSheet = .editor(.edit(name))
    case .importedFile(let url, .files):
      coordinator.consumeTarget { $0 == target }
      Task { await importFile(.success([url])) }
    default:
      break
    }
  }
}

// MARK: - 内部状态载体

private enum ActiveSheet: Identifiable {
  case createType
  case editor(FilesRoute)
  case createShare(String)

  var id: String {
    switch self {
    case .createType: "createType"
    case .editor(let route): "editor-\(route)"
    case .createShare(let name): "createShare-\(name)"
    }
  }
}

private struct FileDeletion: Identifiable {
  let id = UUID()
  let name: String
  let displayTitle: String
  let meta: String
  let systemImage: String

  init(file: FileDefinition) {
    self.name = file.name
    self.displayTitle = file.displayTitle
    let kindTitle = file.normalizedType.title
    let sourceLabel = file.source == "remote" ? L10n.tr("远程") : L10n.tr("本地")
    self.meta =
      file.displayTitle == file.name
      ? "\(kindTitle) · \(sourceLabel)"
      : "\(kindTitle) · \(file.name)"
    self.systemImage = file.normalizedType.systemImage
  }
}

private struct FileListPreviewPresentation: Identifiable {
  let id = UUID()
  let name: String
  let result: FilePreviewResult
  let language: EditorLanguage
}

private struct QuickCodeEditorPresentation: Identifiable {
  let id = UUID()
  let draft: FileDraft
}
