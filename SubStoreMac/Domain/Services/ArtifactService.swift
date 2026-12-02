import Foundation

struct ArtifactService: Sendable {
  let client: any APIClient

  func list(baseURL: URL) async throws -> [Artifact] {
    try await client.send(
      .envelope(pathSegments: ["api", "artifacts"]),
      baseURL: baseURL
    )
  }

  func detail(name: String, baseURL: URL) async throws -> Artifact {
    try await client.send(
      .envelope(pathSegments: ["api", "artifact", name]),
      baseURL: baseURL
    )
  }

  func create(_ draft: ArtifactDraft, baseURL: URL) async throws -> Artifact {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "artifacts"],
        body: try JSONEncoder().encode(ArtifactWriteRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func update(_ draft: ArtifactDraft, baseURL: URL) async throws -> Artifact {
    guard let originalName = draft.originalName else {
      return try await create(draft, baseURL: baseURL)
    }
    return try await client.send(
      .envelope(
        method: .patch,
        pathSegments: ["api", "artifact", originalName],
        body: try JSONEncoder().encode(ArtifactWriteRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func delete(
    name: String,
    mode: DeleteMode,
    baseURL: URL
  ) async throws -> ArtifactDeletionResult {
    try await client.send(
      .envelope(
        method: .delete,
        pathSegments: ["api", "artifact", name],
        queryItems: [URLQueryItem(name: "mode", value: mode.rawValue)]
      ),
      baseURL: baseURL
    )
  }

  func sort(names: [String], baseURL: URL) async throws -> [Artifact] {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "sort", "artifacts"],
        body: try JSONEncoder().encode(names)
      ),
      baseURL: baseURL
    )
  }

  func syncOne(name: String, baseURL: URL) async throws -> Artifact {
    try await client.send(
      .envelope(
        pathSegments: ["api", "sync", "artifact", name],
        timeout: 120
      ),
      baseURL: baseURL
    )
  }

  func syncAll(baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .get,
        pathSegments: ["api", "sync", "artifacts"],
        timeout: 180
      ),
      baseURL: baseURL
    )
  }

  func restore(baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .get,
        pathSegments: ["api", "artifacts", "restore"],
        timeout: 120
      ),
      baseURL: baseURL
    )
  }
}
