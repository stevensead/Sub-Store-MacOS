import Foundation

struct ArchiveService: Sendable {
  let client: any APIClient

  func list(baseURL: URL) async throws -> [ArchiveEntry] {
    try await client.send(
      .envelope(pathSegments: ["api", "archives"]),
      baseURL: baseURL
    )
  }

  func detail(id: String, baseURL: URL) async throws -> ArchiveEntry {
    try await client.send(
      .envelope(pathSegments: ["api", "archives", id]),
      baseURL: baseURL
    )
  }

  func restore(id: String, baseURL: URL) async throws -> JSONValue {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "archives", id, "restore"]
      ),
      baseURL: baseURL
    )
  }

  func delete(id: String, baseURL: URL) async throws -> ArchiveEntry {
    try await client.send(
      .envelope(
        method: .delete,
        pathSegments: ["api", "archives", id]
      ),
      baseURL: baseURL
    )
  }

  func sort(ids: [String], baseURL: URL) async throws -> [ArchiveEntry] {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "sort", "archives"],
        body: try JSONEncoder().encode(ids)
      ),
      baseURL: baseURL
    )
  }
}
