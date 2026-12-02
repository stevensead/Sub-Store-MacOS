import Foundation

struct APIErrorBody: Codable, Error, Sendable, Equatable {
  let code: String?
  let type: String?
  let message: String
  let details: String?
}

struct APIEnvelope<Value: Decodable & Sendable>: Decodable, Sendable {
  let status: String
  let data: Value?
  let error: APIErrorBody?
}

struct EmptyResponse: Decodable, Sendable, Equatable {}

struct DownloadedFile: Sendable, Equatable {
  let data: Data
  let suggestedFilename: String?
  let headers: [String: String]
}

enum HTTPMethod: String, Sendable {
  case get = "GET"
  case post = "POST"
  case put = "PUT"
  case patch = "PATCH"
  case delete = "DELETE"
}
