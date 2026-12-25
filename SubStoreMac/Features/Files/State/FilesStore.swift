import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class FilesStore {
  enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case refreshing
    case failed(String)
  }

  enum WriteState: Equatable {
    case ready
    case submitting
    case succeeded(String)
    case failed(String)
  }

  enum ListFilter: Equatable, Hashable, Sendable {
    case all
    case remote
    case local
    case regular
    case mihomo
    case untagged
    case tag(String)
  }

  struct ArchivedUndoToken: Equatable, Sendable {
    let name: String
    let archiveID: String?
  }

  private(set) var loadState: LoadState = .idle
  private(set) var writeState: WriteState = .ready
  private(set) var lastWriteWasArchiveSuccess = false
  private(set) var files: [FileDefinition] = [] {
    didSet { dataRevision &+= 1 }
  }
  private(set) var subscriptions: [Subscription] = []
  private(set) var collections: [Collection] = []
  private(set) var previewingFileName: String?
  private(set) var loadedContextID: String?
  private(set) var needsReload = false

  var searchText = ""
  var listFilter: ListFilter = .all

  /// 兼容按标签筛选的便捷读写属性。
  var selectedTag: String? {
    get {
      if case .tag(let tag) = listFilter { return tag }
      return nil
    }
    set {
      listFilter = newValue.map(ListFilter.tag) ?? .all
    }
  }

  @ObservationIgnored private var fileService: FileService?
  @ObservationIgnored private var subscriptionService: SubscriptionService?
  @ObservationIgnored private var collectionService: CollectionService?
  @ObservationIgnored private var archiveService: ArchiveService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var currentContextID: String?
  @ObservationIgnored private var dataRevision: UInt64 = 0
  @ObservationIgnored private var cachedFilteredKey: (UInt64, ListFilter, String)?
  @ObservationIgnored private var cachedFilteredFiles: [FileDefinition] = []
  @ObservationIgnored private var cachedTagsRevision: UInt64 = .max
  @ObservationIgnored private var cachedTags: [String] = []

  var filteredFiles: [FileDefinition] {
    let sourceFiles = files
    let filter = listFilter
    let query = searchText
    if let cached = cachedFilteredKey,
      cached.0 == dataRevision,
      cached.1 == filter,
      cached.2 == query
    {
      return cachedFilteredFiles
    }
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let result: [FileDefinition]
    if filter == .all && keyword.isEmpty {
      result = sourceFiles
    } else {
      result = sourceFiles.filter { file in
        let matchesFilter: Bool
        switch filter {
        case .all:
          matchesFilter = true
        case .remote:
          matchesFilter =
            file.source == "remote"
            || (file.normalizedType == .mihomo && file.sourceType == "remote")
        case .local:
          matchesFilter =
            file.source == "local"
            || (file.source == nil && file.sourceType != "remote")
        case .regular:
          matchesFilter = file.normalizedType == .regular
        case .mihomo:
          matchesFilter = file.normalizedType == .mihomo
        case .untagged:
          matchesFilter = (file.tag ?? []).isEmpty
        case .tag(let tag):
          matchesFilter = (file.tag ?? []).contains(tag)
        }
        guard matchesFilter else { return false }
        guard !keyword.isEmpty else { return true }
        return file.name.localizedCaseInsensitiveContains(keyword)
          || file.displayTitle.localizedCaseInsensitiveContains(keyword)
          || (file.remark?.localizedCaseInsensitiveContains(keyword) ?? false)
          || (file.tag ?? []).contains { $0.localizedCaseInsensitiveContains(keyword) }
      }
    }
    cachedFilteredKey = (dataRevision, filter, query)
    cachedFilteredFiles = result
    return result
  }

  var tags: [String] {
    let sourceFiles = files
    if cachedTagsRevision != dataRevision {
      cachedTagsRevision = dataRevision
      cachedTags = orderedUniqueTags(sourceFiles.map { $0.tag ?? [] })
    }
    return cachedTags
  }

  /// 按全局 `tagOrder` 排序当前文件标签。
  func tags(orderedBy tagOrder: [String]) -> [String] {
    sortTagsByGlobalOrder(tags, tagOrder: tagOrder)
  }

  /// 全局标签变更后立即同步内存中的文件标签与当前 `listFilter`。
  func applyTagMutationLocally(_ mutation: TagMutation) {
    var updatedFiles = files
    var changed = false
    for index in updatedFiles.indices {
      guard let currentTags = updatedFiles[index].tag, !currentTags.isEmpty else { continue }
      let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
      if nextTags != currentTags {
        updatedFiles[index].tag = nextTags
        changed = true
      }
    }
    if changed {
      files = updatedFiles
    }

    if case .tag(let currentFilterTag) = listFilter {
      let event = TagMutationEvent(mutation: mutation, modules: [.file])
      if let resolved = ResourceTags.resolveFilteredTag(
        currentFilterTag,
        module: .file,
        event: event
      ) {
        listFilter = .tag(resolved)
      } else {
        listFilter = .all
      }
    }
  }

  /// 静默刷新文件列表并返回是否成功（失败时不覆盖本地内存状态）。
  func reloadQuietly() async -> Bool {
    guard let baseURL, let fileService, let subscriptionService, let collectionService else {
      return false
    }
    do {
      async let fetchedFiles = fileService.summaries(baseURL: baseURL)
      async let fetchedSubs = subscriptionService.list(baseURL: baseURL)
      async let fetchedCols = collectionService.list(baseURL: baseURL)
      files = try await fetchedFiles
      subscriptions = (try? await fetchedSubs) ?? subscriptions
      collections = (try? await fetchedCols) ?? collections
      loadedContextID = currentContextID
      needsReload = false
      loadState = files.isEmpty ? .empty : .loaded
      return true
    } catch {
      return false
    }
  }

  var hasRemoteFiles: Bool {
    files.contains {
      $0.source == "remote"
        || ($0.normalizedType == .mihomo && $0.sourceType == "remote")
    }
  }

  var hasLocalFiles: Bool {
    files.contains {
      $0.source == "local"
        || ($0.source == nil && $0.sourceType != "remote")
    }
  }

  var hasMihomoFiles: Bool {
    files.contains { $0.normalizedType == .mihomo }
  }

  var hasUntaggedFiles: Bool {
    files.contains { ($0.tag ?? []).isEmpty }
  }

  var isFiltering: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listFilter != .all
  }

  func clearFilters() {
    searchText = ""
    listFilter = .all
  }

  func configure(client: any APIClient, baseURL: URL?) {
    files = []
    subscriptions = []
    collections = []
    previewingFileName = nil
    loadState = .idle
    writeState = .ready
    lastWriteWasArchiveSuccess = false
    loadedContextID = nil
    currentContextID = nil
    needsReload = false
    self.baseURL = baseURL
    fileService = FileService(client: client)
    subscriptionService = SubscriptionService(client: client)
    collectionService = CollectionService(client: client)
    archiveService = ArchiveService(client: client)
  }

  func bindContext(
    _ contextID: String,
    client: any APIClient,
    baseURL: URL?
  ) {
    if currentContextID == contextID {
      self.baseURL = baseURL
      fileService = FileService(client: client)
      subscriptionService = SubscriptionService(client: client)
      collectionService = CollectionService(client: client)
      archiveService = ArchiveService(client: client)
      return
    }
    configure(client: client, baseURL: baseURL)
    currentContextID = contextID
  }

  func markNeedsReload() {
    needsReload = true
  }

  func loadIfNeeded() async {
    let hasCachedResult = loadState == .loaded || loadState == .empty
    if let currentContextID,
      loadedContextID == currentContextID,
      hasCachedResult
    {
      guard needsReload else { return }
      await load(force: true, silent: true)
      return
    }
    await load(force: true, silent: false)
  }

  func load(force: Bool = false, silent: Bool = false) async {
    guard force || loadState == .idle || isFailed else { return }
    let hadLoadedBefore = loadState == .loaded || loadState == .empty || loadState == .refreshing
    guard let baseURL, let fileService, let subscriptionService, let collectionService else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    if !silent && !hadLoadedBefore && files.isEmpty {
      loadState = .loading
    } else if hadLoadedBefore {
      loadState = .refreshing
    }
    do {
      async let files = fileService.summaries(baseURL: baseURL)
      async let subscriptions = subscriptionService.list(baseURL: baseURL)
      async let collections = collectionService.list(baseURL: baseURL)
      self.files = try await files
      self.subscriptions = (try? await subscriptions) ?? []
      self.collections = (try? await collections) ?? []
      loadedContextID = currentContextID
      needsReload = false
      loadState = self.files.isEmpty ? .empty : .loaded
    } catch is CancellationError {
      if hadLoadedBefore {
        updateEmptyState()
      }
      return
    } catch {
      if silent && hadLoadedBefore {
        updateEmptyState()
      } else {
        loadState = .failed(error.localizedDescription)
      }
    }
  }

  func draft(for route: FilesRoute) async throws -> FileDraft {
    switch route {
    case .create(let kind):
      return FileDraft(kind: kind)
    case .edit(let name):
      guard let baseURL, let fileService else {
        throw SubscriptionStoreError.missingConnection
      }
      let fullFile = try await fileService.detail(name: name, baseURL: baseURL)
      return FileDraft(file: fullFile)
    }
  }

  func validationIssue(for draft: FileDraft) -> String? {
    if draft.normalizedName.isEmpty {
      return L10n.tr("请输入文件名称")
    }
    if draft.normalizedName.contains("/") {
      return L10n.tr("文件名称不能包含斜杠 /")
    }
    if !isUnique(draft) {
      return L10n.tr("已存在同名文件，请更换名称")
    }
    if draft.kind == .regular, draft.source == .remote,
      draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return L10n.tr("远程文件必须填写远程链接")
    }
    if draft.kind == .mihomo {
      if [.subscription, .collection].contains(draft.sourceType),
        draft.sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        return L10n.tr("请选择 Mihomo 来源名称")
      }
      if draft.sourceType == .remote,
        draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        return L10n.tr("远程来源必须填写远程链接")
      }
    }
    return nil
  }

  func save(_ draft: FileDraft, successMessage: String = L10n.tr("保存成功")) async -> Bool {
    lastWriteWasArchiveSuccess = false
    if let issue = validationIssue(for: draft) {
      writeState = .failed(issue)
      return false
    }
    writeState = .submitting
    guard let baseURL, let fileService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      let result =
        draft.originalName == nil
        ? try await fileService.create(draft, baseURL: baseURL)
        : try await fileService.update(draft, baseURL: baseURL)
      replace(originalName: draft.originalName, with: result)
      writeState = .succeeded(successMessage)
      loadState = .loaded
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  /// 生成不与现有文件冲突的克隆名称，自动保留扩展名（如 `clash.conf` -> `clash 副本.conf` -> `clash 副本 2.conf`）。
  nonisolated static func uniqueCloneName(
    for baseName: String,
    existingNames: Set<String>
  ) -> String {
    let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
    let fallback = trimmed.isEmpty ? L10n.tr("文件") : trimmed

    let stem: String
    let ext: String
    if let dotIndex = fallback.lastIndex(of: "."),
      dotIndex != fallback.startIndex,
      fallback.index(after: dotIndex) < fallback.endIndex
    {
      stem = String(fallback[..<dotIndex])
      ext = String(fallback[dotIndex...])
    } else {
      stem = fallback
      ext = ""
    }

    let firstCandidate = L10n.tr("%@ 副本%@", stem, ext)
    if !existingNames.contains(firstCandidate) {
      return firstCandidate
    }
    var index = 2
    while true {
      let candidate = L10n.tr("%@ 副本 %lld%@", stem, index, ext)
      if !existingNames.contains(candidate) {
        return candidate
      }
      index += 1
    }
  }

  /// 一键克隆文件（完整拉取定义与源码并自动防重名编号）。
  @discardableResult
  func cloneFile(_ file: FileDefinition) async -> FileDefinition? {
    do {
      var clonedDraft = try await draft(for: .edit(file.name))
      let existingNames = Set(files.map(\.name))
      let cloneName = Self.uniqueCloneName(for: file.name, existingNames: existingNames)
      clonedDraft.originalName = nil
      clonedDraft.name = cloneName
      if let display = file.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
        !display.isEmpty
      {
        clonedDraft.displayName = L10n.tr("%@ 副本", display)
      }
      guard await save(clonedDraft, successMessage: L10n.tr("已克隆文件「%@」", cloneName)) else {
        return nil
      }
      return files.first { $0.name == cloneName }
    } catch {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(L10n.tr("克隆文件失败：%@", error.localizedDescription))
      return nil
    }
  }

  /// 持久化文件代码预览/编辑语言到后端定义。
  @discardableResult
  func persistPreviewLanguage(name: String, language: EditorLanguage) async -> Bool {
    do {
      var fullDraft = try await draft(for: .edit(name))
      guard fullDraft.editorLanguage != language else { return true }
      fullDraft.editorLanguage = language
      guard let baseURL, let fileService else { return false }
      let updated = try await fileService.update(fullDraft, baseURL: baseURL)
      replace(originalName: fullDraft.originalName, with: updated)
      return true
    } catch {
      return false
    }
  }

  @discardableResult
  func delete(name: String, mode: DeleteMode) async -> ArchivedUndoToken? {
    lastWriteWasArchiveSuccess = false
    writeState = .submitting
    guard let baseURL, let fileService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      try await fileService.delete(name: name, mode: mode, baseURL: baseURL)
      withAnimation(.snappy(duration: 0.22)) {
        files.removeAll { $0.name == name }
      }
      updateEmptyState()
      lastWriteWasArchiveSuccess = (mode == .archive)
      writeState = .succeeded(mode == .archive ? L10n.tr("已移到归档") : L10n.tr("已永久删除"))
      guard mode == .archive else { return nil }
      var latestArchiveID: String?
      if let archiveService, let entries = try? await archiveService.list(baseURL: baseURL) {
        latestArchiveID =
          entries
          .filter { $0.itemType == .file && $0.name == name }
          .sorted { ($0.archivedAt ?? 0) > ($1.archivedAt ?? 0) }
          .first?.id
      }
      return ArchivedUndoToken(name: name, archiveID: latestArchiveID)
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  @discardableResult
  func restoreArchived(_ token: ArchivedUndoToken) async -> Bool {
    lastWriteWasArchiveSuccess = false
    guard let baseURL, let archiveService, let archiveID = token.archiveID else {
      writeState = .failed(L10n.tr("未找到对应归档条目，请前往归档回收站手动恢复"))
      return false
    }
    writeState = .submitting
    do {
      _ = try await archiveService.restore(id: archiveID, baseURL: baseURL)
      await load(force: true)
      writeState = .succeeded(L10n.tr("已恢复「%@」", token.name))
      return true
    } catch {
      writeState = .failed(L10n.tr("恢复归档失败：%@", error.localizedDescription))
      return false
    }
  }

  func move(from offsets: IndexSet, to destination: Int) async {
    guard !isFiltering else { return }
    files.move(fromOffsets: offsets, toOffset: destination)
    guard let baseURL, let fileService else { return }
    do {
      files = try await fileService.sort(names: files.map(\.name), baseURL: baseURL)
    } catch {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(L10n.tr("文件排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  /// 从列表触发预览并维护 `previewingFileName` 行尾加载指示态。
  func beginPreview(name: String) async throws -> (draft: FileDraft, result: FilePreviewResult) {
    previewingFileName = name
    defer {
      if previewingFileName == name {
        previewingFileName = nil
      }
    }
    let fullDraft = try await draft(for: .edit(name))
    let result = try await preview(fullDraft)
    return (fullDraft, result)
  }

  func preview(_ draft: FileDraft) async throws -> FilePreviewResult {
    guard let baseURL, let fileService else {
      throw SubscriptionStoreError.missingConnection
    }
    return try await fileService.preview(draft, baseURL: baseURL)
  }

  /// 生成 `/api/file/:name` 下载直链（供右滑/长按复制）。
  func downloadURL(name: String) -> URL? {
    guard let baseURL else { return nil }
    return SubscriptionDownloadURLBuilder.fileDownloadURL(baseURL: baseURL, name: name)
  }

  func export(name: String, processed: Bool) async -> URL? {
    guard let baseURL, let fileService else {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      let file =
        processed
        ? try await fileService.processedContent(name: name, baseURL: baseURL)
        : try await fileService.exportDefinition(name: name, baseURL: baseURL)
      let filename = file.suggestedFilename ?? (processed ? name : "\(name).json")
      let directory = FileManager.default.temporaryDirectory
        .appending(path: "SubStoreFileExports", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let url = directory.appending(path: filename, directoryHint: .notDirectory)
      try file.data.write(to: url, options: .atomic)
      return url
    } catch {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  func importDefinitions(_ data: Data) async -> Int {
    lastWriteWasArchiveSuccess = false
    let decoder = JSONDecoder()
    let definitions: [FileDefinition]
    if let values = try? decoder.decode([FileDefinition].self, from: data) {
      definitions = values
    } else if let value = try? decoder.decode(FileDefinition.self, from: data) {
      definitions = [value]
    } else {
      writeState = .failed(L10n.tr("无法识别导入文件"))
      return 0
    }
    var count = 0
    for definition in definitions {
      var draft = FileDraft(file: definition)
      draft.originalName = nil
      if await save(draft) { count += 1 }
    }
    lastWriteWasArchiveSuccess = false
    writeState = .succeeded(L10n.tr("已导入 %lld 项", count))
    return count
  }

  func clearWriteState() {
    lastWriteWasArchiveSuccess = false
    writeState = .ready
  }

  func report(_ error: Error) {
    lastWriteWasArchiveSuccess = false
    writeState = .failed(error.localizedDescription)
  }

  private var isFailed: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private func isUnique(_ draft: FileDraft) -> Bool {
    draft.originalName == draft.normalizedName
      || !files.contains { $0.name == draft.normalizedName }
  }

  private func replace(originalName: String?, with value: FileDefinition) {
    if let originalName, let index = files.firstIndex(where: { $0.name == originalName }) {
      files[index] = value
    } else if let index = files.firstIndex(where: { $0.name == value.name }) {
      files[index] = value
    } else {
      files.append(value)
    }
  }

  private func updateEmptyState() {
    loadState = files.isEmpty ? .empty : .loaded
  }
}
