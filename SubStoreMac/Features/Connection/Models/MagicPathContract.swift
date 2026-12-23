import Foundation

enum MagicPathInputType: Equatable, Sendable {
  case path
  case host
  case fullURL

  var title: String {
    switch self {
    case .path: L10n.tr("路径前缀")
    case .host: L10n.tr("主机与路径")
    case .fullURL: L10n.tr("完整 URL")
    }
  }
}

struct MagicPathPreview: Equatable, Sendable {
  let type: MagicPathInputType
  let url: URL

  var usesInsecureHTTP: Bool {
    url.scheme?.lowercased() == "http"
  }
}

enum MagicPathContract {
  static func preview(for input: String) throws -> MagicPathPreview {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else {
      throw MagicPathError.empty
    }

    if value.contains("://") {
      return MagicPathPreview(
        type: .fullURL,
        url: try normalizedURL(from: value)
      )
    }

    let firstComponent = value.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
    if looksLikeIPv4Address(firstComponent), !isIPv4Address(firstComponent) {
      throw MagicPathError.invalid
    }
    if requiresPort(firstComponent) {
      throw MagicPathError.portRequired
    }

    if isHostWithPort(firstComponent) {
      return MagicPathPreview(
        type: .host,
        url: try normalizedURL(from: "http://\(value)")
      )
    }
    if firstComponent.contains(":") {
      throw MagicPathError.invalid
    }

    let path = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !path.isEmpty else {
      return MagicPathPreview(
        type: .path,
        url: try normalizedURL(from: "/")
      )
    }
    return MagicPathPreview(
      type: .path,
      url: try normalizedURL(from: "/\(path)")
    )
  }

  private static func requiresPort(_ value: String) -> Bool {
    value == "localhost" || isIPv4Address(value)
  }

  private static func isHostWithPort(_ value: String) -> Bool {
    guard let components = URLComponents(string: "http://\(value)"),
      let host = components.host,
      !host.isEmpty,
      components.port != nil
    else {
      return false
    }
    if looksLikeIPv4Address(host), !isIPv4Address(host) {
      return false
    }
    return true
  }

  private static func isIPv4Address(_ value: String) -> Bool {
    let parts = value.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    return parts.allSatisfy { part in
      guard let number = Int(part) else { return false }
      return (0...255).contains(number)
    }
  }

  private static func looksLikeIPv4Address(_ value: String) -> Bool {
    let parts = value.split(separator: ".", omittingEmptySubsequences: false)
    return parts.count == 4 && parts.allSatisfy { Int($0) != nil }
  }

  private static func normalizedURL(from value: String) throws -> URL {
    do {
      return try BackendProfile.normalizedURL(from: value)
    } catch BackendProfileError.emptyURL {
      throw MagicPathError.empty
    } catch {
      throw MagicPathError.invalid
    }
  }
}

enum MagicPathError: LocalizedError, Equatable, Sendable {
  case empty
  case invalid
  case portRequired

  var errorDescription: String? {
    switch self {
    case .empty:
      L10n.tr("请输入后端路径或地址")
    case .invalid:
      L10n.tr("请输入有效的路径、主机与端口或 HTTP／HTTPS URL")
    case .portRequired:
      L10n.tr("IP 地址和 localhost 必须指定端口")
    }
  }
}
