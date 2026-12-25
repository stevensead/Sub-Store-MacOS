import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class SharesStore {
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
    case untagged
    case tag(String)
  }

  struct ArchivedUndoToken: Equatable, Sendable {
    let displayTitle: String
    let name: String
    let archiveID: String?
  }

  private(set) var loadState: LoadState = .idle
  private(set) var writeState: WriteState = .ready
  private(set) var lastWriteWasArchiveSuccess = false
  private(set) var shares: [ShareRecord] = [] {
    didSet { dataRevision &+= 1 }
  }
  private(set) var subscriptions: [Subscription] = []
  private(set) var collections: [Collection] = []
  private(set) var files: [FileDefinition] = []
  private(set) var loadedContextID: String?
  private(set) var needsReload = false
  var searchText = ""
  var listFilter: ListFilter = .all
  var selectedIDs = Set<String>()
  var isSelectionMode = false

  var selectedTag: String? {
    get {
      if case .tag(let tag) = listFilter { return tag }
      return nil
    }
    set {
      listFilter = newValue.map(ListFilter.tag) ?? .all
    }
  }

  @ObservationIgnored private var shareService: ShareService?
  @ObservationIgnored private var subscriptionService: SubscriptionService?
  @ObservationIgnored private var collectionService: CollectionService?
  @ObservationIgnored private var fileService: FileService?
  @ObservationIgnored private var archiveService: ArchiveService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var shareBaseURL: URL?
  @ObservationIgnored private var currentContextID: String?
  @ObservationIgnored private var dataRevision: UInt64 = 0
  @ObservationIgnored private var cachedFilteredKey: (UInt64, ListFilter, String)?
  @ObservationIgnored private var cachedFilteredShares: [ShareRecord] = []
  @ObservationIgnored private var cachedTagsRevision: UInt64 = .max
  @ObservationIgnored private var cachedTags: [String] = []

  var filteredShares: [ShareRecord] {
    let sourceShares = shares
    let filter = listFilter
    let query = searchText
    if let cached = cachedFilteredKey,
      cached.0 == dataRevision,
      cached.1 == filter,
      cached.2 == query
    {
      return cachedFilteredShares
    }
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let result: [ShareRecord]
    if filter == .all && keyword.isEmpty {
      result = sourceShares
    } else {
      result = sourceShares.filter { share in
        let matchesTag: Bool
        switch filter {
        case .all:
          matchesTag = true
        case .untagged:
          matchesTag = (share.tag ?? []).isEmpty
        case .tag(let tag):
          matchesTag = (share.tag ?? []).contains(tag)
        }
        guard matchesTag else { return false }
        guard !keyword.isEmpty else { return true }
        return share.name.localizedCaseInsensitiveContains(keyword)
          || share.displayTitle.localizedCaseInsensitiveContains(keyword)
          || (share.remark?.localizedCaseInsensitiveContains(keyword) == true)
          || (share.token?.localizedCaseInsensitiveContains(keyword) == true)
      }
    }
    cachedFilteredKey = (dataRevision, filter, query)
    cachedFilteredShares = result
    return result
  }

  var tags: [String] {
    let sourceShares = shares
    if cachedTagsRevision != dataRevision {
      cachedTagsRevision = dataRevision
      cachedTags = orderedUniqueTags(sourceShares.map { $0.tag ?? [] })
    }
    return cachedTags
  }

  /// 按全局 `tagOrder` 排序当前分享标签。
  func tags(orderedBy tagOrder: [String]) -> [String] {
    sortTagsByGlobalOrder(tags, tagOrder: tagOrder)
  }

  /// 全局标签变更后立即同步内存中的分享标签与当前 `listFilter`。
  func applyTagMutationLocally(_ mutation: TagMutation) {
    var updated = shares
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
      shares = updated
    }

    if case .tag(let currentFilterTag) = listFilter {
      let event = TagMutationEvent(mutation: mutation, modules: [.share])
      if let resolved = ResourceTags.resolveFilteredTag(
        currentFilterTag,
        module: .share,
        event: event
      ) {
        listFilter = .tag(resolved)
      } else {
        listFilter = .all
      }
    }
  }

  /// 静默刷新分享列表并返回是否成功（失败时不覆盖本地内存状态）。
  func reloadQuietly() async -> Bool {
    guard
      let baseURL,
      let shareService,
      let subscriptionService,
      let collectionService,
      let fileService
    else {
      return false
    }
    do {
      async let fetchedShares = shareService.list(baseURL: baseURL)
      async let fetchedSubs = subscriptionService.list(baseURL: baseURL)
      async let fetchedCols = collectionService.list(baseURL: baseURL)
      async let fetchedFiles = fileService.summaries(baseURL: baseURL)
      shares = try await fetchedShares
      subscriptions = (try? await fetchedSubs) ?? subscriptions
      collections = (try? await fetchedCols) ?? collections
      files = (try? await fetchedFiles) ?? files
      loadedContextID = currentContextID
      needsReload = false
      loadState = shares.isEmpty ? .empty : .loaded
      return true
    } catch {
      return false
    }
  }

  var hasUntaggedShares: Bool {
    shares.contains { ($0.tag ?? []).isEmpty }
  }

  var expiredCount: Int {
    filteredShares.filter(\.isExpired).count
  }

  var isFiltering: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listFilter != .all
  }

  func clearFilters() {
    searchText = ""
    listFilter = .all
  }

  var selectedCount: Int { selectedIDs.count }

  func configure(
    client: any APIClient,
    baseURL: URL?,
    shareBaseURL: URL? = nil
  ) {
    shares = []
    subscriptions = []
    collections = []
    files = []
    selectedIDs = []
    isSelectionMode = false
    loadState = .idle
    writeState = .ready
    lastWriteWasArchiveSuccess = false
    loadedContextID = nil
    currentContextID = nil
    needsReload = false
    self.baseURL = baseURL
    self.shareBaseURL = shareBaseURL
    shareService = ShareService(client: client)
    subscriptionService = SubscriptionService(client: client)
    collectionService = CollectionService(client: client)
    fileService = FileService(client: client)
    archiveService = ArchiveService(client: client)
  }

  func bindContext(
    _ contextID: String,
    client: any APIClient,
    baseURL: URL?,
    shareBaseURL: URL? = nil
  ) {
    if currentContextID == contextID {
      self.baseURL = baseURL
      self.shareBaseURL = shareBaseURL
      shareService = ShareService(client: client)
      subscriptionService = SubscriptionService(client: client)
      collectionService = CollectionService(client: client)
      fileService = FileService(client: client)
      archiveService = ArchiveService(client: client)
      return
    }
    configure(client: client, baseURL: baseURL, shareBaseURL: shareBaseURL)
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
      let shareService,
      let subscriptionService,
      let collectionService,
      let fileService
    else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    if !silent && !hadLoadedBefore && shares.isEmpty {
      loadState = .loading
    } else if hadLoadedBefore {
      loadState = .refreshing
    }
    do {
      async let shares = shareService.list(baseURL: baseURL)
      async let subscriptions = subscriptionService.list(baseURL: baseURL)
      async let collections = collectionService.list(baseURL: baseURL)
      async let files = fileService.summaries(baseURL: baseURL)
      self.shares = try await shares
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

  func draft(for route: SharesRoute) throws -> ShareDraft {
    switch route {
    case .create:
      var draft = ShareDraft()
      draft.sourceName = sourceNames(for: draft.type).first ?? ""
      return draft
    case .createSource(let type, let name):
      var draft = ShareDraft()
      draft.type = type
      draft.sourceName = name
      return draft
    case .edit(let type, let name, let token):
      guard
        let share = shares.first(where: {
          $0.type == type && $0.name == name && $0.token == token
        })
      else {
        throw SharesStoreError.missingResource
      }
      return ShareDraft(share: share)
    }
  }

  func save(_ draft: ShareDraft) async -> URL? {
    lastWriteWasArchiveSuccess = false
    guard draft.isValid, isTokenUnique(draft) else {
      writeState = .failed(L10n.tr("来源、失效方式或 Token 无效，或 Token 已被使用"))
      return nil
    }
    writeState = .submitting
    guard let baseURL, let shareService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }

    var deletedOriginal = false
    do {
      if let originalToken = draft.originalToken,
        let originalType = draft.originalType,
        let originalName = draft.originalName
      {
        try await shareService.delete(
          token: originalToken,
          type: originalType,
          name: originalName,
          mode: nil,
          baseURL: baseURL
        )
        deletedOriginal = true
      }
      let result = try await shareService.create(draft, baseURL: baseURL)
      await load(force: true)
      let url = makePublicURL(
        type: draft.type,
        name: draft.normalizedSourceName,
        token: result.token
      )
      writeState = .succeeded(L10n.tr("分享已保存并复制链接"))
      return url
    } catch {
      writeState = .failed(
        deletedOriginal
          ? L10n.tr("旧分享已删除，但新分享创建失败，请保留当前页面并重试：%@", error.localizedDescription)
          : error.localizedDescription
      )
      return nil
    }
  }

  @discardableResult
  func delete(_ share: ShareRecord, mode: DeleteMode) async -> ArchivedUndoToken? {
    lastWriteWasArchiveSuccess = false
    guard let token = share.token else {
      writeState = .failed(L10n.tr("分享缺少 Token，无法删除"))
      return nil
    }
    writeState = .submitting
    guard let baseURL, let shareService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      try await shareService.delete(
        token: token,
        type: share.type,
        name: share.name,
        mode: mode,
        baseURL: baseURL
      )
      withAnimation(.snappy(duration: 0.22)) {
        shares.removeAll { $0.id == share.id }
      }
      selectedIDs.remove(share.id)
      updateEmptyState()
      lastWriteWasArchiveSuccess = (mode == .archive)
      writeState = .succeeded(mode == .archive ? L10n.tr("已移到归档") : L10n.tr("已永久删除"))
      guard mode == .archive else { return nil }
      var latestArchiveID: String?
      if let archiveService, let entries = try? await archiveService.list(baseURL: baseURL) {
        latestArchiveID =
          entries
          .filter { $0.itemType == .share && $0.name == share.name }
          .sorted { ($0.archivedAt ?? 0) > ($1.archivedAt ?? 0) }
          .first?.id
      }
      return ArchivedUndoToken(
        displayTitle: share.displayTitle,
        name: share.name,
        archiveID: latestArchiveID
      )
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
      writeState = .succeeded(L10n.tr("已恢复「%@」", token.displayTitle))
      return true
    } catch {
      writeState = .failed(L10n.tr("恢复归档失败：%@", error.localizedDescription))
      return false
    }
  }

  func deleteSelected(mode: DeleteMode) async {
    let selected = shares.filter { selectedIDs.contains($0.id) }
    guard !selected.isEmpty else { return }
    var succeeded = 0
    for share in selected {
      let previousCount = shares.count
      await delete(share, mode: mode)
      if shares.count < previousCount { succeeded += 1 }
    }
    selectedIDs.removeAll()
    isSelectionMode = false
    lastWriteWasArchiveSuccess = false
    writeState =
      succeeded == selected.count
      ? .succeeded(L10n.tr("已处理 %lld 项分享", succeeded))
      : .failed(L10n.tr("批量处理完成：成功 %lld 项，失败 %lld 项", succeeded, selected.count - succeeded))
  }

  func move(
    type: ShareResourceType,
    from offsets: IndexSet,
    to destination: Int
  ) async {
    guard !isFiltering else { return }
    var group = shares.filter { $0.type == type }
    group.move(fromOffsets: offsets, toOffset: destination)
    var iterator = group.makeIterator()
    for index in shares.indices where shares[index].type == type {
      if let next = iterator.next() { shares[index] = next }
    }
    guard let baseURL, let shareService else { return }
    do {
      shares = try await shareService.sort(ids: shares.map(\.id), baseURL: baseURL)
    } catch {
      lastWriteWasArchiveSuccess = false
      writeState = .failed(L10n.tr("分享排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  func toggleSelection(_ share: ShareRecord) {
    if selectedIDs.contains(share.id) {
      selectedIDs.remove(share.id)
    } else {
      selectedIDs.insert(share.id)
    }
  }

  func toggleSelectAll() {
    let visibleIDs = Set(filteredShares.map(\.id))
    if visibleIDs.isSubset(of: selectedIDs) {
      selectedIDs.subtract(visibleIDs)
    } else {
      selectedIDs.formUnion(visibleIDs)
    }
  }

  func selectExpired() {
    selectedIDs.formUnion(filteredShares.filter(\.isExpired).map(\.id))
  }

  func exitSelectionMode() {
    selectedIDs.removeAll()
    isSelectionMode = false
  }

  func sourceNames(for type: ShareResourceType) -> [String] {
    switch type {
    case .subscription: subscriptions.map(\.name)
    case .collection: collections.map(\.name)
    case .file: files.map(\.name)
    case .unknown: []
    }
  }

  func sourceDisplayName(for type: ShareResourceType, name: String) -> String {
    switch type {
    case .subscription:
      subscriptions.first { $0.name == name }?.displayName ?? name
    case .collection:
      collections.first { $0.name == name }?.displayName ?? name
    case .file:
      files.first { $0.name == name }?.displayName ?? name
    case .unknown:
      name
    }
  }

  func publicURL(for share: ShareRecord) -> URL? {
    exportURL(for: share, target: .universal, options: .init())
  }

  /// 生成优先基于 `shareBaseURL` 的 14 客户端分享导出链接。
  func exportURL(
    for share: ShareRecord,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init()
  ) -> URL? {
    guard let baseURL = publicBaseURL else { return nil }
    return share.publicURL(baseURL: baseURL, target: target, options: options)
  }

  /// 编辑器实时预览分享链接（若未填写自定义 Token 且非编辑态则返回 nil）。
  func previewPublicURL(for draft: ShareDraft) -> URL? {
    guard !draft.normalizedSourceName.isEmpty, let baseURL = publicBaseURL else { return nil }
    let resolvedToken =
      draft.normalizedToken.isEmpty ? (draft.originalToken ?? "") : draft.normalizedToken
    guard !resolvedToken.isEmpty else { return nil }
    return ShareRecord(
      type: draft.type,
      name: draft.normalizedSourceName,
      token: resolvedToken
    ).publicURL(baseURL: baseURL)
  }

  func isTokenDuplicate(_ draft: ShareDraft) -> Bool {
    !isTokenUnique(draft)
  }

  func clearWriteState() {
    lastWriteWasArchiveSuccess = false
    writeState = .ready
  }

  func reportSuccess(_ message: String) {
    lastWriteWasArchiveSuccess = false
    writeState = .succeeded(message)
  }

  private var isFailed: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private var publicBaseURL: URL? {
    shareBaseURL ?? baseURL
  }

  private func makePublicURL(
    type: ShareResourceType,
    name: String,
    token: String
  ) -> URL? {
    guard let baseURL = publicBaseURL else { return nil }
    return ShareRecord(type: type, name: name, token: token).publicURL(baseURL: baseURL)
  }

  private func isTokenUnique(_ draft: ShareDraft) -> Bool {
    guard !draft.normalizedToken.isEmpty else { return true }
    return !shares.contains {
      $0.token == draft.normalizedToken && $0.token != draft.originalToken
    }
  }

  private func updateEmptyState() {
    loadState = shares.isEmpty ? .empty : .loaded
  }
}

enum SharesStoreError: LocalizedError {
  case missingResource

  var errorDescription: String? {
    switch self {
    case .missingResource:
      L10n.tr("分享不存在或已被删除")
    }
  }
}
