import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class SubscriptionsStore {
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

  /// 列表筛选维度：全部 / 远程 / 本地 / 未分组 / 指定标签。
  enum ListFilter: Hashable, Sendable {
    case all
    case remote
    case local
    case untagged
    case tag(String)
  }

  /// 软删除进归档回收站后的撤销凭据（用于 4 秒内一键恢复）。
  struct ArchivedUndoToken: Equatable, Sendable {
    let kind: SubscriptionResourceKind
    let name: String
  }

  private(set) var loadState: LoadState = .idle
  private(set) var writeState: WriteState = .ready
  private(set) var subscriptions: [Subscription] = [] {
    didSet { dataRevision &+= 1 }
  }
  private(set) var collections: [Collection] = [] {
    didSet { dataRevision &+= 1 }
  }
  /// 当前正在拉取即时预览的条目键（如 `"sub:机场A"` / `"col:日常"`），用于行尾菊花与防重复点击。
  private(set) var previewingKey: String?
  /// 当前内存缓存归属的连接上下文标识。
  private(set) var loadedContextID: String?
  /// 收到跨 Tab 变更信号时标脏，下次回到订阅页自动静默刷新。
  private(set) var needsReload = false

  /// 单条订阅流量缓存：按 Key 细粒度隔离观察，单条流量更新仅重绘对应单行，彻底杜绝列表抖动。
  @ObservationIgnored let flowStates = ObservedByKey<String, FlowState>()

  var searchText = ""
  var listFilter: ListFilter = .all

  /// 向后兼容旧标签筛选接口。
  var selectedTag: String? {
    get {
      if case .tag(let value) = listFilter { return value }
      return nil
    }
    set {
      listFilter = newValue.map(ListFilter.tag) ?? .all
    }
  }

  @ObservationIgnored private var subscriptionService: SubscriptionService?
  @ObservationIgnored private var collectionService: CollectionService?
  @ObservationIgnored private var archiveService: ArchiveService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var flowTask: Task<Void, Never>?
  @ObservationIgnored private var currentContextID: String?
  @ObservationIgnored private var flowFetchedAt: [String: Date] = [:]
  @ObservationIgnored private var inFlightFlowKeys = Set<String>()
  @ObservationIgnored private var pendingFlowQueue: [String] = []
  @ObservationIgnored private var nowProvider: () -> Date
  @ObservationIgnored private var dataRevision: UInt64 = 0
  @ObservationIgnored private var cachedMetadataRevision: UInt64 = .max
  @ObservationIgnored private var cachedTags: [String] = []
  @ObservationIgnored private var cachedHasRemote = false
  @ObservationIgnored private var cachedHasLocal = false
  @ObservationIgnored private var cachedHasUntagged = false
  @ObservationIgnored private var cachedFilteredSubsKey: (UInt64, ListFilter, String)?
  @ObservationIgnored private var cachedFilteredSubs: [Subscription] = []
  @ObservationIgnored private var cachedFilteredColsKey: (UInt64, ListFilter, String)?
  @ObservationIgnored private var cachedFilteredCols: [Collection] = []

  /// 内存流量缓存有效期（10 分钟）。
  static let flowCacheTTL: TimeInterval = 10 * 60
  private static let maxConcurrentFlowRequests = 5
  private static let initialFlowPrefetchLimit = 12

  init(nowProvider: @escaping () -> Date = Date.init) {
    self.nowProvider = nowProvider
  }

  private func ensureMetadataCache() {
    let subs = subscriptions
    let cols = collections
    guard cachedMetadataRevision != dataRevision else { return }
    cachedMetadataRevision = dataRevision
    cachedTags = orderedUniqueTags(
      subs.map { $0.tag ?? [] } + cols.map { $0.tag ?? [] }
    )
    cachedHasRemote = subs.contains { $0.source == .remote }
    cachedHasLocal = subs.contains { $0.source == .local }
    cachedHasUntagged =
      subs.contains { ($0.tag ?? []).isEmpty }
      || cols.contains { ($0.tag ?? []).isEmpty }
  }

  var tags: [String] {
    ensureMetadataCache()
    return cachedTags
  }

  /// 按全局 `tagOrder` 排序当前订阅与组合订阅标签。
  func tags(orderedBy tagOrder: [String]) -> [String] {
    sortTagsByGlobalOrder(tags, tagOrder: tagOrder)
  }

  /// 在全局标签变更后立即更新本地内存中的 `tag`、`subscriptionTags` 与当前 `listFilter`，
  /// 即使后续刷新失败也不回滚已保存结果。
  func applyTagMutationLocally(_ mutation: TagMutation) {
    var updatedSubs = subscriptions
    var subsChanged = false
    for index in updatedSubs.indices {
      guard let currentTags = updatedSubs[index].tag, !currentTags.isEmpty else { continue }
      let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
      if nextTags != currentTags {
        updatedSubs[index].tag = nextTags
        subsChanged = true
      }
    }
    if subsChanged {
      subscriptions = updatedSubs
    }

    var updatedCols = collections
    var colsChanged = false
    for index in updatedCols.indices {
      if let currentTags = updatedCols[index].tag, !currentTags.isEmpty {
        let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
        if nextTags != currentTags {
          updatedCols[index].tag = nextTags
          colsChanged = true
        }
      }
      if let currentSubTags = updatedCols[index].subscriptionTags, !currentSubTags.isEmpty {
        let nextSubTags = ResourceTags.transform(currentSubTags, mutation: mutation)
        if nextSubTags != currentSubTags {
          updatedCols[index].subscriptionTags = nextSubTags
          colsChanged = true
        }
      }
    }
    if colsChanged {
      collections = updatedCols
    }

    if case .tag(let currentFilterTag) = listFilter {
      let event = TagMutationEvent(mutation: mutation, modules: [.subCol])
      if let resolved = ResourceTags.resolveFilteredTag(
        currentFilterTag,
        module: .subCol,
        event: event
      ) {
        listFilter = .tag(resolved)
      } else {
        listFilter = .all
      }
    }
  }

  /// 静默刷新列表数据并返回是否成功（失败时不覆盖本地已更新内存状态）。
  func reloadQuietly() async -> Bool {
    guard let baseURL, let subscriptionService, let collectionService else { return false }
    do {
      async let fetchedSubs = subscriptionService.list(baseURL: baseURL)
      async let fetchedCols = collectionService.list(baseURL: baseURL)
      subscriptions = try await fetchedSubs
      collections = try await fetchedCols
      loadedContextID = currentContextID
      needsReload = false
      loadState = (subscriptions.isEmpty && collections.isEmpty) ? .empty : .loaded
      return true
    } catch {
      return false
    }
  }

  var hasRemoteSubscriptions: Bool {
    ensureMetadataCache()
    return cachedHasRemote
  }

  var hasLocalSubscriptions: Bool {
    ensureMetadataCache()
    return cachedHasLocal
  }

  var hasUntaggedItems: Bool {
    ensureMetadataCache()
    return cachedHasUntagged
  }

  var filteredSubscriptions: [Subscription] {
    let subs = subscriptions
    let filter = listFilter
    let query = searchText
    if let cached = cachedFilteredSubsKey,
      cached.0 == dataRevision,
      cached.1 == filter,
      cached.2 == query
    {
      return cachedFilteredSubs
    }
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let result: [Subscription]
    if filter == .all && keyword.isEmpty {
      result = subs
    } else {
      result = subs.filter { subscription in
        let matchesFilter: Bool =
          switch filter {
          case .all:
            true
          case .remote:
            subscription.source == .remote
          case .local:
            subscription.source == .local
          case .untagged:
            (subscription.tag ?? []).isEmpty
          case .tag(let tag):
            (subscription.tag ?? []).contains(tag)
          }
        guard matchesFilter else { return false }
        guard !keyword.isEmpty else { return true }
        return matchesSearch(
          keyword: keyword,
          name: subscription.displayName ?? subscription.name,
          rawName: subscription.name,
          remark: subscription.remark,
          tags: subscription.tag ?? []
        )
      }
    }
    cachedFilteredSubsKey = (dataRevision, filter, query)
    cachedFilteredSubs = result
    return result
  }

  var filteredCollections: [Collection] {
    let cols = collections
    let filter = listFilter
    let query = searchText
    if let cached = cachedFilteredColsKey,
      cached.0 == dataRevision,
      cached.1 == filter,
      cached.2 == query
    {
      return cachedFilteredCols
    }
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let result: [Collection]
    if filter == .all && keyword.isEmpty {
      result = cols
    } else if filter == .remote || filter == .local {
      result = []
    } else {
      result = cols.filter { collection in
        let matchesFilter: Bool =
          switch filter {
          case .all:
            true
          case .remote, .local:
            false
          case .untagged:
            (collection.tag ?? []).isEmpty
          case .tag(let tag):
            (collection.tag ?? []).contains(tag)
          }
        guard matchesFilter else { return false }
        guard !keyword.isEmpty else { return true }
        return matchesSearch(
          keyword: keyword,
          name: collection.displayName ?? collection.name,
          rawName: collection.name,
          remark: collection.remark,
          tags: collection.tag ?? []
        )
      }
    }
    cachedFilteredColsKey = (dataRevision, filter, query)
    cachedFilteredCols = result
    return result
  }

  var isFiltering: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listFilter != .all
  }

  func clearFilters() {
    searchText = ""
    listFilter = .all
  }

  static func previewKey(kind: SubscriptionResourceKind, name: String) -> String {
    switch kind {
    case .subscription: "sub:\(name)"
    case .collection: "col:\(name)"
    }
  }

  /// 生成不与现有资源冲突的克隆副本名称（`名称 副本` -> `名称 副本 2` -> `名称 副本 3`）。
  nonisolated static func uniqueCloneName(
    for baseName: String,
    existingNames: Set<String>
  ) -> String {
    let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
    let stem = trimmed.isEmpty ? L10n.tr("订阅") : trimmed
    let firstCandidate = L10n.tr("%@ 副本", stem)
    if !existingNames.contains(firstCandidate) {
      return firstCandidate
    }
    var index = 2
    while existingNames.contains(L10n.tr("%@ 副本 %lld", stem, index)) {
      index += 1
    }
    return L10n.tr("%@ 副本 %lld", stem, index)
  }

  func configure(client: any APIClient, baseURL: URL?) {
    flowTask?.cancel()
    flowTask = nil
    subscriptions = []
    collections = []
    flowStates.removeAll(keepingSlots: true)
    flowFetchedAt.removeAll()
    inFlightFlowKeys.removeAll()
    pendingFlowQueue.removeAll()
    previewingKey = nil
    loadState = .idle
    writeState = .ready
    loadedContextID = nil
    currentContextID = nil
    needsReload = false
    self.baseURL = baseURL
    subscriptionService = SubscriptionService(client: client)
    collectionService = CollectionService(client: client)
    archiveService = ArchiveService(client: client)
  }

  /// 绑定当前连接上下文：
  /// - 同上下文保留现有内存列表与流量缓存，仅更新服务引用；
  /// - 切换后端上下文时先清空旧后端缓存与流量，等待拉取新后端。
  func bindContext(
    _ contextID: String,
    client: any APIClient,
    baseURL: URL?
  ) {
    if currentContextID == contextID {
      self.baseURL = baseURL
      subscriptionService = SubscriptionService(client: client)
      collectionService = CollectionService(client: client)
      archiveService = ArchiveService(client: client)
      return
    }
    configure(client: client, baseURL: baseURL)
    currentContextID = contextID
  }

  /// 标记列表数据已过期，下次回到该 Tab 时静默刷新而不闪白屏。
  func markNeedsReload() {
    needsReload = true
  }

  /// Cache-First 加载入口：同后端且未标脏时 0 请求秒开；标脏时静默刷新且保留未过期流量缓存。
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
    guard force || loadState == .idle || isFailure else { return }
    let hadLoadedBefore = loadState == .loaded || loadState == .empty || loadState == .refreshing
    guard let baseURL, let subscriptionService, let collectionService else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }

    if !silent && !hadLoadedBefore && subscriptions.isEmpty && collections.isEmpty {
      loadState = .loading
    } else if hadLoadedBefore {
      loadState = .refreshing
    }
    do {
      async let loadedSubscriptions = subscriptionService.list(baseURL: baseURL)
      async let loadedCollections = collectionService.list(baseURL: baseURL)
      let (subscriptions, collections) = try await (
        loadedSubscriptions,
        loadedCollections
      )
      self.subscriptions = subscriptions
      self.collections = collections
      loadedContextID = currentContextID
      needsReload = false
      loadState = subscriptions.isEmpty && collections.isEmpty ? .empty : .loaded
      pruneStaleFlowEntries()
      prefetchVisibleFlows(forceRefreshExpiredOnly: silent || hadLoadedBefore)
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

  func detailDraft(for route: SubscriptionsRoute) async throws -> SubscriptionDraft {
    switch route {
    case .create(let kind):
      return SubscriptionDraft(kind: kind)
    case .editSubscription(let name):
      guard let baseURL, let subscriptionService else {
        throw SubscriptionStoreError.missingConnection
      }
      return SubscriptionDraft(
        subscription: try await subscriptionService.detail(name: name, baseURL: baseURL)
      )
    case .editCollection(let name):
      guard let baseURL, let collectionService else {
        throw SubscriptionStoreError.missingConnection
      }
      return SubscriptionDraft(
        collection: try await collectionService.detail(name: name, baseURL: baseURL)
      )
    }
  }

  func save(_ draft: SubscriptionDraft) async -> Bool {
    guard let issue = validationIssue(for: draft) else {
      return await persist(draft)
    }
    writeState = .failed(issue.message)
    return false
  }

  func validationIssue(for draft: SubscriptionDraft) -> SubscriptionDraftValidationIssue? {
    if let issue = draft.validationIssue {
      return issue
    }
    let names = Set(subscriptions.map(\.name) + collections.map(\.name))
    if draft.originalName != draft.normalizedName, names.contains(draft.normalizedName) {
      return .duplicateName
    }
    return nil
  }

  /// 按类型与名称一键克隆单条订阅或组合订阅并自动防重名编号。
  @discardableResult
  func clone(kind: SubscriptionResourceKind, name: String) async -> Bool {
    switch kind {
    case .subscription:
      guard let subscription = subscriptions.first(where: { $0.name == name }) else {
        return false
      }
      return await cloneSubscription(subscription) != nil
    case .collection:
      guard let collection = collections.first(where: { $0.name == name }) else {
        return false
      }
      return await cloneCollection(collection) != nil
    }
  }

  /// 一键克隆单条订阅并自动防重名编号。
  @discardableResult
  func cloneSubscription(_ subscription: Subscription) async -> Subscription? {
    var draft = SubscriptionDraft(subscription: subscription)
    let existingNames = Set(subscriptions.map(\.name) + collections.map(\.name))
    let cloneName = Self.uniqueCloneName(for: subscription.name, existingNames: existingNames)
    draft.originalName = nil
    draft.name = cloneName
    if let display = subscription.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
      !display.isEmpty
    {
      draft.displayName = L10n.tr("%@ 副本", display)
    }
    guard await persist(draft, successMessage: L10n.tr("已克隆订阅「%@」", cloneName)) else {
      return nil
    }
    return subscriptions.first { $0.name == cloneName }
  }

  /// 一键克隆组合订阅并自动防重名编号。
  @discardableResult
  func cloneCollection(_ collection: Collection) async -> Collection? {
    var draft = SubscriptionDraft(collection: collection)
    let existingNames = Set(subscriptions.map(\.name) + collections.map(\.name))
    let cloneName = Self.uniqueCloneName(for: collection.name, existingNames: existingNames)
    draft.originalName = nil
    draft.name = cloneName
    if let display = collection.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
      !display.isEmpty
    {
      draft.displayName = L10n.tr("%@ 副本", display)
    }
    guard await persist(draft, successMessage: L10n.tr("已克隆组合「%@」", cloneName)) else {
      return nil
    }
    return collections.first { $0.name == cloneName }
  }

  @discardableResult
  func delete(
    kind: SubscriptionResourceKind,
    name: String,
    mode: DeleteMode
  ) async -> ArchivedUndoToken? {
    writeState = .submitting

    guard let baseURL, let subscriptionService, let collectionService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      switch kind {
      case .subscription:
        try await subscriptionService.delete(name: name, mode: mode, baseURL: baseURL)
        withAnimation(.snappy(duration: 0.22)) {
          subscriptions.removeAll { $0.name == name }
        }
        flowStates.removeValue(forKey: name)
        flowFetchedAt.removeValue(forKey: name)
        pendingFlowQueue.removeAll { $0 == name }
      case .collection:
        try await collectionService.delete(name: name, mode: mode, baseURL: baseURL)
        withAnimation(.snappy(duration: 0.22)) {
          collections.removeAll { $0.name == name }
        }
      }
      updateEmptyState()
      writeState = .succeeded(mode == .archive ? L10n.tr("已移到归档") : L10n.tr("已永久删除"))
      guard mode == .archive else { return nil }
      return ArchivedUndoToken(kind: kind, name: name)
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  /// 撤销刚刚的归档操作：从归档回收站恢复对应单条/组合订阅。
  @discardableResult
  func restoreArchived(_ token: ArchivedUndoToken) async -> Bool {
    guard let baseURL, let archiveService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      let entries = try await archiveService.list(baseURL: baseURL)
      let expectedType: ArchiveItemType = token.kind == .subscription ? .subscription : .collection
      guard
        let matched =
          entries
          .filter({ $0.itemType == expectedType && $0.name == token.name })
          .sorted(by: { ($0.archivedAt ?? 0) > ($1.archivedAt ?? 0) })
          .first
      else {
        writeState = .failed(L10n.tr("未在归档中找到可恢复的条目"))
        return false
      }
      _ = try await archiveService.restore(id: matched.id, baseURL: baseURL)
      await load(force: true)
      writeState = .succeeded(L10n.tr("已恢复「%@」", token.name))
      return true
    } catch {
      writeState = .failed(L10n.tr("恢复失败：%@", error.localizedDescription))
      return false
    }
  }

  func moveSubscriptions(from offsets: IndexSet, to destination: Int) async {
    guard !isFiltering else { return }
    subscriptions.move(fromOffsets: offsets, toOffset: destination)
    guard let baseURL, let subscriptionService else { return }
    do {
      subscriptions = try await subscriptionService.sort(
        names: subscriptions.map(\.name),
        baseURL: baseURL
      )
    } catch {
      writeState = .failed(L10n.tr("订阅排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  func moveCollections(from offsets: IndexSet, to destination: Int) async {
    guard !isFiltering else { return }
    collections.move(fromOffsets: offsets, toOffset: destination)
    guard let baseURL, let collectionService else { return }
    do {
      collections = try await collectionService.sort(
        names: collections.map(\.name),
        baseURL: baseURL
      )
    } catch {
      writeState = .failed(L10n.tr("组合订阅排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  func export(
    kind: SubscriptionResourceKind,
    name: String,
    processed: Bool,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init()
  ) async -> URL? {
    guard let baseURL, let subscriptionService, let collectionService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return nil
    }
    do {
      let file: DownloadedFile
      switch (kind, processed) {
      case (.subscription, true):
        file = try await subscriptionService.download(
          name: name,
          target: target,
          options: options,
          baseURL: baseURL
        )
      case (.subscription, false):
        file = try await subscriptionService.exportDefinition(name: name, baseURL: baseURL)
      case (.collection, true):
        file = try await collectionService.download(
          name: name,
          target: target,
          options: options,
          baseURL: baseURL
        )
      case (.collection, false):
        file = try await collectionService.exportDefinition(name: name, baseURL: baseURL)
      }
      let filename =
        file.suggestedFilename
        ?? (processed ? "\(name).txt" : "\(name).json")
      let directory = FileManager.default.temporaryDirectory
        .appending(path: "SubStoreExports", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let url = directory.appending(path: filename, directoryHint: .notDirectory)
      try file.data.write(to: url, options: .atomic)
      return url
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  /// 拉取指定目标客户端的原始导出文本，用于 `SubscriptionExportSheet` 的原文预览。
  func fetchDownloadPreview(
    kind: SubscriptionResourceKind,
    name: String,
    target: ExportTarget,
    options: SubscriptionDownloadOptions
  ) async throws -> String {
    guard let baseURL, let subscriptionService, let collectionService else {
      throw SubscriptionStoreError.missingConnection
    }
    let file: DownloadedFile
    switch kind {
    case .subscription:
      file = try await subscriptionService.download(
        name: name,
        target: target,
        options: options,
        baseURL: baseURL
      )
    case .collection:
      file = try await collectionService.download(
        name: name,
        target: target,
        options: options,
        baseURL: baseURL
      )
    }
    if let text = String(data: file.data, encoding: .utf8) {
      return text
    }
    return file.data.base64EncodedString()
  }

  func importDefinitions(data: Data) async -> Int {
    let decoder = JSONDecoder()
    var drafts: [SubscriptionDraft] = []
    if let values = try? decoder.decode([Subscription].self, from: data) {
      drafts.append(contentsOf: values.map(SubscriptionDraft.init(subscription:)))
    } else if let value = try? decoder.decode(Subscription.self, from: data) {
      drafts.append(SubscriptionDraft(subscription: value))
    } else if let values = try? decoder.decode([Collection].self, from: data) {
      drafts.append(contentsOf: values.map(SubscriptionDraft.init(collection:)))
    } else if let value = try? decoder.decode(Collection.self, from: data) {
      drafts.append(SubscriptionDraft(collection: value))
    } else {
      writeState = .failed(L10n.tr("无法识别导入文件，请选择 Sub-Store JSON 定义"))
      return 0
    }

    var count = 0
    for var draft in drafts {
      draft.originalName = nil
      if await save(draft) {
        count += 1
      }
    }
    writeState =
      count == drafts.count
      ? .succeeded(L10n.tr("已导入 %lld 项", count))
      : .failed(L10n.tr("已导入 %lld/%lld 项", count, drafts.count))
    return count
  }

  func clearWriteState() {
    writeState = .ready
  }

  func reportSuccess(_ message: String) {
    writeState = .succeeded(message)
  }

  /// 构造指定目标客户端与附加参数的订阅下载链接。
  func downloadURL(
    kind: SubscriptionResourceKind,
    name: String,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init(),
    silentError: Bool = false
  ) -> URL? {
    guard let baseURL else {
      if !silentError {
        writeState = .failed(L10n.tr("尚未连接后端"))
      }
      return nil
    }
    return SubscriptionDownloadURLBuilder.downloadURL(
      baseURL: baseURL,
      kind: kind,
      name: name,
      target: target,
      options: options
    )
  }

  func refreshFlow(name: String) async {
    if flowStates[name] == nil {
      flowStates[name] = .loading
    }
    let state = await fetchFlowState(name: name)
    flowStates[name] = state
    if case .available = state {
      flowFetchedAt[name] = nowProvider()
    }
    writeState = .succeeded(L10n.tr("流量信息已刷新"))
  }

  func refreshAllFlows() {
    enqueueFlows(
      subscriptions.filter { $0.source == .remote }.map(\.name),
      force: true
    )
    writeState = .succeeded(L10n.tr("正在刷新全部流量信息"))
  }

  /// 检查某条订阅的流量缓存是否在 TTL 内依然有效。
  func isFlowCacheValid(for name: String) -> Bool {
    guard case .available = flowStates[name],
      let fetchedAt = flowFetchedAt[name]
    else {
      return false
    }
    return nowProvider().timeIntervalSince(fetchedAt) < Self.flowCacheTTL
  }

  /// 可视区域按需懒加载单条订阅流量（受 10 分钟 TTL 与最多 5 路并发保护）。
  func requestFlowIfNeeded(for name: String, force: Bool = false) {
    guard subscriptions.contains(where: { $0.name == name && $0.source == .remote }) else {
      return
    }
    guard force || !isFlowCacheValid(for: name) else { return }
    enqueueFlows([name], force: force)
  }

  /// 带加载态保护的列表快捷预览，防止重复点击并在对应行尾展示加载指示器。
  func beginPreview(kind: SubscriptionResourceKind, name: String) async throws
    -> SubscriptionPreviewResult
  {
    let key = Self.previewKey(kind: kind, name: name)
    guard previewingKey == nil else {
      throw CancellationError()
    }
    previewingKey = key
    defer {
      if previewingKey == key {
        previewingKey = nil
      }
    }
    return try await preview(kind: kind, name: name)
  }

  func preview(kind: SubscriptionResourceKind, name: String) async throws
    -> SubscriptionPreviewResult
  {
    let route: SubscriptionsRoute =
      kind == .subscription ? .editSubscription(name) : .editCollection(name)
    return try await preview(detailDraft(for: route))
  }

  func preview(_ draft: SubscriptionDraft) async throws -> SubscriptionPreviewResult {
    guard let baseURL, let subscriptionService, let collectionService else {
      throw SubscriptionStoreError.missingConnection
    }
    switch draft.kind {
    case .subscription:
      return try await subscriptionService.preview(draft, baseURL: baseURL)
    case .collection:
      return try await collectionService.preview(draft, baseURL: baseURL)
    }
  }

  func nodeInfo(_ node: JSONValue) async throws -> NodeInfoResult {
    guard let baseURL, let subscriptionService else {
      throw SubscriptionStoreError.missingConnection
    }
    return try await subscriptionService.nodeInfo(node, baseURL: baseURL)
  }

  func reportWriteError(_ error: Error) {
    writeState = .failed(error.localizedDescription)
  }

  private var isFailure: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private func persist(
    _ draft: SubscriptionDraft,
    successMessage: String = L10n.tr("保存成功")
  ) async -> Bool {
    guard validationIssue(for: draft) == nil else {
      writeState = .failed(L10n.tr("订阅数据校验失败"))
      return false
    }
    writeState = .submitting

    guard let baseURL, let subscriptionService, let collectionService else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }

    do {
      switch draft.kind {
      case .subscription:
        let result =
          draft.originalName == nil
          ? try await subscriptionService.create(draft, baseURL: baseURL)
          : try await subscriptionService.update(draft, baseURL: baseURL)
        replaceSubscription(originalName: draft.originalName, with: result)
        if result.source == .remote {
          loadFlow(for: result.name)
        }
      case .collection:
        let result =
          draft.originalName == nil
          ? try await collectionService.create(draft, baseURL: baseURL)
          : try await collectionService.update(draft, baseURL: baseURL)
        replaceCollection(originalName: draft.originalName, with: result)
      }
      loadState = .loaded
      writeState = .succeeded(successMessage)
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  private func matchesSearch(
    keyword: String,
    name: String,
    rawName: String,
    remark: String?,
    tags: [String]
  ) -> Bool {
    guard !keyword.isEmpty else { return true }
    return name.localizedCaseInsensitiveContains(keyword)
      || rawName.localizedCaseInsensitiveContains(keyword)
      || (remark?.localizedCaseInsensitiveContains(keyword) == true)
      || tags.contains { $0.localizedCaseInsensitiveContains(keyword) }
  }

  private func replaceSubscription(originalName: String?, with value: Subscription) {
    if let originalName, let index = subscriptions.firstIndex(where: { $0.name == originalName }) {
      subscriptions[index] = value
    } else {
      subscriptions.append(value)
    }
  }

  private func replaceCollection(originalName: String?, with value: Collection) {
    if let originalName, let index = collections.firstIndex(where: { $0.name == originalName }) {
      collections[index] = value
    } else {
      collections.append(value)
    }
  }

  private func updateEmptyState() {
    loadState = subscriptions.isEmpty && collections.isEmpty ? .empty : .loaded
  }

  /// 清理已删除订阅对应的旧流量缓存，但完整保留仍存在且未过期的流量。
  private func pruneStaleFlowEntries() {
    let validNames = Set(subscriptions.filter { $0.source == .remote }.map(\.name))
    let staleKeys = flowFetchedAt.keys.filter { !validNames.contains($0) }
    for key in staleKeys {
      flowFetchedAt.removeValue(forKey: key)
      flowStates.removeValue(forKey: key)
    }
    pendingFlowQueue.removeAll { !validNames.contains($0) }
  }

  /// 首屏预取前若干条远程订阅流量，避免百条订阅列表一次轰炸后端；其余条目随滚动 `onAppear` 按需懒加载。
  private func prefetchVisibleFlows(forceRefreshExpiredOnly: Bool) {
    let remoteNames = subscriptions.filter { $0.source == .remote }.map(\.name)
    let candidates = Array(remoteNames.prefix(Self.initialFlowPrefetchLimit))
    if forceRefreshExpiredOnly {
      let staleOrMissing = candidates.filter { !isFlowCacheValid(for: $0) }
      enqueueFlows(staleOrMissing, force: false)
    } else {
      enqueueFlows(candidates, force: false)
    }
  }

  /// 将待拉取的订阅名入队并按最多 5 路并发节流执行，严禁把未过期缓存重置为 `.loading`。
  private func enqueueFlows(_ names: [String], force: Bool) {
    var added = false
    for name in names {
      if !force && isFlowCacheValid(for: name) {
        continue
      }
      if inFlightFlowKeys.contains(name) || pendingFlowQueue.contains(name) {
        continue
      }
      if flowStates[name] == nil {
        flowStates[name] = .loading
      }
      pendingFlowQueue.append(name)
      added = true
    }
    guard added || !pendingFlowQueue.isEmpty else { return }
    startFlowPumpIfNeeded()
  }

  private func startFlowPumpIfNeeded() {
    guard flowTask == nil else { return }
    let contextAtStart = currentContextID
    flowTask = Task { [weak self] in
      guard let self else { return }
      let maxConcurrent = Self.maxConcurrentFlowRequests
      await withTaskGroup(of: (String, FlowState).self) { group in
        @MainActor
        func scheduleNext() {
          while self.inFlightFlowKeys.count < maxConcurrent,
            !self.pendingFlowQueue.isEmpty,
            !Task.isCancelled
          {
            let nextName = self.pendingFlowQueue.removeFirst()
            self.inFlightFlowKeys.insert(nextName)
            group.addTask { [weak self] in
              guard let self else { return (nextName, .failed) }
              return (nextName, await self.fetchFlowState(name: nextName))
            }
          }
        }

        scheduleNext()
        for await (name, state) in group {
          self.inFlightFlowKeys.remove(name)
          guard !Task.isCancelled, self.currentContextID == contextAtStart else { break }
          if self.subscriptions.contains(where: { $0.name == name }) {
            self.flowStates[name] = state
            if case .available = state {
              self.flowFetchedAt[name] = self.nowProvider()
            }
          }
          scheduleNext()
        }
      }
      self.flowTask = nil
      if !Task.isCancelled,
        self.currentContextID == contextAtStart,
        !self.pendingFlowQueue.isEmpty
      {
        self.startFlowPumpIfNeeded()
      }
    }
  }

  private func loadFlow(for name: String) {
    enqueueFlows([name], force: true)
  }

  private func fetchFlowState(name: String) async -> FlowState {
    guard let baseURL, let subscriptionService else { return .unavailable }
    do {
      if let flow = try await subscriptionService.flow(name: name, baseURL: baseURL) {
        return .available(flow)
      }
      return .unavailable
    } catch NetworkError.canceled {
      return flowStates[name] ?? .unavailable
    } catch {
      return .failed
    }
  }
}

enum SubscriptionStoreError: LocalizedError {
  case missingConnection

  var errorDescription: String? {
    L10n.tr("尚未连接后端")
  }
}
