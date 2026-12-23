import Foundation

struct BackendProfile: Identifiable, Hashable, Sendable {
  let id: UUID
  var name: String
  var baseURL: URL
  var shareBaseURL: URL? = nil
  let createdAt: Date

  var usesInsecureHTTP: Bool {
    baseURL.scheme?.lowercased() == "http"
  }

  static func normalizedURL(from input: String) throws -> URL {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      throw BackendProfileError.emptyURL
    }

    let candidate: String
    if trimmed.hasPrefix("/") {
      candidate = "https://sub.store\(trimmed)"
    } else if trimmed.contains("://") {
      candidate = trimmed
    } else {
      candidate = "https://\(trimmed)"
    }

    guard var components = URLComponents(string: candidate),
      let scheme = components.scheme?.lowercased(),
      ["http", "https"].contains(scheme),
      components.host?.isEmpty == false
    else {
      throw BackendProfileError.invalidURL
    }

    components.scheme = scheme
    if components.path.count > 1 {
      components.path = components.path.replacingOccurrences(
        of: "/+$",
        with: "",
        options: .regularExpression
      )
    }
    components.query = nil
    components.fragment = nil

    guard let url = components.url else {
      throw BackendProfileError.invalidURL
    }
    return url
  }

  static func magicPath(from input: String) throws -> String {
    let url = try normalizedURL(from: input)
    guard let host = url.host else {
      throw BackendProfileError.invalidURL
    }
    let path = url.path == "/" ? "" : url.path
    if host == "sub.store" {
      return path.isEmpty ? "/" : path
    }
    let port = url.port.map { ":\($0)" } ?? ""
    return "\(host)\(port)\(path)"
  }
}

enum BackendProfileError: Error, LocalizedError, Sendable, Equatable {
  case emptyURL
  case invalidURL
  case persistenceFailed

  var errorDescription: String? {
    switch self {
    case .emptyURL:
      L10n.tr("请输入后端地址")
    case .invalidURL:
      L10n.tr("请输入有效的 HTTP 或 HTTPS 后端地址")
    case .persistenceFailed:
      L10n.tr("后端配置保存失败")
    }
  }
}
