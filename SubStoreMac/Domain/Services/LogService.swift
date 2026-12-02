import Foundation

struct LogService: Sendable {
  let client: any APIClient

  func list(
    limit: Int = 200,
    keyword: String = "",
    regex: Bool = false,
    ignoreCase: Bool = true,
    baseURL: URL
  ) async throws -> BackendLogPage {
    var query = [
      URLQueryItem(name: "limit", value: String(limit)),
      URLQueryItem(name: "regex", value: String(regex)),
      URLQueryItem(name: "ignoreCase", value: String(ignoreCase)),
    ]
    if !keyword.isEmpty {
      query.append(URLQueryItem(name: "keyword", value: keyword))
    }
    return try await client.send(
      .envelope(pathSegments: ["api", "logs"], queryItems: query),
      baseURL: baseURL
    )
  }

  func clear(baseURL: URL) async throws {
    _ = try await client.send(
      .emptyEnvelope(method: .delete, pathSegments: ["api", "logs"]),
      baseURL: baseURL
    )
  }
}
