import Foundation

struct AgeService: Sendable {
  let client: any APIClient

  func generateKeyPair(
    type: AgeKeyType,
    baseURL: URL
  ) async throws -> AgeKeyPair {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "utils", "age", "key-pair"],
        body: try JSONEncoder().encode(AgeKeyTypeRequest(type: type.rawValue))
      ),
      baseURL: baseURL
    )
  }

  func derivePublicKey(
    secretKey: String,
    baseURL: URL
  ) async throws -> AgePublicKey {
    try await client.send(
      .envelope(
        method: .post,
        pathSegments: ["api", "utils", "age", "public-key"],
        body: try JSONEncoder().encode(AgeSecretKeyRequest(secretKey: secretKey))
      ),
      baseURL: baseURL
    )
  }
}

enum AgeKeyType: String, CaseIterable, Identifiable, Sendable {
  case x25519
  case mlkem768X25519 = "mlkem768-x25519"

  var id: Self { self }
  var title: String {
    switch self {
    case .x25519: "X25519"
    case .mlkem768X25519: "ML-KEM-768 + X25519"
    }
  }
}

struct AgeKeyPair: Codable, Equatable, Sendable {
  let type: String
  let secretKey: String
  let publicKey: String

  enum CodingKeys: String, CodingKey {
    case type
    case secretKey = "age-secret-key"
    case publicKey = "age-public-key"
  }
}

struct AgePublicKey: Codable, Equatable, Sendable {
  let publicKey: String

  enum CodingKeys: String, CodingKey {
    case publicKey = "age-public-key"
  }
}

private struct AgeKeyTypeRequest: Encodable {
  let type: String
}

private struct AgeSecretKeyRequest: Encodable {
  let secretKey: String

  enum CodingKeys: String, CodingKey {
    case secretKey = "age-secret-key"
  }
}
