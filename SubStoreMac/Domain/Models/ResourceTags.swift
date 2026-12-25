import Foundation

/// 按后端返回数组首次出现顺序保序去重并过滤空字符串，严格对齐官方 Web 前端 JS `Set` 语义，不做字母重排。
nonisolated func orderedUniqueTags(_ lists: [[String]]) -> [String] {
  var seen = Set<String>()
  var result: [String] = []
  for list in lists {
    for rawTag in list {
      let tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !tag.isEmpty else { continue }
      if seen.insert(tag).inserted {
        result.append(tag)
      }
    }
  }
  return result
}

/// 按全局 `tagOrder` 排序标签列表：在 `tagOrder` 中的标签按索引升序排列，其余标签保持原出现顺序排在末尾。
nonisolated func sortTagsByGlobalOrder(_ tags: [String], tagOrder: [String]) -> [String] {
  guard !tags.isEmpty else { return [] }
  let normalizedOrder = ResourceTags.normalizeList(tagOrder)
  guard !normalizedOrder.isEmpty else { return tags }

  var orderIndex: [String: Int] = [:]
  orderIndex.reserveCapacity(normalizedOrder.count)
  for (index, tag) in normalizedOrder.enumerated() {
    orderIndex[tag] = index
  }

  return tags.enumerated()
    .sorted { lhs, rhs in
      let leftRank = orderIndex[lhs.element] ?? Int.max
      let rightRank = orderIndex[rhs.element] ?? Int.max
      if leftRank != rightRank {
        return leftRank < rightRank
      }
      return lhs.offset < rhs.offset
    }
    .map(\.element)
}

/// 前端/桌面端逻辑标签模块分类（与 Web `2.35.0` `TagModuleKey` 对齐）。
nonisolated enum TagModuleKey: String, CaseIterable, Identifiable, Hashable, Sendable {
  case subCol
  case share
  case file
  case artifact

  var id: Self { self }

  static let allModules: [TagModuleKey] = [.subCol, .share, .file, .artifact]

  var title: String {
    switch self {
    case .subCol: L10n.tr("订阅")
    case .share: L10n.tr("分享")
    case .file: L10n.tr("文件")
    case .artifact: L10n.tr("同步")
    }
  }

  var systemImage: String {
    switch self {
    case .subCol: "link"
    case .share: "square.and.arrow.up"
    case .file: "doc.text"
    case .artifact: "arrow.triangle.2.circlepath"
    }
  }
}

/// 后端 `/api/tags*` 协议中的作用域标识（与 `backend/src/utils/tags.js` `TAG_SCOPES` 严格一致）。
nonisolated enum BackendTagScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
  case subs
  case collections
  case shares
  case files
  case artifacts

  var id: Self { self }

  var title: String {
    switch self {
    case .subs: L10n.tr("单条订阅")
    case .collections: L10n.tr("组合订阅")
    case .shares: L10n.tr("分享")
    case .files: L10n.tr("文件")
    case .artifacts: L10n.tr("同步产物")
    }
  }

  var badgeTitle: String {
    switch self {
    case .subs: L10n.tr("订阅")
    case .collections: L10n.tr("组合")
    case .shares: L10n.tr("分享")
    case .files: L10n.tr("文件")
    case .artifacts: L10n.tr("同步")
    }
  }
}

/// 单个标签在各模块与组合订阅关联引用中的计数明细。
nonisolated struct TagModuleCounts: Equatable, Hashable, Sendable {
  var subs: Int = 0
  var collections: Int = 0
  var subscriptionTags: Int = 0
  var shares: Int = 0
  var files: Int = 0
  var artifacts: Int = 0

  var subCol: Int {
    subs + collections
  }

  func count(for module: TagModuleKey) -> Int {
    switch module {
    case .subCol: subCol
    case .share: shares
    case .file: files
    case .artifact: artifacts
    }
  }
}

