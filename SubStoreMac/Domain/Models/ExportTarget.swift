import Foundation

/// 严格对齐 Sub-Store v2.34.6 `PreviewPanel.vue` 的 14 个客户端导出目标。
nonisolated enum ExportTarget: String, CaseIterable, Identifiable, Hashable, Sendable {
  case universal = ""
  case stash = "Stash"
  case clashMeta = "ClashMeta"
  case egern = "Egern"
  case surfboard = "Surfboard"
  case surge = "Surge"
  case surgeMac = "SurgeMac"
  case loon = "Loon"
  case shadowrocket = "Shadowrocket"
  case qx = "QX"
  case singBox = "sing-box"
  case v2ray = "V2Ray"
  case uri = "URI"
  case json = "JSON"

  var id: Self { self }

  /// 面向用户的客户端显示名。
  var displayName: String {
    switch self {
    case .universal: L10n.tr("通用")
    case .stash: "Stash"
    case .clashMeta: "mihomo"
    case .egern: "Egern"
    case .surfboard: "Surfboard"
    case .surge: "Surge"
    case .surgeMac: "Surge Mac"
    case .loon: "Loon"
    case .shadowrocket: "Shadowrocket"
    case .qx: "Quantumult X"
    case .singBox: "sing-box"
    case .v2ray: "V2Ray"
    case .uri: "URI"
    case .json: "JSON"
    }
  }

  /// 辅助说明，便于快速辨别客户端输出格式。
  var subtitle: String {
    switch self {
    case .universal: L10n.tr("自动按请求 UA 匹配目标格式")
    case .stash: "Stash / Clash YAML"
    case .clashMeta: "Mihomo / Clash Meta YAML"
    case .egern: L10n.tr("Egern YAML 配置")
    case .surfboard: L10n.tr("Surfboard 配置")
    case .surge: L10n.tr("Surge iOS 节点列表")
    case .surgeMac: L10n.tr("Surge Mac 节点列表")
    case .loon: L10n.tr("Loon 节点订阅")
    case .shadowrocket: L10n.tr("小火箭 Base64 / URI")
    case .qx: L10n.tr("Quantumult X 节点格式")
    case .singBox: L10n.tr("sing-box JSON 出站配置")
    case .v2ray: L10n.tr("标准 Base64 节点列表")
    case .uri: L10n.tr("逐行明文节点 URI")
    case .json: L10n.tr("结构化内部节点 JSON")
    }
  }

  /// `Assets.xcassets/ClientIcons` 中对应的官方客户端图标资源名。
  var assetName: String {
    switch self {
    case .universal: "client_universal"
    case .stash: "client_stash"
    case .clashMeta: "client_clashmeta"
    case .egern: "client_egern"
    case .surfboard: "client_surfboard"
    case .surge: "client_surge"
    case .surgeMac: "client_surgemac"
    case .loon: "client_loon"
    case .shadowrocket: "client_shadowrocket"
    case .qx: "client_qx"
    case .singBox: "client_singbox"
    case .v2ray: "client_v2ray"
    case .uri: "client_uri"
    case .json: "client_json"
    }
  }

  /// SVG 单色线稿（URI / JSON）采用模板着色以适配浅色与深色模式，PNG 客户端图标完整保留原彩。
  var usesTemplateIcon: Bool {
    switch self {
    case .uri, .json:
      true
    default:
      false
    }
  }

  /// SF Symbol 图标名（当本地资源缺失时作为兜底）。
  var systemImage: String {
    switch self {
    case .universal: "sparkles"
    case .stash: "tray.full"
    case .clashMeta: "flame"
    case .egern: "hare"
    case .surfboard: "wind"
    case .surge: "bolt.fill"
    case .surgeMac: "desktopcomputer"
    case .loon: "paperplane.fill"
    case .shadowrocket: "airplane"
    case .qx: "atom"
    case .singBox: "shippingbox"
    case .v2ray: "globe"
    case .uri: "link"
    case .json: "curlybraces"
    }
  }

  /// 查询参数 `target` 的值；`.universal` 不传 `target`。
  var targetQueryValue: String? {
    rawValue.isEmpty ? nil : rawValue
  }

  /// 是否支持在 iOS 上通过 URL Scheme 一键拉起对应客户端导入。
  var supportsAppImport: Bool {
    switch self {
    case .stash, .clashMeta, .egern, .surge, .loon, .shadowrocket, .qx, .singBox:
      true
    case .universal, .surfboard, .surgeMac, .v2ray, .uri, .json:
      false
    }
  }
}

