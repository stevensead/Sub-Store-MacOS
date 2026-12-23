import Foundation

struct SubscriptionService: Sendable {
  let client: any APIClient

  func list(baseURL: URL) async throws -> [Subscription] {
    try await client.send(
      .envelope(pathSegments: ["api", "subs"]),
      baseURL: baseURL
    )
  }

  func detail(name: String, baseURL: URL) async throws -> Subscription {
    try await client.send(
      .envelope(pathSegments: ["api", "sub", name]),
      baseURL: baseURL
    )
  }

  func create(_ draft: SubscriptionDraft, baseURL: URL) async throws -> Subscription {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "subs"],
        body: try JSONEncoder().encode(SubscriptionCreateRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func update(_ draft: SubscriptionDraft, baseURL: URL) async throws -> Subscription {
    guard let originalName = draft.originalName else {
      return try await create(draft, baseURL: baseURL)
    }
    return try await client.send(
      .envelope(
        method: .patch,
        pathSegments: ["api", "sub", originalName],
        body: try JSONEncoder().encode(SubscriptionPatchRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func delete(name: String, mode: DeleteMode, baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .delete,
        pathSegments: ["api", "sub", name],
        queryItems: [URLQueryItem(name: "mode", value: mode.rawValue)]
      ),
      baseURL: baseURL
    )
  }

  func sort(names: [String], baseURL: URL) async throws -> [Subscription] {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "sort", "subs"],
        body: try JSONEncoder().encode(names)
      ),
      baseURL: baseURL
    )
  }

  func flow(name: String, baseURL: URL) async throws -> SubscriptionFlow? {
    do {
      return try await client.send(
        .envelope(pathSegments: ["api", "sub", "flow", name], timeout: 20),
        baseURL: baseURL
      )
    } catch NetworkError.business(let error) where error.code == "NO_FLOW_INFO" {
      return nil
    }
  }

  func download(
    name: String,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init(),
    baseURL: URL
  ) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["download", name],
        queryItems: options.queryItems(for: target)
      ),
      baseURL: baseURL
    )
  }

  func exportDefinition(name: String, baseURL: URL) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["api", "sub", name],
        queryItems: [URLQueryItem(name: "raw", value: "1")]
      ),
      baseURL: baseURL
    )
  }

  func preview(_ draft: SubscriptionDraft, baseURL: URL) async throws
    -> SubscriptionPreviewResult
  {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "preview", "sub"],
        body: try JSONEncoder().encode(SubscriptionCreateRequest(draft: draft)),
        timeout: 60
      ),
      baseURL: baseURL
    )
  }

  func nodeInfo(_ node: JSONValue, baseURL: URL) async throws -> NodeInfoResult {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "utils", "node-info"],
        queryItems: [URLQueryItem(name: "lang", value: AppLocalization.nodeInfoLanguageQueryValue)],
        body: try JSONEncoder().encode(node),
        timeout: 60
      ),
      baseURL: baseURL
    )
  }
}

enum DeleteMode: String, Sendable {
  case archive
  case permanent
}