/// 标签摘要项（供全局标签管理弹窗与设置页展示）。
nonisolated struct TagSummaryItem: Identifiable, Equatable, Hashable, Sendable {
  var id: String { name }

  let name: String
  var totalCount: Int
  var counts: TagModuleCounts

  var isUnused: Bool {
    totalCount == 0 && counts.subscriptionTags == 0
  }

  struct ScopeBadge: Identifiable, Equatable, Hashable, Sendable {
    var id: String { scope.rawValue }
    let scope: BackendTagScope
    let count: Int
  }

  /// 按后端五模块粒度输出非零计数徽章（订阅 / 组合 / 分享 / 文件 / 同步）。
  func scopeBadges(includeShares: Bool) -> [ScopeBadge] {
    var result: [ScopeBadge] = []
    if counts.subs > 0 {
      result.append(ScopeBadge(scope: .subs, count: counts.subs))
    }
    if counts.collections > 0 {
      result.append(ScopeBadge(scope: .collections, count: counts.collections))
    }
    if includeShares && counts.shares > 0 {
      result.append(ScopeBadge(scope: .shares, count: counts.shares))
    }
    if counts.files > 0 {
      result.append(ScopeBadge(scope: .files, count: counts.files))
    }
    if counts.artifacts > 0 {
      result.append(ScopeBadge(scope: .artifacts, count: counts.artifacts))
    }
    return result
  }
}

/// 跨模块复用标签建议项（带来源模块列表）。
nonisolated struct CrossModuleTagOption: Identifiable, Equatable, Hashable, Sendable {
  var id: String { name }

  let name: String
  let modules: [TagModuleKey]

  var formattedModules: String {
    modules.map(\.title).joined(separator: " / ")
  }
}

/// 标签变更动作（对齐后端 `/api/tags/preview`、`/rename`、`/merge`、`/delete`）。
nonisolated enum TagMutation: Equatable, Hashable, Sendable {
  case rename(from: String, to: String)
  case merge(sources: [String], target: String)
  case delete(tags: [String])

  var actionName: String {
    switch self {
    case .rename: "rename"
    case .merge: "merge"
    case .delete: "delete"
    }
  }

  /// 执行前进行基本合法性校验。
  var isValid: Bool {
    switch self {
    case .rename(let from, let to):
      let normalizedFrom = ResourceTags.normalizeName(from)
      let normalizedTo = ResourceTags.normalizeName(to)
      return !normalizedFrom.isEmpty
        && !normalizedTo.isEmpty
        && !normalizedTo.contains(",")
        && normalizedTo.count <= ResourceTags.maxTagLength
        && normalizedFrom != normalizedTo
    case .merge(let sources, let target):
      let normalizedTarget = ResourceTags.normalizeName(target)
      let normalizedSources = ResourceTags.normalizeList(sources).filter { $0 != normalizedTarget }
      return !normalizedTarget.isEmpty
        && !normalizedTarget.contains(",")
        && normalizedTarget.count <= ResourceTags.maxTagLength
        && !normalizedSources.isEmpty
    case .delete(let tags):
      return !ResourceTags.normalizeList(tags).isEmpty
    }
  }
}

/// 通过 `ResourceSyncBus` 广播的全局标签变更事件。
nonisolated struct TagMutationEvent: Equatable, Hashable, Sendable {
  let id: UUID
  let mutation: TagMutation
  let modules: [TagModuleKey]

  init(
    id: UUID = UUID(),
    mutation: TagMutation,
    modules: [TagModuleKey] = TagModuleKey.allModules
  ) {
    self.id = id
    self.mutation = mutation
    self.modules = modules
  }
}

/// 跨模块收集结果。
nonisolated struct CrossModuleTagCollection: Equatable, Sendable {
  let currentTags: [String]
  let otherTags: [CrossModuleTagOption]
  let allOrderedTags: [String]
}

