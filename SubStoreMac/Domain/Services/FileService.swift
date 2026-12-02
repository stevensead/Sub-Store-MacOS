import Foundation

struct FileService: Sendable {
  let client: any APIClient

  func summaries(baseURL: URL) async throws -> [FileDefinition] {
    try await client.send(
      .envelope(pathSegments: ["api", "files"]),
      baseURL: baseURL
    )
  }

  func detail(name: String, baseURL: URL) async throws -> FileDefinition {
    try await client.send(
      .envelope(pathSegments: ["api", "wholeFile", name]),
      baseURL: baseURL
    )
  }

  func create(_ draft: FileDraft, baseURL: URL) async throws -> FileDefinition {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "files"],
        body: try JSONEncoder().encode(FileWriteRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func update(_ draft: FileDraft, baseURL: URL) async throws -> FileDefinition {
    guard let originalName = draft.originalName else {
      return try await create(draft, baseURL: baseURL)
    }
    return try await client.send(
      .envelope(
        method: .patch,
        pathSegments: ["api", "file", originalName],
        body: try JSONEncoder().encode(FileWriteRequest(draft: draft))
      ),
      baseURL: baseURL
    )
  }

  func delete(name: String, mode: DeleteMode, baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .delete,
        pathSegments: ["api", "file", name],
        queryItems: [URLQueryItem(name: "mode", value: mode.rawValue)]
      ),
      baseURL: baseURL
    )
  }

  func sort(names: [String], baseURL: URL) async throws -> [FileDefinition] {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "sort", "files"],
        body: try JSONEncoder().encode(names)
      ),
      baseURL: baseURL
    )
  }

  func preview(_ draft: FileDraft, baseURL: URL) async throws -> FilePreviewResult {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "preview", "file"],
        body: try JSONEncoder().encode(FileWriteRequest(draft: draft)),
        timeout: 60
      ),
      baseURL: baseURL
    )
  }

  func processedContent(name: String, baseURL: URL) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(pathSegments: ["api", "file", name]),
      baseURL: baseURL
    )
  }

  func exportDefinition(name: String, baseURL: URL) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["api", "wholeFile", name],
        queryItems: [URLQueryItem(name: "raw", value: "1")]
      ),
      baseURL: baseURL
    )
  }
}
