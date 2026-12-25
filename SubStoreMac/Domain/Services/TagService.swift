import Foundation

/// 后端 `GET /api/tags` 返回的单模块计数明细。
nonisolated struct BackendTagModuleCounts: Codable, Equatable, Hashable, Sendable {
  let subs: Int
  let collections: Int
  let shares: Int
  let files: Int
  let artifacts: Int

  init(
    subs: Int = 0,
    collections: Int = 0,
    shares: Int = 0,
    files: Int = 0,
    artifacts: Int = 0
  ) {
    self.subs = subs
    self.collections = collections
    self.shares = shares
    self.files = files
    self.artifacts = artifacts
  }
}

/// 后端 `GET /api/tags` 返回的单条标签统计项。
nonisolated struct BackendTagSummaryEntry: Codable, Equatable, Hashable, Sendable {
  let name: String
  let count: Int
  let modules: BackendTagModuleCounts
  let subscriptionTagRefs: Int

  var summaryItem: TagSummaryItem {
    TagSummaryItem(
      name: name,
      totalCount: count,
      counts: TagModuleCounts(
        subs: modules.subs,
        collections: modules.collections,
        subscriptionTags: subscriptionTagRefs,
        shares: modules.shares,
        files: modules.files,
        artifacts: modules.artifacts
      )
    )
  }
}

/// 后端 `GET /api/tags` 响应模型。
nonisolated struct TagSummaryResponse: Codable, Equatable, Sendable {
  let tags: [BackendTagSummaryEntry]
  let tagOrder: [String]
  let customTags: [String]
}

/// 后端 `POST /api/tags` 响应模型。
nonisolated struct TagCreateResponse: Codable, Equatable, Sendable {
  let tag: String
  let customTags: [String]
  let tagOrder: [String]
}

/// 后端 `POST /api/tags/preview` 返回的单条受影响资源记录。
nonisolated struct TagImpactItem: Codable, Equatable, Hashable, Sendable {
  let scope: BackendTagScope
  let name: String
  /// 仅当 `scope == .collections` 且 `subscriptionTags` 发生变化时由后端置为 `true`。
  /// 编码时使用 `encodeIfPresent`，避免生成 `"subscriptionTags": null` 导致后端 `lodash/isEqual` 误判。
  let subscriptionTags: Bool?

  init(scope: BackendTagScope, name: String, subscriptionTags: Bool? = nil) {
    self.scope = scope
    self.name = name
    self.subscriptionTags = subscriptionTags
  }

  enum CodingKeys: String, CodingKey {
    case scope
    case name
    case subscriptionTags
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(scope, forKey: .scope)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(subscriptionTags, forKey: .subscriptionTags)
  }
}

/// 后端 `POST /api/tags/preview` 返回的组合订阅成员变动与连带分享影响。
nonisolated struct TagCollectionImpact: Codable, Equatable, Hashable, Sendable {
  let name: String
  let added: [String]
  let removed: [String]
  let shares: [String]
}

/// 后端 `POST /api/tags/preview` 返回的影响范围（同时作为 `expectedImpact` 透传至变更接口）。
nonisolated struct TagImpact: Codable, Equatable, Hashable, Sendable {
  let items: [TagImpactItem]
  let collections: [TagCollectionImpact]

  /// 涉及 `subscriptionTags` 变更的组合订阅条目数量。
  var subscriptionTagReferenceCount: Int {
    items.filter { $0.subscriptionTags == true }.count
  }

  /// 按后端模块作用域聚合受影响条目名称（保留后端返回顺序）。
  var groupedItems: [(scope: BackendTagScope, names: [String])] {
    var order: [BackendTagScope] = []
    var buckets: [BackendTagScope: [String]] = [:]
    for item in items {
      if buckets[item.scope] == nil {
        order.append(item.scope)
        buckets[item.scope] = []
      }
      buckets[item.scope]?.append(item.name)
    }
    return order.compactMap { scope in
      guard let names = buckets[scope] else { return nil }
      return (scope: scope, names: names)
    }
  }
}