nonisolated enum ResourceTags {
  static let maxTagLength = 30

  static func normalizeName(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func normalizeList(_ tags: [String]) -> [String] {
    var seen = Set<String>()
    var result: [String] = []
    for raw in tags {
      let normalized = normalizeName(raw)
      guard !normalized.isEmpty else { continue }
      if seen.insert(normalized).inserted {
        result.append(normalized)
      }
    }
    return result
  }

  /// 容错解码 `tagOrder` / `customTags` / `tag`：兼容数组及历史逗号分隔字符串脏数据。
  static func normalizeList(_ value: JSONValue?) -> [String] {
    switch value {
    case .array(let items):
      var seen = Set<String>()
      var result: [String] = []
      for item in items {
        guard case .string(let raw) = item else { continue }
        let normalized = normalizeName(raw)
        guard !normalized.isEmpty else { continue }
        if seen.insert(normalized).inserted {
          result.append(normalized)
        }
      }
      return result
    case .string(let raw):
      return parse(raw)
    default:
      return []
    }
  }

  static func parse(_ value: String) -> [String] {
    var seen = Set<String>()
    return value.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  static func format(_ tags: [String]) -> String {
    normalizeList(tags).joined(separator: ", ")
  }

  static func merged(_ suggestions: [String], selected: [String]) -> [String] {
    normalizeList(selected + suggestions)
  }

  /// 校验新建/目标标签名合法性（返回错误文案，`nil` 表示合法）。
  static func validateTagName(
    _ raw: String,
    existingTags: Set<String> = [],
    disallowDuplicate: Bool = false
  ) -> String? {
    let normalized = normalizeName(raw)
    guard !normalized.isEmpty else { return nil }
    if normalized.contains(",") {
      return L10n.tr("标签名称不能包含英文逗号")
    }
    if normalized.count > maxTagLength {
      return L10n.tr("标签名称最多 %lld 个字符", maxTagLength)
    }
    if disallowDuplicate && existingTags.contains(normalized) {
      return L10n.tr("该标签已存在")
    }
    return nil
  }

  /// 对单条资源的标签数组执行 rename / merge / delete 变换并保序去重。
  static func transform(_ tags: [String], mutation: TagMutation) -> [String] {
    let normalized = normalizeList(tags)
    guard !normalized.isEmpty else { return [] }

    switch mutation {
    case .delete(let deleting):
      let deleteSet = Set(normalizeList(deleting))
      return normalized.filter { !deleteSet.contains($0) }
    case .rename(let from, let to):
      let normalizedFrom = normalizeName(from)
      let normalizedTo = normalizeName(to)
      guard !normalizedFrom.isEmpty, !normalizedTo.isEmpty else { return normalized }
      var seen = Set<String>()
      var result: [String] = []
      for tag in normalized {
        let mapped = tag == normalizedFrom ? normalizedTo : tag
        if seen.insert(mapped).inserted {
          result.append(mapped)
        }
      }
      return result
    case .merge(let sources, let target):
      let normalizedTarget = normalizeName(target)
      let sourceSet = Set(normalizeList(sources))
      guard !normalizedTarget.isEmpty, !sourceSet.isEmpty else { return normalized }
      var seen = Set<String>()
      var result: [String] = []
      for tag in normalized {
        let mapped = sourceSet.contains(tag) ? normalizedTarget : tag
        if seen.insert(mapped).inserted {
          result.append(mapped)
        }
      }
      return result
    }
  }

  /// 对编辑器草稿中的逗号分隔标签字符串执行变换。
  static func transformText(_ text: String, mutation: TagMutation) -> String {
    let current = parse(text)
    guard !current.isEmpty else { return text }
    let next = transform(current, mutation: mutation)
    if next == current { return text }
    return format(next)
  }

  /// 同步列表筛选器的当前选中标签名（返回 `nil` 表示应切回 `.all`）。
  static func resolveFilteredTag(
    _ currentTag: String,
    module: TagModuleKey,
    event: TagMutationEvent
  ) -> String? {
    guard event.modules.contains(module) else { return currentTag }
    return transform([currentTag], mutation: event.mutation).first
  }

  /// 汇总全量业务模块与自定义标签的统计摘要，并按全局 `tagOrder` 排序。
  static func buildSummaries(
    subs: [Subscription] = [],
    collections: [Collection] = [],
    shares: [ShareRecord] = [],
    files: [FileDefinition] = [],
    artifacts: [Artifact] = [],
    tagOrder: [String] = [],
    customTags: [String] = [],
    includeShares: Bool = true
  ) -> [TagSummaryItem] {
    var orderSeen: [String] = []
    var map: [String: TagSummaryItem] = [:]

    func ensure(_ tag: String) {
      if map[tag] == nil {
        orderSeen.append(tag)
        map[tag] = TagSummaryItem(name: tag, totalCount: 0, counts: TagModuleCounts())
      }
    }

    for sub in subs {
      for tag in normalizeList(sub.tag ?? []) {
        ensure(tag)
        map[tag]?.counts.subs += 1
        map[tag]?.totalCount += 1
      }
    }

    for collection in collections {
      for tag in normalizeList(collection.tag ?? []) {
        ensure(tag)
        map[tag]?.counts.collections += 1
        map[tag]?.totalCount += 1
      }
      for subTag in normalizeList(collection.subscriptionTags ?? []) {
        ensure(subTag)
        map[subTag]?.counts.subscriptionTags += 1
      }
    }

    if includeShares || !shares.isEmpty {
      for share in shares {
        for tag in normalizeList(share.tag ?? []) {
          ensure(tag)
          map[tag]?.counts.shares += 1
          map[tag]?.totalCount += 1
        }
      }
    }

    for file in files {
      for tag in normalizeList(file.tag ?? []) {
        ensure(tag)
        map[tag]?.counts.files += 1
        map[tag]?.totalCount += 1
      }
    }

    for artifact in artifacts {
      for tag in normalizeList(artifact.tag ?? []) {
        ensure(tag)
        map[tag]?.counts.artifacts += 1
        map[tag]?.totalCount += 1
      }
    }

    for customTag in normalizeList(customTags) {
      ensure(customTag)
    }

    let sortedNames = sortTagsByGlobalOrder(orderSeen, tagOrder: tagOrder)
    return sortedNames.compactMap { map[$0] }
  }

  /// 收集当前模块标签与其他模块可复用标签（对齐前端 `collectCrossModuleTags`）。
  /// 组合订阅选择 `subscriptionTags`（关联订阅标签）时应传入 `includeOtherModules: false`。
  static func collectCrossModuleTags(
    currentModule: TagModuleKey,
    subs: [Subscription] = [],
    collections: [Collection] = [],
    shares: [ShareRecord] = [],
    files: [FileDefinition] = [],
    artifacts: [Artifact] = [],
    tagOrder: [String] = [],
    customTags: [String] = [],
    includeShares: Bool = true,
    includeOtherModules: Bool = true
  ) -> CrossModuleTagCollection {
    let summaries = buildSummaries(
      subs: subs,
      collections: collections,
      shares: shares,
      files: files,
      artifacts: artifacts,
      tagOrder: tagOrder,
      customTags: customTags,
      includeShares: includeShares
    )

    var currentTags: [String] = []
    var otherTags: [CrossModuleTagOption] = []

    for summary in summaries {
      let inCurrent: Bool =
        switch currentModule {
        case .subCol:
          summary.counts.subCol > 0 || summary.counts.subscriptionTags > 0
        case .share:
          summary.counts.shares > 0
        case .file:
          summary.counts.files > 0
        case .artifact:
          summary.counts.artifacts > 0
        }

      if inCurrent || (summary.isUnused && includeOtherModules) {
        currentTags.append(summary.name)
        continue
      }

      guard includeOtherModules else { continue }

      var modules: [TagModuleKey] = []
      if summary.counts.subCol > 0 || summary.counts.subscriptionTags > 0 {
        modules.append(.subCol)
      }
      if (includeShares || !shares.isEmpty) && summary.counts.shares > 0 {
        modules.append(.share)
      }
      if summary.counts.files > 0 {
        modules.append(.file)
      }
      if summary.counts.artifacts > 0 {
        modules.append(.artifact)
      }

      if !modules.isEmpty {
        otherTags.append(CrossModuleTagOption(name: summary.name, modules: modules))
      }
    }

    return CrossModuleTagCollection(
      currentTags: currentTags,
      otherTags: otherTags,
      allOrderedTags: summaries.map(\.name)
    )
  }

  /// 旧后端兜底时按后端 `utils/tags.js` 相同规则更新 `customTags`。
  static func nextCustomTags(
    current: [String],
    usedInStores: Set<String>,
    mutation: TagMutation
  ) -> [String] {
    let normalizedCurrent = normalizeList(current)
    switch mutation {
    case .rename(let from, let to):
      let normalizedFrom = normalizeName(from)
      let normalizedTo = normalizeName(to)
      guard normalizedCurrent.contains(normalizedFrom) else { return normalizedCurrent }
      return normalizeList(
        normalizedCurrent.map { $0 == normalizedFrom ? normalizedTo : $0 }
      )
    case .merge(let sources, let target):
      let sourceSet = Set(normalizeList(sources))
      let normalizedTarget = normalizeName(target)
      let hadSourceInCustom = normalizedCurrent.contains { sourceSet.contains($0) }
      var filtered = normalizedCurrent.filter { !sourceSet.contains($0) }
      if hadSourceInCustom
        && !usedInStores.contains(normalizedTarget)
        && !filtered.contains(normalizedTarget)
      {
        filtered.append(normalizedTarget)
      }
      return normalizeList(filtered)
    case .delete(let tags):
      let deleteSet = Set(normalizeList(tags))
      return normalizedCurrent.filter { !deleteSet.contains($0) }
    }
  }

  /// 旧后端兜底时按后端 `utils/tags.js` 相同规则更新 `tagOrder`。
  static func nextTagOrder(
    current: [String],
    remainingTags: Set<String>,
    mutation: TagMutation
  ) -> [String] {
    let normalizedCurrent = normalizeList(current)
    guard !normalizedCurrent.isEmpty else { return [] }

    switch mutation {
    case .rename(let from, let to):
      let normalizedFrom = normalizeName(from)
      let normalizedTo = normalizeName(to)
      var nextOrder = normalizedCurrent
      let fromIndex = nextOrder.firstIndex(of: normalizedFrom)
      let hasTo = nextOrder.contains(normalizedTo)
      if !remainingTags.contains(normalizedFrom) {
        if let fromIndex {
          if hasTo {
            nextOrder.remove(at: fromIndex)
          } else {
            nextOrder[fromIndex] = normalizedTo
          }
        }
      } else if let fromIndex, !hasTo, remainingTags.contains(normalizedTo) {
        nextOrder.insert(normalizedTo, at: min(fromIndex + 1, nextOrder.count))
      }
      return nextOrder

    case .merge(let sources, let target):
      let sourceSet = Set(normalizeList(sources))
      let normalizedTarget = normalizeName(target)
      let removedSourceSet = Set(sourceSet.filter { !remainingTags.contains($0) })
      var firstRemovedIndex: Int?
      var nextOrder: [String] = []

      for (index, tag) in normalizedCurrent.enumerated() {
        if removedSourceSet.contains(tag) {
          if firstRemovedIndex == nil {
            firstRemovedIndex = index
          }
          continue
        }
        nextOrder.append(tag)
      }

      if !nextOrder.contains(normalizedTarget), remainingTags.contains(normalizedTarget) {
        if let firstRemovedIndex {
          nextOrder.insert(normalizedTarget, at: min(firstRemovedIndex, nextOrder.count))
        } else if let firstSourceIndex = normalizedCurrent.firstIndex(where: {
          sourceSet.contains($0)
        }) {
          nextOrder.insert(normalizedTarget, at: min(firstSourceIndex + 1, nextOrder.count))
        }
      }
      return nextOrder

    case .delete(let tags):
      let deleteSet = Set(normalizeList(tags))
      return normalizedCurrent.filter { !deleteSet.contains($0) || remainingTags.contains($0) }
    }
  }
}