/// 订阅下载附加参数（持久化至 `AppPreferences`）。
nonisolated struct SubscriptionDownloadOptions: Equatable, Hashable, Sendable {
  var includeUnsupportedProxy: Bool
  var prettyYaml: Bool
  var noFlow: Bool
  var noCache: Bool

  init(
    includeUnsupportedProxy: Bool = false,
    prettyYaml: Bool = false,
    noFlow: Bool = false,
    noCache: Bool = false
  ) {
    self.includeUnsupportedProxy = includeUnsupportedProxy
    self.prettyYaml = prettyYaml
    self.noFlow = noFlow
    self.noCache = noCache
  }

  /// 生成请求查询参数数组（严格保持确定顺序，便于测试与缓存命中）。
  func queryItems(for target: ExportTarget) -> [URLQueryItem] {
    var items: [URLQueryItem] = []
    if let targetValue = target.targetQueryValue {
      items.append(URLQueryItem(name: "target", value: targetValue))
    }
    if includeUnsupportedProxy {
      items.append(URLQueryItem(name: "includeUnsupportedProxy", value: "1"))
    }
    if prettyYaml {
      items.append(URLQueryItem(name: "prettyYaml", value: "1"))
    }
    if noFlow {
      items.append(URLQueryItem(name: "noFlow", value: "1"))
    }
    if noCache {
      items.append(URLQueryItem(name: "noCache", value: "1"))
    }
    return items
  }
}

/// 订阅导出链接与主流代理客户端 URL Scheme 纯函数构造器。
nonisolated enum SubscriptionDownloadURLBuilder {
  /// 严格单路径段允许字符集（RFC 3986 unreserved + 常见安全符号，强制编码 `/ ? # % & +` 及中文空格）。
  private static let pathSegmentAllowed: CharacterSet = {
    var set = CharacterSet.alphanumerics
    set.insert(charactersIn: "-._~")
    return set
  }()

  /// 严格查询值允许字符集（强制编码 `& = + # ? / :` 与中文空格，防止破坏 URL Scheme 嵌套参数）。
  private static let queryValueAllowed: CharacterSet = {
    var set = CharacterSet.alphanumerics
    set.insert(charactersIn: "-._~")
    return set
  }()

  /// 构造单条或组合订阅的完整下载 URL：
  /// - 单条：`{baseURL}/download/{percentEncodedName}?target=...&includeUnsupportedProxy=1&prettyYaml=1&noFlow=1`
  /// - 组合：`{baseURL}/download/collection/{percentEncodedName}?...`
  static func downloadURL(
    baseURL: URL,
    kind: SubscriptionResourceKind,
    name: String,
    target: ExportTarget = .universal,
    options: SubscriptionDownloadOptions = .init()
  ) -> URL? {
    guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
      return nil
    }
    let encodedName = encodePathSegment(name)
    let basePath = components.percentEncodedPath.trimmingTrailingSlashes
    switch kind {
    case .subscription:
      components.percentEncodedPath = "\(basePath)/download/\(encodedName)"
    case .collection:
      components.percentEncodedPath = "\(basePath)/download/collection/\(encodedName)"
    }

    let queryItems = options.queryItems(for: target)
    components.queryItems = queryItems.isEmpty ? nil : queryItems
    return components.url
  }

  /// 构造文件处理结果下载直链：`{baseURL}/api/file/{percentEncodedName}`。
  static func fileDownloadURL(baseURL: URL, name: String) -> URL? {
    guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
      return nil
    }
    let encodedName = encodePathSegment(name)
    let basePath = components.percentEncodedPath.trimmingTrailingSlashes
    components.percentEncodedPath = "\(basePath)/api/file/\(encodedName)"
    components.queryItems = nil
    return components.url
  }

  /// 构造主流代理客户端的一键导入 URL Scheme。不支持的客户端返回 `nil`。
  static func importAppURL(
    for target: ExportTarget,
    downloadURL: URL,
    displayName: String
  ) -> URL? {
    let rawURL = downloadURL.absoluteString
    let encodedURL = encodeQueryValue(rawURL)
    let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let safeName = trimmedName.isEmpty ? "Sub-Store" : trimmedName
    let encodedName = encodeQueryValue(safeName)

    let schemeString: String?
    switch target {
    case .stash:
      schemeString = "stash://install-config?url=\(encodedURL)"
    case .clashMeta:
      schemeString = "clash://install-config?url=\(encodedURL)"
    case .egern:
      schemeString = "egern:/profiles/new?name=\(encodedName)&url=\(encodedURL)"
    case .surge:
      schemeString = "surge:///install-config?url=\(encodedURL)"
    case .loon:
      schemeString = "loon://import?nodelist=\(encodedURL)"
    case .shadowrocket:
      let base64 = Data(rawURL.utf8).base64EncodedString()
      schemeString = "sub://\(base64)"
    case .qx:
      let sanitizedTag = safeName.replacingOccurrences(of: "\"", with: "")
      let payload = #"{"server_remote":["\#(rawURL), tag=\#(sanitizedTag)"]}"#
      let encodedPayload = encodeQueryValue(payload)
      schemeString = "quantumult-x:///add-resource?remote-resource=\(encodedPayload)"
    case .singBox:
      schemeString = "sing-box://import-remote-profile?url=\(encodedURL)#\(encodedName)"
    case .universal, .surfboard, .surgeMac, .v2ray, .uri, .json:
      schemeString = nil
    }

    return schemeString.flatMap(URL.init(string:))
  }

  static func encodePathSegment(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? value
  }

  static func encodeQueryValue(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? value
  }
}
nonisolated

  extension String
{
  fileprivate var trimmingTrailingSlashes: String {
    var result = self
    while result.hasSuffix("/") {
      result.removeLast()
    }
    return result
  }
}
