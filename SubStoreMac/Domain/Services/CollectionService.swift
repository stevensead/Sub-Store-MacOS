import Foundation

struct CollectionService: Sendable {
  let client: any APIClient

  func list(baseURL: URL) async throws -> [Collection] {
    try await client.send(
      .envelope(pathSegments: ["api", "collections"]),
      baseURL: baseURL
    )
  }

  func detail(name: String, baseURL: URL) async throws -> Collection {
    try await client.send(
      .envelope(pathSegments: ["api", "collection", name]),
      baseURL: baseURL
    )
  }

  func create(_ draft: SubscriptionDraft, baseURL: URL) async throws -> Collection {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "collections"],
        body: try JSONEncoder().encode(CollectionCreateRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func update(_ draft: SubscriptionDraft, baseURL: URL) async throws -> Collection {
    guard let originalName = draft.originalName else {
      return try await create(draft, baseURL: baseURL)
    }
    return try await client.send(
      .envelope(
        method: .patch,
        pathSegments: ["api", "collection", originalName],
        body: try JSONEncoder().encode(CollectionPatchRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func delete(name: String, mode: DeleteMode, baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .delete,
        pathSegments: ["api", "collection", name],
        queryItems: [URLQueryItem(name: "mode", value: mode.rawValue)]
      ),
      baseURL: baseURL
    )
  }

  func sort(names: [String], baseURL: URL) async throws -> [Collection] {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "sort", "collections"],
        body: try JSONEncoder().encode(names)
      ),
      baseURL: baseURL
    )
  }

  func download(
    name: String,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init(),
    baseURL: URL
  ) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["download", "collection", name],
        queryItems: options.queryItems(for: target)
      ),
      baseURL: baseURL
    )
  }

  func exportDefinition(name: String, baseURL: URL) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["api", "collection", name],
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
        pathSegments: ["api", "preview", "collection"],
        body: try JSONEncoder().encode(CollectionCreateRequest(draft: draft)),
        timeout: 60
      ),
      baseURL: baseURL
    )
  }
}
