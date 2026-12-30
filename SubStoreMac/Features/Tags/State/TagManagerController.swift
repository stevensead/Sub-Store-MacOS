import Foundation
import Observation

/// 全局标签管理控制器：
/// - 新后端（`supportsTagsAPI == true`）：走 `/api/tags*` 原子接口 + 180ms 防抖 `/api/tags/preview` + `expectedImpact` 乐观校验（遇 `TAG_IMPACT_CHANGED` 自动刷新预览）；
/// - 旧后端（`supportsTagsAPI == false`）：保留逐条 `PATCH`（分享为删后重建）作为兜底，同时支持 `PATCH /api/settings` 持久化 `tagOrder` / `customTags` 并优雅降级；
/// - 变更成功后立即更新本地内存与 `listFilter`（后续刷新失败绝不回滚），并通过 `ResourceSyncBus` 广播同步未关闭编辑器草稿。
@MainActor
@Observable
final class TagManagerController {
  enum PreviewState: Equatable {
    case idle
    case loading
    case loaded(TagImpact)
    case failed(String)
  }

  enum CreateOutcome: Equatable {
    case created(String)
    case failed(String)
  }

  enum MutationOutcome: Equatable {
    case succeeded(totalUpdated: Int, refreshFailed: Bool)
    case impactChanged(String)
    case failed(String)
  }

  private(set) var isLoading = false
  private(set) var isSubmitting = false
  private(set) var previewState: PreviewState = .idle
  private(set) var impactConflictNotice: String?

  private(set) var supportsTagsAPI: Bool
  private(set) var includeShares: Bool
  @ObservationIgnored private let client: any APIClient
  @ObservationIgnored private let baseURL: URL?
  @ObservationIgnored private let tabStores: AppTabStores
  @ObservationIgnored private let syncBus: ResourceSyncBus
  @ObservationIgnored private let tagService: TagService
  @ObservationIgnored private let previewDebounceDuration: Duration
  @ObservationIgnored private var previewTask: Task<Void, Never>?

  init(
    client: any APIClient,
    baseURL: URL?,
    supportsTagsAPI: Bool,
    includeShares: Bool,
    tabStores: AppTabStores,
    syncBus: ResourceSyncBus,
    previewDebounceDuration: Duration = .milliseconds(180)
  ) {
    self.client = client
    self.baseURL = baseURL
    self.supportsTagsAPI = supportsTagsAPI
    self.includeShares = includeShares
    self.tabStores = tabStores
    self.syncBus = syncBus
    self.tagService = TagService(client: client)
    self.previewDebounceDuration = previewDebounceDuration
  }

  var hasCustomOrder: Bool {
    !tabStores.settings.tagOrder.isEmpty
  }

  var summaries: [TagSummaryItem] {
    tabStores.buildGlobalTagSummaries(
      includeShares: includeShares || !tabStores.shares.shares.isEmpty
    )
  }

  var currentImpact: TagImpact? {
    if case .loaded(let impact) = previewState {
      return impact
    }
    return nil
  }

  /// 初始化加载各业务模块与服务端权威标签摘要。
  func loadInitialData() async {
    guard !isLoading else { return }
    isLoading = true
    defer { isLoading = false }

    await refreshCapabilitiesData()
  }

  /// 后端热升级导致标签接口能力或分享能力变更时同步更新控制器能力并刷新标签摘要。
  func updateCapabilities(supportsTagsAPI: Bool, includeShares: Bool) async {
    guard self.supportsTagsAPI != supportsTagsAPI || self.includeShares != includeShares else {
      return
    }
    self.supportsTagsAPI = supportsTagsAPI
    self.includeShares = includeShares
    resetPreview()
    await refreshCapabilitiesData()
  }

  private func refreshCapabilitiesData() async {
    await tabStores.ensureLoadedForTagManagement(includeShares: includeShares)

    if supportsTagsAPI, let baseURL {
      if let summary = try? await tagService.getSummary(baseURL: baseURL) {
        tabStores.settings.setTagOrderLocal(summary.tagOrder)
        tabStores.settings.setCustomTagsLocal(summary.customTags)
      }
    }
  }

  /// 取消并重置预览状态。
  func resetPreview() {
    previewTask?.cancel()
    previewTask = nil
    previewState = .idle
    impactConflictNotice = nil
  }

