import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class ArtifactsStore {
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

  enum SyncState: Equatable {
    case idle
    case running(name: String?, completed: Int, total: Int)
    case finished(ArtifactSyncSummary)
  }

  enum ListFilter: Equatable, Hashable, Sendable {
    case all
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
  private(set) var syncState: SyncState = .idle
  private(set) var artifacts: [Artifact] = [] {
    didSet { dataRevision &+= 1 }
  }
  private(set) var subscriptions: [Subscription] = []
  private(set) var collections: [Collection] = []
  private(set) var files: [FileDefinition] = []
  private(set) var loadedContextID: String?
  private(set) var needsReload = false
  var searchText = ""
  var listFilter: ListFilter = .all

  var selectedTag: String? {
    get {
      if case .tag(let tag) = listFilter { return tag }
      return nil
    }
    set {
      listFilter = newValue.map(ListFilter.tag) ?? .all
    }
  }

  @ObservationIgnored private var artifactService: ArtifactService?
  @ObservationIgnored private var subscriptionService: SubscriptionService?
  @ObservationIgnored private var collectionService: CollectionService?
  @ObservationIgnored private var fileService: FileService?
  @ObservationIgnored private var archiveService: ArchiveService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var currentContextID: String?
  @ObservationIgnored private var dataRevision: UInt64 = 0
  @ObservationIgnored private var cachedFilteredKey: (UInt64, ListFilter, String)?
  @ObservationIgnored private var cachedFilteredArtifacts: [Artifact] = []
  @ObservationIgnored private var cachedTagsRevision: UInt64 = .max
  @ObservationIgnored private var cachedTags: [String] = []

  var filteredArtifacts: [Artifact] {
    let sourceArtifacts = artifacts
    let filter = listFilter
    let query = searchText
    if let cached = cachedFilteredKey,
      cached.0 == dataRevision,
      cached.1 == filter,
      cached.2 == query
    {
      return cachedFilteredArtifacts
    }
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let result: [Artifact]
    if filter == .all && keyword.isEmpty {
      result = sourceArtifacts
    } else {
      result = sourceArtifacts.filter { artifact in
        let matchesTag: Bool
        switch filter {
        case .all:
          matchesTag = true
        case .untagged:
          matchesTag = (artifact.tag ?? []).isEmpty
        case .tag(let tag):
          matchesTag = (artifact.tag ?? []).contains(tag)
        }
        guard matchesTag else { return false }
        guard !keyword.isEmpty else { return true }
        return artifact.name.localizedCaseInsensitiveContains(keyword)
          || artifact.displayTitle.localizedCaseInsensitiveContains(keyword)
          || (artifact.remark?.localizedCaseInsensitiveContains(keyword) == true)
          || (artifact.source?.localizedCaseInsensitiveContains(keyword) == true)
      }
    }
    cachedFilteredKey = (dataRevision, filter, query)
    cachedFilteredArtifacts = result
    return result
  }

  var tags: [String] {
    let sourceArtifacts = artifacts
    if cachedTagsRevision != dataRevision {
      cachedTagsRevision = dataRevision
      cachedTags = orderedUniqueTags(sourceArtifacts.map { $0.tag ?? [] })
    }
    return cachedTags
  }

  /// 按全局 `tagOrder` 排序当前同步产物标签。
  func tags(orderedBy tagOrder: [String]) -> [String] {
    sortTagsByGlobalOrder(tags, tagOrder: tagOrder)
  }

  /// 全局标签变更后立即同步内存中的同步产物标签与当前 `listFilter`。
  func applyTagMutationLocally(_ mutation: TagMutation) {
    var updated = artifacts
    var changed = false
    for index in updated.indices {
      guard let currentTags = updated[index].tag, !currentTags.isEmpty else { continue }
      let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
      if nextTags != currentTags {
        updated[index].tag = nextTags
        changed = true
      }
    }
    if changed {
      artifacts = updated
    }

    if case .tag(let currentFilterTag) = listFilter {
      let event = TagMutationEvent(mutation: mutation, modules: [.artifact])
      if let resolved = ResourceTags.resolveFilteredTag(
        currentFilterTag,
        module: .artifact,
        event: event
      ) {
        listFilter = .tag(resolved)
      } else {
        listFilter = .all
      }
    }
  }

  /// 静默刷新同步产物列表并返回是否成功（失败时不覆盖本地内存状态）。
  func reloadQuietly() async -> Bool {
    guard
      let baseURL,
      let artifactService,
      let subscriptionService,
      let collectionService,
      let fileService
    else {
      return false
    }
    do {
      async let fetchedArtifacts = artifactService.list(baseURL: baseURL)
      async let fetchedSubs = subscriptionService.list(baseURL: baseURL)
      async let fetchedCols = collectionService.list(baseURL: baseURL)
      async let fetchedFiles = fileService.summaries(baseURL: baseURL)
      artifacts = try await fetchedArtifacts
      subscriptions = (try? await fetchedSubs) ?? subscriptions
      collections = (try? await fetchedCols) ?? collections
      files = (try? await fetchedFiles) ?? files
      loadedContextID = currentContextID
      needsReload = false
      loadState = artifacts.isEmpty ? .empty : .loaded
      return true
    } catch {
      return false
    }
  }

  var hasUntaggedArtifacts: Bool {
    artifacts.contains { ($0.tag ?? []).isEmpty }
  }

  var isFiltering: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listFilter != .all
  }

  func clearFilters() {
    searchText = ""
    listFilter = .all
  }

  var cloudRepositoryURL: URL? {
    if let raw = artifacts.compactMap(\.url).first(where: { !$0.isEmpty }),
      let url = URL(string: raw),
      let host = url.host
    {
      if host.contains("githubusercontent.com") {
        let components = url.pathComponents.filter { $0 != "/" }
        if let owner = components.first {
          return URL(string: "https://gist.github.com/\(owner)")
        }
      }
      return url
    }
    return URL(string: "https://gist.github.com")
  }

  var isSyncing: Bool {
    if case .running = syncState { return true }
    return false
  }

  func configure(client: any APIClient, baseURL: URL?) {
    artifacts = []
    subscriptions = []
    collections = []
    files = []
    loadState = .idle
    writeState = .ready
    lastWriteWasArchiveSuccess = false
    syncState = .idle
    loadedContextID = nil
    currentContextID = nil
    needsReload = false
    self.baseURL = baseURL
    artifactService = ArtifactService(client: client)
    subscriptionService = SubscriptionService(client: client)
    collectionService = CollectionService(client: client)
    fileService = FileService(client: client)
    archiveService = ArchiveService(client: client)
  }

  func bindContext(
    _ contextID: String,
    client: any APIClient,
    baseURL: URL?
  ) {
    if currentContextID == contextID {
      self.baseURL = baseURL
      artifactService = ArtifactService(client: client)
      subscriptionService = SubscriptionService(client: client)
      collectionService = CollectionService(client: client)
      fileService = FileService(client: client)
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
    guard
      let baseURL,
      let artifactService,
      let subscriptionService,
      let collectionService,
      let fileService
    else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    if !silent && !hadLoadedBefore && artifacts.isEmpty {
      loadState = .loading
    } else if hadLoadedBefore {
      loadState = .refreshing
    }
    do {
      async let artifacts = artifactService.list(baseURL: baseURL)
      async let subscriptions = subscriptionService.list(baseURL: baseURL)
      async let collections = collectionService.list(baseURL: baseURL)
      async let files = fileService.summaries(baseURL: baseURL)
      self.artifacts = try await artifacts
      self.subscriptions = (try? await subscriptions) ?? []
      self.collections = (try? await collections) ?? []
      self.files = (try? await files) ?? []
      loadedContextID = currentContextID
      needsReload = false
      updateEmptyState()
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

  func draft(for route: ArtifactsRoute) async throws -> ArtifactDraft {
    switch route {
    case .create:
      return ArtifactDraft()
    case .edit(let name):
      guard let baseURL, let artifactService else {
        throw SubscriptionStoreError.missingConnection
      }
      return ArtifactDraft(
        artifact: try await artifactService.detail(name: name, baseURL: baseURL)
      )
    }
  }

  func save(_ draft: ArtifactDraft) async -> Bool {
    lastWriteWasArchiveSuccess = false
    guard draft.isValid, isUnique(draft) else {
      writeState = .failed(L10n.tr("名称只能包含字母、数字、点、下划线和连字符，且来源不能留空"))
      return false
    }
    writeState = .submitting
    guard let baseURL, let artifactService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      let result =
        draft.originalName == nil
        ? try await artifactService.create(draft, baseURL: baseURL)
        : try await artifactService.update(draft, baseURL: baseURL)
      replace(originalName: draft.originalName, with: result)
      writeState = .succeeded(L10n.tr("Artifact 已保存"))
      updateEmptyState()
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  func toggleSync(for artifact: Artifact, enabled: Bool) async {
    let previous = artifact.sync
    if let index = artifacts.firstIndex(where: { $0.name == artifact.name }) {
      artifacts[index].sync = enabled
    }
    var draft = ArtifactDraft(artifact: artifact)
    draft.sync = enabled
    let saved = await save(draft)
    if !saved, let index = artifacts.firstIndex(where: { $0.name == artifact.name }) {
      artifacts[index].sync = previous
    }
  }

  @discardableResult
  func delete(name: String, mode: DeleteMode) async -> ArchivedUndoToken? {
    lastWriteWasArchiveSuccess = false
    writeState = .submitting
    guard let baseURL, let artifactService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      let result = try await artifactService.delete(
        name: name,
        mode: mode,
        baseURL: baseURL
      )
      withAnimation(.snappy(duration: 0.22)) {
        artifacts.removeAll { $0.name == name }
      }
      updateEmptyState()
      let nextState = remoteDeleteState(result.remote, mode: mode)
      if mode == .archive, case .succeeded = nextState {
        lastWriteWasArchiveSuccess = true
      }
      writeState = nextState
      guard mode == .archive else { return nil }
      var latestArchiveID: String?
      if let archiveService, let entries = try? await archiveService.list(baseURL: baseURL) {
        latestArchiveID =
          entries
          .filter { $0.itemType == .artifact && $0.name == name }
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
    artifacts.move(fromOffsets: offsets, toOffset: destination)
    guard let baseURL, let artifactService else { return }
    do {
      artifacts = try await artifactService.sort(
        names: artifacts.map(\.name),
        baseURL: baseURL
      )
    } catch {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(L10n.tr("Artifact 排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  func syncOne(name: String) async {
    syncState = .running(name: name, completed: 0, total: 1)
    guard let baseURL, let artifactService else {
      syncState = .finished(
        .from(error: SubscriptionStoreError.missingConnection, total: 1)
      )
      return
    }
    do {
      let result = try await artifactService.syncOne(name: name, baseURL: baseURL)
      replace(originalName: name, with: result)
      syncState = .finished(.completed(total: 1))
    } catch {
      syncState = .finished(.from(error: error, total: 1))
    }
  }

  func syncAll() async {
    let total = artifacts.filter {
      $0.sync == true && !($0.source ?? "").isEmpty
    }.count
    syncState = .running(name: nil, completed: 0, total: total)
    guard let baseURL, let artifactService else {
      syncState = .finished(
        .from(error: SubscriptionStoreError.missingConnection, total: total)
      )
      return
    }
    do {
      try await artifactService.syncAll(baseURL: baseURL)
      syncState = .running(name: nil, completed: total, total: total)
      await load(force: true)
      syncState = .finished(.completed(total: total))
    } catch {
      let summary = ArtifactSyncSummary.from(error: error, total: total)
      await load(force: true)
      syncState = .finished(summary)
    }
  }

  func restore() async {
    lastWriteWasArchiveSuccess = false
    writeState = .submitting
    guard let baseURL, let artifactService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    do {
      try await artifactService.restore(baseURL: baseURL)
      await load(force: true)
      writeState = .succeeded(L10n.tr("已从 Gist 恢复 Artifact"))
    } catch {
      writeState = .failed(error.localizedDescription)
    }
  }

  func clearWriteState() {
    lastWriteWasArchiveSuccess = false
    writeState = .ready
  }

  func reportSuccess(_ message: String) {
    lastWriteWasArchiveSuccess = false
    writeState = .succeeded(message)
  }

  func clearSyncState() {
    syncState = .idle
  }

  private var isFailed: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private func isUnique(_ draft: ArtifactDraft) -> Bool {
    draft.originalName == draft.normalizedName
      || !artifacts.contains { $0.name == draft.normalizedName }
  }

  private func replace(originalName: String?, with value: Artifact) {
    if let index = artifacts.firstIndex(where: { $0.name == originalName }) {
      artifacts[index] = value
    } else {
      artifacts.append(value)
    }
  }

  private func updateEmptyState() {
    loadState = artifacts.isEmpty ? .empty : .loaded
  }

  private func remoteDeleteState(
    _ remote: ArtifactRemoteDeletion,
    mode: DeleteMode
  ) -> WriteState {
    let localMessage = mode == .archive ? L10n.tr("已移到归档") : L10n.tr("已永久删除")
    switch remote.status {
    case .failed:
      return .failed(
        L10n.tr(
          "%@，但远程文件清理失败：%@",
          localMessage,
          remote.message ?? L10n.tr("请检查后端日志")
        )
      )
    case .placeholderRetained:
      return .succeeded(L10n.tr("%@，Gist 已保留占位文件", localMessage))
    case .deleted:
      return .succeeded(L10n.tr("%@，远程文件已清理", localMessage))
    case .notAttempted:
      return .succeeded(L10n.tr("%@，无需清理远程文件", localMessage))
    case .unknown(let status):
      return .succeeded(L10n.tr("%@，远程状态：%@", localMessage, status))
    }
  }
}
