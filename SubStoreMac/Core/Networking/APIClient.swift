import Foundation
import OSLog

protocol APIClient: Sendable {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response
}

actor URLSessionAPIClient: APIClient {
  private let session: URLSession
  private let logger = Logger(subsystem: "org.substore.SubStoreMac", category: "network")

  init(session: URLSession = .shared) {
    self.session = session
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let request = try makeRequest(endpoint, baseURL: baseURL)
    logger.debug(
      "开始请求 \(endpoint.method.rawValue, privacy: .public) \(baseURL.host ?? "unknown", privacy: .private)"
    )

    do {
      let (data, response) = try await session.data(for: request)
      guard let httpResponse = response as? HTTPURLResponse else {
        throw NetworkError.invalidResponse
      }
      return try endpoint.decode(data, httpResponse)
    } catch is CancellationError {
      throw NetworkError.canceled
    } catch let error as NetworkError {
      throw error
    } catch let error as URLError {
      switch error.code {
      case .cancelled:
        throw NetworkError.canceled
      case .timedOut:
        throw NetworkError.timedOut
      default:
        throw NetworkError.transport(code: error.code)
      }
    } catch {
      throw NetworkError.invalidResponse
    }
  }

  private func makeRequest<Response>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) throws -> URLRequest {
    guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
      let scheme = components.scheme,
      ["http", "https"].contains(scheme.lowercased()),
      components.host != nil
    else {
      throw NetworkError.invalidBaseURL
    }

    var url = components.url
    for segment in endpoint.pathSegments {
      url = url?.appending(path: segment, directoryHint: .notDirectory)
    }

    guard let pathURL = url else {
      throw NetworkError.invalidBaseURL
    }

    components = URLComponents(url: pathURL, resolvingAgainstBaseURL: false) ?? components
    components.queryItems = endpoint.queryItems.isEmpty ? nil : endpoint.queryItems

    guard let finalURL = components.url else {
      throw NetworkError.invalidBaseURL
    }

    var request = URLRequest(url: finalURL, timeoutInterval: endpoint.timeout)
    request.httpMethod = endpoint.method.rawValue
    request.httpBody = endpoint.body
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if endpoint.body != nil {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }
}
