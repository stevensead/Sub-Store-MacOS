import Foundation

struct FileDefinition: Codable, Equatable, Sendable, Identifiable {
  var id: String { name }

  var name: String
  var displayName: String?
  var remark: String?
  var type: String?
  var source: String?
  var content: String?
  var url: String?
  var userAgent: String?
  var proxy: String?
  var mergeSources: String?
  var subscriptionInfoURL: String?
  var subscriptionInfoUserAgent: String?
  var ignoreFailedRemoteFile: JSONValue?
  var download: JSONValue?
  var process: [SubscriptionProcess]?
  var tag: [String]?
  var icon: String?
  var isIconColor: Bool?
  var iconFit: ImageFitMode?
  var editorLanguage: String?
  var agePublicKey: String?
  var sourceType: String?
  var sourceName: String?
  var mode: String?
  var includeUnsupportedProxy: Bool?
  var produceType: String?
  /// 后端扩展或未来版本新增的未知顶层字段，编辑往返时无损保留。
  var preservedFields: [String: JSONValue]

  enum CodingKeys: String, CodingKey, CaseIterable {
    case name, displayName, remark, type, source, content, url, proxy, mergeSources
    case download, process, tag, icon, isIconColor, iconFit, editorLanguage
    case sourceType, sourceName, mode, includeUnsupportedProxy, produceType
    case userAgent = "ua"
    case subscriptionInfoURL = "subInfoUrl"
    case subscriptionInfoUserAgent = "subInfoUserAgent"
    case ignoreFailedRemoteFile
    case agePublicKey = "age-public-key"
  }

  private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

  init(
    name: String,
    displayName: String? = nil,
    remark: String? = nil,
    type: String? = nil,
    source: String? = nil,
    content: String? = nil,
    url: String? = nil,
    userAgent: String? = nil,
    proxy: String? = nil,
    mergeSources: String? = nil,
    subscriptionInfoURL: String? = nil,
    subscriptionInfoUserAgent: String? = nil,
    ignoreFailedRemoteFile: JSONValue? = nil,
    download: JSONValue? = nil,
    process: [SubscriptionProcess]? = nil,
    tag: [String]? = nil,
    icon: String? = nil,
    isIconColor: Bool? = nil,
    iconFit: ImageFitMode? = nil,
    editorLanguage: String? = nil,
    agePublicKey: String? = nil,
    sourceType: String? = nil,
    sourceName: String? = nil,
    mode: String? = nil,
    includeUnsupportedProxy: Bool? = nil,
    produceType: String? = nil,
    preservedFields: [String: JSONValue] = [:]
  ) {
    self.name = name
    self.displayName = displayName
    self.remark = remark
    self.type = type
    self.source = source
    self.content = content
    self.url = url
    self.userAgent = userAgent
    self.proxy = proxy
    self.mergeSources = mergeSources
    self.subscriptionInfoURL = subscriptionInfoURL
    self.subscriptionInfoUserAgent = subscriptionInfoUserAgent
    self.ignoreFailedRemoteFile = ignoreFailedRemoteFile
    self.download = download
    self.process = process
    self.tag = tag
    self.icon = icon
    self.isIconColor = isIconColor
    self.iconFit = iconFit
    self.editorLanguage = editorLanguage
    self.agePublicKey = agePublicKey
    self.sourceType = sourceType
    self.sourceName = sourceName
    self.mode = mode
    self.includeUnsupportedProxy = includeUnsupportedProxy
    self.produceType = produceType
    self.preservedFields = preservedFields
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
    remark = try container.decodeIfPresent(String.self, forKey: .remark)
    type = try container.decodeIfPresent(String.self, forKey: .type)
    source = try container.decodeIfPresent(String.self, forKey: .source)
    content = try container.decodeIfPresent(String.self, forKey: .content)
    url = try container.decodeIfPresent(String.self, forKey: .url)
    userAgent = try container.decodeIfPresent(String.self, forKey: .userAgent)
    proxy = try container.decodeIfPresent(String.self, forKey: .proxy)
    mergeSources = try container.decodeIfPresent(String.self, forKey: .mergeSources)
    subscriptionInfoURL = try container.decodeIfPresent(
      String.self, forKey: .subscriptionInfoURL
    )
    subscriptionInfoUserAgent = try container.decodeIfPresent(
      String.self, forKey: .subscriptionInfoUserAgent
    )
    ignoreFailedRemoteFile = try container.decodeIfPresent(
      JSONValue.self, forKey: .ignoreFailedRemoteFile
    )
    download = try container.decodeIfPresent(JSONValue.self, forKey: .download)
    process = try container.decodeIfPresent([SubscriptionProcess].self, forKey: .process)
    tag = try container.decodeIfPresent([String].self, forKey: .tag)
    icon = try container.decodeIfPresent(String.self, forKey: .icon)
    isIconColor = try container.decodeIfPresent(Bool.self, forKey: .isIconColor)
    iconFit = try container.decodeIfPresent(ImageFitMode.self, forKey: .iconFit)
    editorLanguage = try container.decodeIfPresent(String.self, forKey: .editorLanguage)
    agePublicKey = try container.decodeIfPresent(String.self, forKey: .agePublicKey)
    sourceType = try container.decodeIfPresent(String.self, forKey: .sourceType)
    sourceName = try container.decodeIfPresent(String.self, forKey: .sourceName)
    mode = try container.decodeIfPresent(String.self, forKey: .mode)
    includeUnsupportedProxy = try container.decodeIfPresent(
      Bool.self, forKey: .includeUnsupportedProxy
    )
    produceType = try container.decodeIfPresent(String.self, forKey: .produceType)

    let dynamicContainer = try decoder.container(keyedBy: FileDynamicKey.self)
    var extras: [String: JSONValue] = [:]
    for key in dynamicContainer.allKeys where !Self.knownKeys.contains(key.stringValue) {
      if let value = try? dynamicContainer.decode(JSONValue.self, forKey: key) {
        extras[key.stringValue] = value
      }
    }
    preservedFields = extras
  }

