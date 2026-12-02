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
      case .all: "全部"
      case .regular: "普通文件"
      case .mihomo: "Mihomo 配置"
      }
    }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus
  @Environment(AppTabStores.self) private var tabStores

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

  private var canReorder: Bool {
    !store.isFiltering && kindScope == .all
  }

  var body: some View {
    @Bindable var bindableStore = store

    Group {
      switch store.loadState {
      case .idle, .loading:
        VStack(spacing: 10) {
          ProgressView()
          Text("正在加载文件与 Mihomo 配置…")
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
              title: "文件加载失败",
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
    .navigationTitle("文件")
    .navigationSubtitle("\(regularCount) 个普通文件 · \(mihomoCount) 个 Mihomo 配置")
    .searchable(
      text: $bindableStore.searchText,
      placement: .toolbar,
      prompt: "搜索文件名称、备注或标签"
    )
    .toolbar {
      toolbarItems
    }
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
        .environment(notifications)
        .environment(syncBus)
      case .createShare(let fileName):
        CreateShareFromResourceView(type: .file, name: fileName)
          .environment(appState)
          .environment(notifications)
          .environment(syncBus)
      }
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
        let ok = await store.save(updatedDraft, successMessage: "代码修改已保存")
        if ok {
          syncBus.notifyFilesChanged(source: .files)
        }
        return ok
      }
    }
    .sheet(item: $deletion) { item in
      SubStoreConfirmSheet.resourceDelete(
        title: "删除文件",
        subject: SubStoreConfirmSheet.Subject(
          icon: item.systemImage,
          name: item.displayTitle,
          meta: item.meta
        ),
        reason: "移到归档后可随时一键撤销或在归档回收站中恢复；永久删除无法撤销。",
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
      "操作失败",
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button("好") { previewError = nil }
    } message: {
      Text(previewError ?? "")
    }
    .onChange(of: store.writeState) { _, state in
      if case .succeeded(let message) = state, message == "已移到归档" {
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
    .onDisappear {
      previewTask?.cancel()
    }
  }

  // MARK: - 桌面工具栏

  @ToolbarContentBuilder
  private var toolbarItems: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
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
      .help("重新加载文件与 Mihomo 配置列表 (⌘R)")

      Menu {
        Button("新建普通文件…", systemImage: "doc.text") {
          activeSheet = .editor(.create(.regular))
        }
        Button("新建 Mihomo 配置…", systemImage: "slider.horizontal.3") {
          activeSheet = .editor(.create(.mihomo))
        }
        Divider()
        Button("导入 Sub-Store JSON 定义…", systemImage: "square.and.arrow.down") {
          showsImporter = true
        }
        Button("打开新建向导…", systemImage: "plus.rectangle.on.rectangle") {
          activeSheet = .createType
        }
        Divider()
        Button("清理后端缓存", systemImage: "sparkles") {
          refreshBackendCache()
        }
      } label: {
        Label("新建与导入", systemImage: "plus")
      }
      .help("新建或导入文件 (⌘N)")
    }
  }

  // MARK: - 主工作台列表

  private var workspaceContent: some View {
    VStack(spacing: 0) {
      headerFilterBar

      Divider()
        .overlay(SubStorePalette.line)

      List {
        if store.files.isEmpty {
          EmptyStateCard(
            systemImage: "doc.badge.plus",
            title: "还没有文件",
            message: "创建普通配置文件、Mihomo Profile 模板，或导入 Sub-Store JSON 定义。",
            tone: .blue,
            actionTitle: "新建文件",
            actionSystemImage: "plus"
          ) {
            activeSheet = .createType
          }
          .frame(maxWidth: 480)
          .frame(maxWidth: .infinity)
          .padding(.top, 36)
          .plainRow()
        } else if visibleFiles.isEmpty {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: "没有匹配的文件",
            message: "尝试更改搜索词、切换分类视角或清除标签筛选。",
            tone: .neutral,
            actionTitle: "重置筛选",
            actionSystemImage: "xmark.circle"
          ) {
            kindScope = .all
            store.clearFilters()
          }
          .frame(maxWidth: 460)
          .frame(maxWidth: .infinity)
          .padding(.top, 36)
          .plainRow()
        } else {
          Section {
            ForEach(Array(visibleFiles.enumerated()), id: \.element.id) { index, file in
              fileCell(file, index: index, total: visibleFiles.count)
                .plainRow()
            }
            .onMove { offsets, destination in
              guard canReorder else { return }
              Task { await store.move(from: offsets, to: destination) }
            }
          } header: {
            SubStoreSectionTitle(
              verbatim: kindScope == .all ? "全部文件" : kindScope.title,
              count: visibleFiles.count,
              topPadding: SubStoreMetrics.Spacing.sectionTopFirst
            )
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
          selection: $kindScope,
          options: KindScope.allCases,
          small: true
        ) { scope in
          switch scope {
          case .all:
            Text("全部 (\(store.files.count))")
          case .regular:
            Text("普通文件 (\(regularCount))")
          case .mihomo:
            Text("Mihomo (\(mihomoCount))")
          }
        }
        .frame(maxWidth: 360)
        .accessibilityIdentifier("文件类型分类切换")

        Spacer(minLength: 8)

        if canReorder && !store.files.isEmpty {
          Label("支持拖拽排序 · 单击行预览原文", systemImage: "hand.draw")
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        } else if store.isFiltering || kindScope != .all {
          Button("清除筛选") {
            kindScope = .all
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
          if store.hasRemoteFiles {
            SubStoreFilterChip("远程来源", selected: store.listFilter == .remote) {
              store.listFilter = .remote
            }
          }
          if store.hasLocalFiles {
            SubStoreFilterChip("本地来源", selected: store.listFilter == .local) {
              store.listFilter = .local
            }
          }
          if !store.tags.isEmpty && store.hasUntaggedFiles {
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

  private func fileCell(_ file: FileDefinition, index: Int, total: Int) -> some View {
    FileRowView(
      file: file,
      isPreviewing: store.previewingFileName == file.name,
      showsCustomIcon: preferences.showResourceIcons,
      defaultIconColor: preferences.defaultResourceIconColor,
      defaultIconFit: preferences.defaultResourceIconFit,
      onPreview: { preview(file.name) },
      onCodeEdit: { openQuickCodeEditor(for: file.name) },
      onEdit: { activeSheet = .editor(.edit(file.name)) },
      onCopyLink: { copyDirectLink(for: file) }
    )
    .onTapGesture {
      preview(file.name)
    }
    .accessibilityIdentifier("文件资源-\(file.name)")
    .contextMenu {
      fileContextMenu(for: file, index: index, total: total)
    }
  }

  @ViewBuilder
  private func fileContextMenu(for file: FileDefinition, index: Int, total: Int) -> some View {
    Button("预览处理后原文…", systemImage: "eye") {
      preview(file.name)
    }
    Button("编辑文件配置…", systemImage: "pencil") {
      activeSheet = .editor(.edit(file.name))
    }
    Button("代码编辑器打开…", systemImage: "chevron.left.forwardslash.chevron.right") {
      openQuickCodeEditor(for: file.name)
    }
    Button("复制原始下载链接", systemImage: "doc.on.doc") {
      copyDirectLink(for: file)
    }
    Button("创建公开分享…", systemImage: "paperplane") {
      activeSheet = .createShare(file.name)
    }
    Divider()
    Button("一键克隆文件", systemImage: "plus.square.on.square") {
      Task {
        if await store.cloneFile(file) != nil {
          syncBus.notifyFilesChanged(source: .files)
        }
      }
    }
    if canReorder && total > 1 {
      Divider()
      if index > 0 {
        Button("置顶", systemImage: "arrow.up.to.line") {
          Task { await store.move(from: IndexSet(integer: index), to: 0) }
        }
        Button("上移一位", systemImage: "arrow.up") {
          Task { await store.move(from: IndexSet(integer: index), to: index - 1) }
        }
      }
      if index < total - 1 {
        Button("下移一位", systemImage: "arrow.down") {
          Task { await store.move(from: IndexSet(integer: index), to: index + 2) }
        }
      }
    }
    Divider()
    Button("下载处理后文件…", systemImage: "arrow.down.circle") {
      saveExportedFile(name: file.name, processed: true)
    }
    Button("导出原始 JSON 定义…", systemImage: "curlybraces") {
      saveExportedFile(name: file.name, processed: false)
    }
    Divider()
    Button("归档 / 删除…", systemImage: "trash", role: .destructive) {
      deletion = FileDeletion(file: file)
    }
  }

  // MARK: - 业务动作

  private func copyDirectLink(for file: FileDefinition) {
    guard let url = store.downloadURL(name: file.name) else {
      notifications.show(title: "无法生成下载直链", kind: .error, channel: "files.copy")
      return
    }
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: "已复制「\(file.displayTitle)」原始下载链接",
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
        previewError = "无法加载文件内容：\(error.localizedDescription)"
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
          title: "已归档「\(name)」",
          kind: .success,
          duration: 4.8,
          channel: "files.archive",
          actionTitle: "撤销"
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
          title: "已保存至 \(destination.lastPathComponent)",
          kind: .success,
          channel: "files.export"
        )
      } catch {
        notifications.show(
          title: "保存失败：\(error.localizedDescription)",
          kind: .error,
          channel: "files.export"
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
    case .manageBackends:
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
    let sourceLabel = file.source == "remote" ? "远程" : "本地"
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
