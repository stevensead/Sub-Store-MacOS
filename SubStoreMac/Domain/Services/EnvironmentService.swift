import Foundation

struct EnvironmentService: Sendable {
  let client: any APIClient

  func probe(baseURL: URL) async throws -> BackendEnvironment {
    let endpoint = Endpoint<BackendEnvironment>.envelope(
      pathSegments: ["api", "utils", "env"],
      queryItems: [URLQueryItem(name: "share", value: "true")],
      timeout: 15
    )
    let environment = try await client.send(endpoint, baseURL: baseURL)

    guard !environment.backend.isEmpty else {
      throw NetworkError.missingData
    }
    return environment
  }

  func refresh(baseURL: URL) async throws {
    let endpoint = Endpoint<EmptyResponse>(
      method: .get,
      pathSegments: ["api", "utils", "refresh"]
    ) { data, response in
      guard (200..<300).contains(response.statusCode) else {
        throw NetworkError.httpStatus(
          code: response.statusCode,
          message: String(data: data, encoding: .utf8)
        )
      }

      if data.isEmpty {
        return EmptyResponse()
      }
      let envelope = try JSONDecoder().decode(APIEnvelope<JSONValue>.self, from: data)
      guard envelope.status == "success" else {
        if let error = envelope.error {
          throw NetworkError.business(error)
        }
        throw NetworkError.invalidResponse
      }
      return EmptyResponse()
    }
    _ = try await client.send(endpoint, baseURL: baseURL)
  }

  /// 刷新后端缓存（`GET /api/utils/refresh`）。
  func refreshCache(baseURL: URL) async throws {
    try await refresh(baseURL: baseURL)
  }
}