  func encode(to encoder: Encoder) throws {
    if !preservedFields.isEmpty {
      var dynamicContainer = encoder.container(keyedBy: FileDynamicKey.self)
      for (key, value) in preservedFields where !Self.knownKeys.contains(key) {
        try dynamicContainer.encode(value, forKey: FileDynamicKey(key))
      }
    }
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(displayName, forKey: .displayName)
    try container.encodeIfPresent(remark, forKey: .remark)
    try container.encodeIfPresent(type, forKey: .type)
    try container.encodeIfPresent(source, forKey: .source)
    try container.encodeIfPresent(content, forKey: .content)
    try container.encodeIfPresent(url, forKey: .url)
    try container.encodeIfPresent(userAgent, forKey: .userAgent)
    try container.encodeIfPresent(proxy, forKey: .proxy)
    try container.encodeIfPresent(mergeSources, forKey: .mergeSources)
    try container.encodeIfPresent(subscriptionInfoURL, forKey: .subscriptionInfoURL)
    try container.encodeIfPresent(subscriptionInfoUserAgent, forKey: .subscriptionInfoUserAgent)
    try container.encodeIfPresent(ignoreFailedRemoteFile, forKey: .ignoreFailedRemoteFile)
    try container.encodeIfPresent(download, forKey: .download)
    try container.encodeIfPresent(process, forKey: .process)
    try container.encodeIfPresent(tag, forKey: .tag)
    try container.encodeIfPresent(icon, forKey: .icon)
    try container.encodeIfPresent(isIconColor, forKey: .isIconColor)
    try container.encodeIfPresent(iconFit, forKey: .iconFit)
    try container.encodeIfPresent(editorLanguage, forKey: .editorLanguage)
    try container.encodeIfPresent(agePublicKey, forKey: .agePublicKey)
    try container.encodeIfPresent(sourceType, forKey: .sourceType)
    try container.encodeIfPresent(sourceName, forKey: .sourceName)
    try container.encodeIfPresent(mode, forKey: .mode)
    try container.encodeIfPresent(includeUnsupportedProxy, forKey: .includeUnsupportedProxy)
    try container.encodeIfPresent(produceType, forKey: .produceType)
  }

  var normalizedType: FileKind {
    FileKind(rawBackendValue: type)
  }

  var displayTitle: String {
    displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name
  }
}

private struct FileDynamicKey: CodingKey {
  let stringValue: String
  let intValue: Int?

  init(_ string: String) {
    stringValue = string
    intValue = nil
  }

  init?(stringValue: String) {
    self.stringValue = stringValue
    intValue = nil
  }

  init?(intValue: Int) {
    stringValue = "\(intValue)"
    self.intValue = intValue
  }
}

enum FileKind: String, CaseIterable, Identifiable, Sendable {
  case regular = "file"
  case mihomo = "mihomoConfig"

  var id: Self { self }
  var title: String { self == .regular ? L10n.tr("普通文件") : L10n.tr("Mihomo 配置") }
  var systemImage: String { self == .regular ? "doc.text" : "terminal" }

  init(rawBackendValue: String?) {
    switch rawBackendValue {
    case "mihomoConfig", "mihomoProfile":
      self = .mihomo
    default:
      self = .regular
    }
  }
}

enum FileSourceType: String, CaseIterable, Identifiable, Sendable {
  case subscription
  case collection
  case local
  case remote
  case none

  var id: Self { self }

  var title: String {
    switch self {
    case .subscription: L10n.tr("单条订阅")
    case .collection: L10n.tr("组合订阅")
    case .local: L10n.tr("本地文件")
    case .remote: L10n.tr("远程文件")
    case .none: L10n.tr("无")
    }
  }
}

enum EditorLanguage: String, CaseIterable, Identifiable, Sendable {
  case auto
  case json
  case yaml
  case javascript
  case text

  var id: Self { self }
  var title: String {
    switch self {
    case .auto: L10n.tr("自动识别")
    case .json: "JSON"
    case .yaml: "YAML"
    case .javascript: "JavaScript"
    case .text: L10n.tr("纯文本")
    }
  }
}

struct FilePreviewResult: Codable, Equatable, Sendable {
  let original: String?
  let processed: String
}