  /// 调度变更影响预览（新后端防抖调用 `/api/tags/preview`，旧后端即时本地静态推演）。
  func schedulePreview(for mutation: TagMutation?) {
    previewTask?.cancel()
    previewTask = nil
    impactConflictNotice = nil

    guard let mutation, mutation.isValid else {
      previewState = .idle
      return
    }

    if !supportsTagsAPI {
      previewState = .loaded(buildLocalEstimatedImpact(for: mutation))
      return
    }

    previewState = .loading
    previewTask = Task { [weak self] in
      guard let self else { return }
      if self.previewDebounceDuration > .zero {
        try? await Task.sleep(for: self.previewDebounceDuration)
      }
      guard !Task.isCancelled else { return }
      await self.fetchRemotePreview(for: mutation)
    }
  }

  /// 手动重试拉取影响预览（零防抖）。
  func retryPreview(for mutation: TagMutation) {
    previewTask?.cancel()
    previewTask = nil
    impactConflictNotice = nil

    guard mutation.isValid else {
      previewState = .idle
      return
    }

    if !supportsTagsAPI {
      previewState = .loaded(buildLocalEstimatedImpact(for: mutation))
      return
    }

    previewState = .loading
    previewTask = Task { [weak self] in
      guard let self else { return }
      await self.fetchRemotePreview(for: mutation)
    }
  }

  /// 创建新的全局自定义标签。
  func createTag(_ rawName: String) async -> CreateOutcome {
    let name = ResourceTags.normalizeName(rawName)
    let existing = Set(summaries.map(\.name))
    if let validationError = ResourceTags.validateTagName(
      name,
      existingTags: existing,
      disallowDuplicate: true
    ) {
      return .failed(validationError)
    }
    guard !name.isEmpty else {
      return .failed(L10n.tr("请输入标签名称"))
    }
    guard !isSubmitting else {
      return .failed(L10n.tr("正在提交其他操作，请稍候"))
    }
    guard let baseURL else {
      return .failed(L10n.tr("尚未连接后端"))
    }

    isSubmitting = true
    defer { isSubmitting = false }

    if supportsTagsAPI {
      do {
        let response = try await tagService.createTag(name: name, baseURL: baseURL)
        tabStores.settings.setCustomTagsLocal(response.customTags)
        tabStores.settings.setTagOrderLocal(response.tagOrder)
        return .created(response.tag)
      } catch let error as NetworkError where error.isLegacyTagEndpointUnavailable {
        // 降级到旧后端 PATCH /api/settings
      } catch {
        return .failed(error.localizedDescription)
      }
    }

    let nextCustomTags = tabStores.settings.customTags + [name]
    let currentOrder = tabStores.settings.tagOrder
    let nextTagOrder = currentOrder.isEmpty ? nil : (currentOrder + [name])
    let saved = await tabStores.settings.saveCustomTags(
      nextCustomTags,
      tagOrder: nextTagOrder
    )
    return saved
      ? .created(name)
      : .failed(L10n.tr("创建标签失败"))
  }

  /// 持久化全局标签顺序。
  @discardableResult
  func saveTagOrder(_ orderedNames: [String]) async -> Bool {
    guard !isSubmitting else { return false }
    isSubmitting = true
    defer { isSubmitting = false }
    return await tabStores.settings.saveTagOrder(
      orderedNames,
      supportsTagsAPI: supportsTagsAPI
    )
  }

  /// 清空自定义全局标签顺序并恢复默认排序。
  @discardableResult
  func resetTagOrder() async -> Bool {
    guard !isSubmitting else { return false }
    isSubmitting = true
    defer { isSubmitting = false }
    return await tabStores.settings.saveTagOrder(
      [],
      supportsTagsAPI: supportsTagsAPI
    )
  }

