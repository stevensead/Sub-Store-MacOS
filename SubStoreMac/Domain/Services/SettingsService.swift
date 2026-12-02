import Foundation

struct SettingsService: Sendable {
  let client: any APIClient

  func get(baseURL: URL) async throws -> RemoteSettings {
    try await client.send(
      .envelope(pathSegments: ["api", "settings"]),
      baseURL: baseURL
    )
  }

  func update(
    _ values: [String: JSONValue],
    baseURL: URL
  ) async throws -> RemoteSettings {
    try await client.send(
      .envelope(
        method: .patch,
        pathSegments: ["api", "settings"],
        body: try JSONEncoder().encode(SettingsPatch(values: values))
      ),
      baseURL: baseURL
    )
  }

  func syncGist(
    action: GistSyncAction,
    keep: [String] = [],
    encode: GistUploadMode? = nil,
    tokenStrategy: GistDownloadTokenStrategy? = nil,
    baseURL: URL
  ) async throws {
    var query = [URLQueryItem(name: "action", value: action.rawValue)]
    if !keep.isEmpty {
      query.append(URLQueryItem(name: "keep", value: keep.joined(separator: ",")))
    }
    if let encode {
      query.append(URLQueryItem(name: "encode", value: encode.rawValue))
    }
    if let tokenStrategy, tokenStrategy != .ask {
      query.append(URLQueryItem(name: "tokenStrategy", value: tokenStrategy.rawValue))
    }
    _ = try await client.send(
      .emptyEnvelope(
        method: .get,
        pathSegments: ["api", "utils", "backup"],
        queryItems: query,
        timeout: 120
      ),
      baseURL: baseURL
    )
  }

  func downloadStorage(baseURL: URL) async throws -> DownloadedFile {
    try await client.send(
      .downloadedFile(
        pathSegments: ["api", "storage"],
        timeout: 120
      ),
      baseURL: baseURL
    )
  }

  func restoreStorage(content: String, baseURL: URL) async throws {
    let body = try JSONEncoder().encode(StorageRestoreRequest(content: content))
    _ = try await client.send(
      .emptyEnvelope(
        method: .post,
        pathSegments: ["api", "storage"],
        body: body,
        timeout: 120
      ),
      baseURL: baseURL
    )
  }

  func refresh(baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(
        method: .get,
        pathSegments: ["api", "utils", "refresh"],
        timeout: 60
      ),
      baseURL: baseURL
    )
  }
}

enum GistSyncAction: String, Sendable {
  case upload
  case download
}

private struct StorageRestoreRequest: Encodable {
  let content: String
}