/// 后端 `/api/tags/{rename|merge|delete}` 返回的各作用域更新计数。
nonisolated struct TagMutationUpdatedCounts: Codable, Equatable, Hashable, Sendable {
  let subs: Int
  let collections: Int
  let subscriptionTags: Int
  let shares: Int
  let files: Int
  let artifacts: Int

  init(
    subs: Int = 0,
    collections: Int = 0,
    subscriptionTags: Int = 0,
    shares: Int = 0,
    files: Int = 0,
    artifacts: Int = 0
  ) {
    self.subs = subs
    self.collections = collections
    self.subscriptionTags = subscriptionTags
    self.shares = shares
    self.files = files
    self.artifacts = artifacts
  }
}

/// 后端 `/api/tags/{rename|merge|delete}` 响应模型。
nonisolated struct TagMutationResponse: Codable, Equatable, Sendable {
  let action: String
  let from: String?
  let to: String?
  let sources: [String]?
  let target: String?
  let tags: [String]?
  let scopes: [BackendTagScope]
  let updatedCounts: TagMutationUpdatedCounts
  let totalUpdated: Int
  let tagOrder: [String]
  let customTags: [String]
}

/// 后端 `POST /api/tags/order` 响应模型。
nonisolated struct TagOrderResponse: Codable, Equatable, Sendable {
  let tagOrder: [String]
}

/// Sub-Store >= 2.46.0 `/api/tags*` 原子标签接口服务封装。
struct TagService: Sendable {
  let client: any APIClient

  func getSummary(baseURL: URL) async throws -> TagSummaryResponse {
    try await client.send(
      .envelope(pathSegments: ["api", "tags"]),
      baseURL: baseURL
    )
  }

  func createTag(name: String, baseURL: URL) async throws -> TagCreateResponse {
    let body = try JSONEncoder().encode(CreateTagRequest(name: name))
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags"],
        body: body
      ),
      baseURL: baseURL
    )
  }

  func preview(
    _ mutation: TagMutation,
    scopes: [BackendTagScope]? = nil,
    baseURL: URL
  ) async throws -> TagImpact {
    let body = try JSONEncoder().encode(
      PreviewTagRequest(mutation: mutation, scopes: scopes)
    )
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags", "preview"],
        body: body
      ),
      baseURL: baseURL
    )
  }

  func rename(
    from: String,
    to: String,
    scopes: [BackendTagScope]? = nil,
    expectedImpact: TagImpact? = nil,
    baseURL: URL
  ) async throws -> TagMutationResponse {
    let body = try JSONEncoder().encode(
      RenameTagRequest(
        from: from,
        to: to,
        scopes: scopes,
        expectedImpact: expectedImpact
      )
    )
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags", "rename"],
        body: body
      ),
      baseURL: baseURL
    )
  }

  func merge(
    sources: [String],
    target: String,
    scopes: [BackendTagScope]? = nil,
    expectedImpact: TagImpact? = nil,
    baseURL: URL
  ) async throws -> TagMutationResponse {
    let body = try JSONEncoder().encode(
      MergeTagRequest(
        sources: sources,
        target: target,
        scopes: scopes,
        expectedImpact: expectedImpact
      )
    )
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags", "merge"],
        body: body
      ),
      baseURL: baseURL
    )
  }

  func delete(
    tags: [String],
    scopes: [BackendTagScope]? = nil,
    expectedImpact: TagImpact? = nil,
    baseURL: URL
  ) async throws -> TagMutationResponse {
    let body = try JSONEncoder().encode(
      DeleteTagRequest(
        tags: tags,
        scopes: scopes,
        expectedImpact: expectedImpact
      )
    )
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags", "delete"],
        body: body
      ),
      baseURL: baseURL
    )
  }

  func mutate(
    _ mutation: TagMutation,
    scopes: [BackendTagScope]? = nil,
    expectedImpact: TagImpact? = nil,
    baseURL: URL
  ) async throws -> TagMutationResponse {
    switch mutation {
    case .rename(let from, let to):
      try await rename(
        from: from,
        to: to,
        scopes: scopes,
        expectedImpact: expectedImpact,
        baseURL: baseURL
      )
    case .merge(let sources, let target):
      try await merge(
        sources: sources,
        target: target,
        scopes: scopes,
        expectedImpact: expectedImpact,
        baseURL: baseURL
      )
    case .delete(let tags):
      try await delete(
        tags: tags,
        scopes: scopes,
        expectedImpact: expectedImpact,
        baseURL: baseURL
      )
    }
  }

  func updateOrder(tagOrder: [String], baseURL: URL) async throws -> TagOrderResponse {
    let body = try JSONEncoder().encode(UpdateTagOrderRequest(tagOrder: tagOrder))
    return try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "tags", "order"],
        body: body
      ),
      baseURL: baseURL
    )
  }
}