  /// 提交重命名 / 合并 / 删除变更。
  func commitMutation(_ mutation: TagMutation) async -> MutationOutcome {
    guard mutation.isValid else {
      return .failed(L10n.tr("标签参数无效，请检查后重试"))
    }
    guard !isSubmitting else {
      return .failed(L10n.tr("正在提交其他操作，请稍候"))
    }
    guard let baseURL else {
      return .failed(L10n.tr("尚未连接后端"))
    }

    isSubmitting = true
    defer { isSubmitting = false }

    if supportsTagsAPI {
      guard let expectedImpact = currentImpact else {
        return .failed(L10n.tr("请等待影响范围预览加载完成后再提交"))
      }

      do {
        let response = try await tagService.mutate(
          mutation,
          expectedImpact: expectedImpact,
          baseURL: baseURL
        )
        tabStores.settings.setTagOrderLocal(response.tagOrder)
        tabStores.settings.setCustomTagsLocal(response.customTags)
        let event = TagMutationEvent(mutation: mutation, modules: TagModuleKey.allModules)
        tabStores.applyTagMutationLocally(event)
        syncBus.notifyTagsMutated(event)
        let refreshedAll = await tabStores.refreshAfterTagMutation(
          includeShares: includeShares || !tabStores.shares.shares.isEmpty
        )
        return .succeeded(totalUpdated: response.totalUpdated, refreshFailed: !refreshedAll)
      } catch let error as NetworkError where error.isTagImpactChanged {
        let notice = L10n.tr("影响范围已变化，请查看最新预览后再提交。")
        impactConflictNotice = notice
        previewState = .loading
        await fetchRemotePreview(for: mutation)
        return .impactChanged(notice)
      } catch let error as NetworkError where error.isLegacyTagEndpointUnavailable {
        return await commitLegacyMutation(mutation, baseURL: baseURL)
      } catch {
        return .failed(error.localizedDescription)
      }
    }

    return await commitLegacyMutation(mutation, baseURL: baseURL)
  }

  // MARK: - 远端预览

