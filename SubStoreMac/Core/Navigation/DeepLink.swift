import Foundation

enum DeepLinkTarget: Equatable, Sendable {
  case connect(api: String?, magicPath: String?, shareBaseURL: String?, sourceOrigin: URL?)
  case section(AppSection)
  case settings
  case subscription(String)
  case collection(String)
  case file(String)
  case artifact(String)
  case share(type: ShareResourceType?, name: String?, token: String?)
  case importedFile(URL, ResourceImportKind)
}

enum DeepLinkError: Error, Equatable, LocalizedError {
  case unsupportedScheme
  case missingResourceName
  case unsupportedPath

  var errorDescription: String? {
    switch self {
    case .unsupportedScheme:
      L10n.tr("此链接不是 Sub Store 支持的链接")
    case .missingResourceName:
      L10n.tr("链接缺少资源名称")
    case .unsupportedPath:
      L10n.tr("找不到链接指定的页面或资源")
    }
  }
}

enum DeepLinkParser {
  static func parse(_ url: URL) throws -> DeepLinkTarget {
    if url.isFileURL {
      let access = url.startAccessingSecurityScopedResource()
      defer {
        if access { url.stopAccessingSecurityScopedResource() }
      }
      let data = (try? Data(contentsOf: url)) ?? Data()
      let kind = ResourceImportClassifier.classify(
        data: data,
        filename: url.lastPathComponent
      )
      return .importedFile(url, kind)
    }

    guard let scheme = url.scheme?.lowercased(),
      ["substore", "http", "https"].contains(scheme)
    else {
      throw DeepLinkError.unsupportedScheme
    }

    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    var query: [String: String?] = [:]
    for item in components?.queryItems ?? [] {
      query[item.name.lowercased()] = item.value
    }
    let pathParts = url.path.split(separator: "/").map(String.init)
    let route: String
    let resourceParts: [String]

    if scheme == "substore" {
      route = (url.host ?? pathParts.first ?? "").lowercased()
      resourceParts = url.host == nil ? Array(pathParts.dropFirst()) : pathParts
    } else {
      route = (pathParts.first ?? "").lowercased()
      resourceParts = Array(pathParts.dropFirst())
    }

    if route.isEmpty, query["api"] != nil || query["magicpath"] != nil {
      return connectTarget(query: query, url: url, scheme: scheme)
    }

    switch route {
    case "connect", "connection":
      return connectTarget(query: query, url: url, scheme: scheme)
    case "subscriptions":
      return resourceParts.first.map(DeepLinkTarget.subscription) ?? .section(.subscriptions)
    case "collections":
      return .collection(try requiredName(resourceParts))
    case "files":
      return resourceParts.first.map(DeepLinkTarget.file) ?? .section(.files)
    case "artifacts", "sync":
      return resourceParts.first.map(DeepLinkTarget.artifact) ?? .section(.artifacts)
    case "shares":
      return .section(.shares)
    case "share":
      let type = resourceParts.first.map(shareType)
      let name = resourceParts.dropFirst().first ?? query["name"] ?? nil
      return .share(type: type, name: name, token: query["token"] ?? nil)
    case "archives":
      return .section(.archives)
    case "logs":
      return .section(.logs)
    case "age", "agekeys", "age-keys":
      return .section(.ageKeys)
    case "icons", "iconlibrary", "icon-library":
      return .section(.iconLibrary)
    case "settings":
      return .settings
    default:
      throw DeepLinkError.unsupportedPath
    }
  }

  private static func connectTarget(
    query: [String: String?],
    url: URL,
    scheme: String
  ) -> DeepLinkTarget {
    let origin: URL?
    if ["http", "https"].contains(scheme), let host = url.host {
      var originComponents = URLComponents()
      originComponents.scheme = scheme
      originComponents.host = host
      originComponents.port = url.port
      origin = originComponents.url
    } else {
      origin = nil
    }
    return .connect(
      api: query["api"] ?? nil,
      magicPath: query["magicpath"] ?? nil,
      shareBaseURL: query["sharebaseurl"] ?? nil,
      sourceOrigin: origin
    )
  }

  private static func requiredName(_ parts: [String]) throws -> String {
    guard let name = parts.first, !name.isEmpty else {
      throw DeepLinkError.missingResourceName
    }
    return name
  }

  private static func shareType(_ value: String) -> ShareResourceType {
    switch value {
    case "sub": .subscription
    case "col": .collection
    case "file": .file
    default: .unknown(value)
    }
  }
}