// MARK: - 精确协议请求体

private struct CreateTagRequest: Encodable {
  let name: String
}

private struct PreviewTagRequest: Encodable {
  let action: String
  let from: String?
  let to: String?
  let sources: [String]?
  let target: String?
  let tags: [String]?
  let scopes: [BackendTagScope]?

  init(mutation: TagMutation, scopes: [BackendTagScope]?) {
    self.action = mutation.actionName
    self.scopes = scopes
    switch mutation {
    case .rename(let from, let to):
      self.from = from
      self.to = to
      self.sources = nil
      self.target = nil
      self.tags = nil
    case .merge(let sources, let target):
      self.from = nil
      self.to = nil
      self.sources = sources
      self.target = target
      self.tags = nil
    case .delete(let tags):
      self.from = nil
      self.to = nil
      self.sources = nil
      self.target = nil
      self.tags = tags
    }
  }

  enum CodingKeys: String, CodingKey {
    case action, from, to, sources, target, tags, scopes
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(action, forKey: .action)
    try container.encodeIfPresent(from, forKey: .from)
    try container.encodeIfPresent(to, forKey: .to)
    try container.encodeIfPresent(sources, forKey: .sources)
    try container.encodeIfPresent(target, forKey: .target)
    try container.encodeIfPresent(tags, forKey: .tags)
    try container.encodeIfPresent(scopes, forKey: .scopes)
  }
}

private struct RenameTagRequest: Encodable {
  let from: String
  let to: String
  let scopes: [BackendTagScope]?
  let expectedImpact: TagImpact?

  enum CodingKeys: String, CodingKey {
    case from, to, scopes, expectedImpact
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(from, forKey: .from)
    try container.encode(to, forKey: .to)
    try container.encodeIfPresent(scopes, forKey: .scopes)
    try container.encodeIfPresent(expectedImpact, forKey: .expectedImpact)
  }
}

private struct MergeTagRequest: Encodable {
  let sources: [String]
  let target: String
  let scopes: [BackendTagScope]?
  let expectedImpact: TagImpact?

  enum CodingKeys: String, CodingKey {
    case sources, target, scopes, expectedImpact
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(sources, forKey: .sources)
    try container.encode(target, forKey: .target)
    try container.encodeIfPresent(scopes, forKey: .scopes)
    try container.encodeIfPresent(expectedImpact, forKey: .expectedImpact)
  }
}

private struct DeleteTagRequest: Encodable {
  let tags: [String]
  let scopes: [BackendTagScope]?
  let expectedImpact: TagImpact?

  enum CodingKeys: String, CodingKey {
    case tags, scopes, expectedImpact
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(tags, forKey: .tags)
    try container.encodeIfPresent(scopes, forKey: .scopes)
    try container.encodeIfPresent(expectedImpact, forKey: .expectedImpact)
  }
}

private struct UpdateTagOrderRequest: Encodable {
  let tagOrder: [String]
}

// MARK: - 结构化错误识别

extension NetworkError {
  /// 后端乐观校验发现受影响条目或组合订阅成员已变化（`TAG_IMPACT_CHANGED`）。
  var isTagImpactChanged: Bool {
    if case .business(let body) = self {
      return body.code == "TAG_IMPACT_CHANGED"
    }
    return false
  }

  /// 后端拒绝创建重复标签（`DUPLICATE_TAG`）。
  var isDuplicateTag: Bool {
    if case .business(let body) = self {
      return body.code == "DUPLICATE_TAG"
    }
    return false
  }

  /// 目标后端缺少 `/api/tags*` 端点（HTTP 404 / 405）。
  var isLegacyTagEndpointUnavailable: Bool {
    if case .httpStatus(let code, _) = self {
      return code == 404 || code == 405
    }
    return false
  }
}