  private func fetchRemotePreview(for mutation: TagMutation) async {
    guard let baseURL else {
      previewState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    do {
      let impact = try await tagService.preview(mutation, baseURL: baseURL)
      guard !Task.isCancelled else { return }
      previewState = .loaded(impact)
    } catch is CancellationError {
      return
    } catch let error as NetworkError where error == .canceled {
      return
    } catch let error as NetworkError where error.isLegacyTagEndpointUnavailable {
      previewState = .loaded(buildLocalEstimatedImpact(for: mutation))
    } catch {
      guard !Task.isCancelled else { return }
      previewState = .failed(error.localizedDescription)
    }
  }

  // MARK: - 旧后端（< 2.46.0）逐条 PATCH 兜底实现

  private func commitLegacyMutation(_ mutation: TagMutation, baseURL: URL) async -> MutationOutcome
  {
    let subscriptionService = SubscriptionService(client: client)
    let collectionService = CollectionService(client: client)
    let fileService = FileService(client: client)
    let artifactService = ArtifactService(client: client)
    let shareService = ShareService(client: client)

    var totalUpdated = 0

    do {
      // 1. 单条订阅
      for sub in tabStores.subscriptions.subscriptions {
        let currentTags = ResourceTags.normalizeList(sub.tag ?? [])
        let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
        guard nextTags != currentTags else { continue }
        let detail =
          (try? await subscriptionService.detail(name: sub.name, baseURL: baseURL)) ?? sub
        var draft = SubscriptionDraft(subscription: detail)
        draft.tags = ResourceTags.format(nextTags)
        _ = try await subscriptionService.update(draft, baseURL: baseURL)
        totalUpdated += 1
      }

      // 2. 组合订阅（同步处理 tag 与 subscriptionTags）
      for collection in tabStores.subscriptions.collections {
        let currentTags = ResourceTags.normalizeList(collection.tag ?? [])
        let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
        let currentSubTags = ResourceTags.normalizeList(collection.subscriptionTags ?? [])
        let nextSubTags = ResourceTags.transform(currentSubTags, mutation: mutation)
        guard nextTags != currentTags || nextSubTags != currentSubTags else { continue }
        let detail =
          (try? await collectionService.detail(name: collection.name, baseURL: baseURL))
          ?? collection
        var draft = SubscriptionDraft(collection: detail)
        draft.tags = ResourceTags.format(nextTags)
        draft.subscriptionTags = ResourceTags.format(nextSubTags)
        _ = try await collectionService.update(draft, baseURL: baseURL)
        totalUpdated += 1
      }

      // 3. 文件（先拉取 wholeFile 详情避免丢失正文）
      for file in tabStores.files.files {
        let currentTags = ResourceTags.normalizeList(file.tag ?? [])
        let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
        guard nextTags != currentTags else { continue }
        let detail = try await fileService.detail(name: file.name, baseURL: baseURL)
        var draft = FileDraft(file: detail)
        draft.tags = ResourceTags.format(nextTags)
        _ = try await fileService.update(draft, baseURL: baseURL)
        totalUpdated += 1
      }

      // 4. 同步产物
      for artifact in tabStores.artifacts.artifacts {
        let currentTags = ResourceTags.normalizeList(artifact.tag ?? [])
        let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
        guard nextTags != currentTags else { continue }
        let detail =
          (try? await artifactService.detail(name: artifact.name, baseURL: baseURL)) ?? artifact
        var draft = ArtifactDraft(artifact: detail)
        draft.tags = ResourceTags.format(nextTags)
        _ = try await artifactService.update(draft, baseURL: baseURL)
        totalUpdated += 1
      }

      // 5. 分享（后端无 PATCH，沿用删后重建语义）
      if includeShares || !tabStores.shares.shares.isEmpty {
        for share in tabStores.shares.shares {
          guard let token = share.token, !token.isEmpty else { continue }
          let currentTags = ResourceTags.normalizeList(share.tag ?? [])
          let nextTags = ResourceTags.transform(currentTags, mutation: mutation)
          guard nextTags != currentTags else { continue }
          var draft = ShareDraft(share: share)
          draft.tags = ResourceTags.format(nextTags)
          try await shareService.delete(
            token: token,
            type: share.type,
            name: share.name,
            mode: nil,
            baseURL: baseURL
          )
          _ = try await shareService.create(draft, baseURL: baseURL)
          totalUpdated += 1
        }
      }
    } catch {
      return .failed(error.localizedDescription)
    }

    // 6. 本地立即生效并同步 customTags / tagOrder
    let event = TagMutationEvent(mutation: mutation, modules: TagModuleKey.allModules)
    tabStores.applyTagMutationLocally(event)

    let usedInStores = collectUsedTagSetFromStores()
    let nextCustom = ResourceTags.nextCustomTags(
      current: tabStores.settings.customTags,
      usedInStores: usedInStores,
      mutation: mutation
    )
    let remainingTags = usedInStores.union(nextCustom)
    let nextOrder = ResourceTags.nextTagOrder(
      current: tabStores.settings.tagOrder,
      remainingTags: remainingTags,
      mutation: mutation
    )
    _ = await tabStores.settings.saveCustomTags(nextCustom, tagOrder: nextOrder)

    syncBus.notifyTagsMutated(event)
    let refreshedAll = await tabStores.refreshAfterTagMutation(
      includeShares: includeShares || !tabStores.shares.shares.isEmpty
    )
    return .succeeded(totalUpdated: totalUpdated, refreshFailed: !refreshedAll)
  }

  private func collectUsedTagSetFromStores() -> Set<String> {
    var used = Set<String>()
    for sub in tabStores.subscriptions.subscriptions {
      used.formUnion(ResourceTags.normalizeList(sub.tag ?? []))
    }
    for col in tabStores.subscriptions.collections {
      used.formUnion(ResourceTags.normalizeList(col.tag ?? []))
      used.formUnion(ResourceTags.normalizeList(col.subscriptionTags ?? []))
    }
    for file in tabStores.files.files {
      used.formUnion(ResourceTags.normalizeList(file.tag ?? []))
    }
    for artifact in tabStores.artifacts.artifacts {
      used.formUnion(ResourceTags.normalizeList(artifact.tag ?? []))
    }
    for share in tabStores.shares.shares {
      used.formUnion(ResourceTags.normalizeList(share.tag ?? []))
    }
    return used
  }

  // MARK: - 旧后端本地静态影响估算（对齐后端 getTagImpact 展示结构）

  func buildLocalEstimatedImpact(for mutation: TagMutation) -> TagImpact {
    var items: [TagImpactItem] = []

    let beforeSubs = tabStores.subscriptions.subscriptions
    var afterSubs = beforeSubs
    for index in afterSubs.indices {
      let current = ResourceTags.normalizeList(afterSubs[index].tag ?? [])
      let next = ResourceTags.transform(current, mutation: mutation)
      if next != current {
        afterSubs[index].tag = next
        items.append(
          TagImpactItem(
            scope: .subs,
            name: Self.itemLabel(
              displayName: afterSubs[index].displayName, name: afterSubs[index].name)
          )
        )
      }
    }

    let beforeCols = tabStores.subscriptions.collections
    var afterCols = beforeCols
    for index in afterCols.indices {
      let currentTag = ResourceTags.normalizeList(afterCols[index].tag ?? [])
      let nextTag = ResourceTags.transform(currentTag, mutation: mutation)
      let currentSubTags = ResourceTags.normalizeList(afterCols[index].subscriptionTags ?? [])
      let nextSubTags = ResourceTags.transform(currentSubTags, mutation: mutation)
      if nextTag != currentTag || nextSubTags != currentSubTags {
        afterCols[index].tag = nextTag
        afterCols[index].subscriptionTags = nextSubTags
        items.append(
          TagImpactItem(
            scope: .collections,
            name: Self.itemLabel(
              displayName: afterCols[index].displayName, name: afterCols[index].name),
            subscriptionTags: nextSubTags != currentSubTags ? true : nil
          )
        )
      }
    }

    if includeShares || !tabStores.shares.shares.isEmpty {
      for share in tabStores.shares.shares {
        let current = ResourceTags.normalizeList(share.tag ?? [])
        let next = ResourceTags.transform(current, mutation: mutation)
        if next != current {
          items.append(
            TagImpactItem(
              scope: .shares,
              name: Self.itemLabel(displayName: share.displayName, name: share.name)
            )
          )
        }
      }
    }

    for file in tabStores.files.files {
      let current = ResourceTags.normalizeList(file.tag ?? [])
      let next = ResourceTags.transform(current, mutation: mutation)
      if next != current {
        items.append(
          TagImpactItem(
            scope: .files,
            name: Self.itemLabel(displayName: file.displayName, name: file.name)
          )
        )
      }
    }

    for artifact in tabStores.artifacts.artifacts {
      let current = ResourceTags.normalizeList(artifact.tag ?? [])
      let next = ResourceTags.transform(current, mutation: mutation)
      if next != current {
        items.append(
          TagImpactItem(
            scope: .artifacts,
            name: Self.itemLabel(
              displayName: artifact.displayName ?? artifact.legacyDisplayName,
              name: artifact.name
            )
          )
        )
      }
    }

    // 估算组合订阅成员变动（与后端 resolveCollectionSubscriptions 语义一致）
    let subLabelMap = Dictionary(
      uniqueKeysWithValues: afterSubs.map {
        ($0.name, Self.itemLabel(displayName: $0.displayName, name: $0.name))
      }
    )
    var collectionImpacts: [TagCollectionImpact] = []
    for index in afterCols.indices {
      let oldCol = beforeCols[index]
      let newCol = afterCols[index]
      let oldSubTags = ResourceTags.normalizeList(oldCol.subscriptionTags ?? [])
      let newSubTags = ResourceTags.normalizeList(newCol.subscriptionTags ?? [])
      guard !oldSubTags.isEmpty || !newSubTags.isEmpty else { continue }

      let previousMembers = Self.resolveCollectionMembers(collection: oldCol, subs: beforeSubs)
      let currentMembers = Self.resolveCollectionMembers(collection: newCol, subs: afterSubs)
      let added = currentMembers.filter { !previousMembers.contains($0) }
      let removed = previousMembers.filter { !currentMembers.contains($0) }
      guard !added.isEmpty || !removed.isEmpty else { continue }

      let affectedShares = tabStores.shares.shares
        .filter { $0.type == .collection && $0.name == newCol.name }
        .map { Self.itemLabel(displayName: $0.displayName, name: $0.name) }

      collectionImpacts.append(
        TagCollectionImpact(
          name: Self.itemLabel(displayName: newCol.displayName, name: newCol.name),
          added: added.map { subLabelMap[$0] ?? $0 },
          removed: removed.map { subLabelMap[$0] ?? $0 },
          shares: affectedShares
        )
      )
    }

    return TagImpact(items: items, collections: collectionImpacts)
  }

  private static func resolveCollectionMembers(
    collection: Collection,
    subs: [Subscription]
  ) -> [String] {
    var result: [String] = []
    var seen = Set<String>()
    for name in collection.subscriptions {
      if seen.insert(name).inserted {
        result.append(name)
      }
    }
    let tagSet = Set(ResourceTags.normalizeList(collection.subscriptionTags ?? []))
    if !tagSet.isEmpty {
      for sub in subs {
        let subTags = ResourceTags.normalizeList(sub.tag ?? [])
        if subTags.contains(where: { tagSet.contains($0) }), seen.insert(sub.name).inserted {
          result.append(sub.name)
        }
      }
    }
    return result
  }

  private static func itemLabel(displayName: String?, name: String) -> String {
    let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmed.isEmpty && trimmed != name {
      return "\(trimmed) (\(name))"
    }
    return name
  }
}
