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

  enum CodingKeys: String, CodingKey {
    case name, displayName, remark, type, source, content, url, proxy, mergeSources
    case download, process, tag, icon, isIconColor, iconFit, editorLanguage
    case sourceType, sourceName, mode, includeUnsupportedProxy, produceType
    case userAgent = "ua"
    case subscriptionInfoURL = "subInfoUrl"
    case subscriptionInfoUserAgent = "subInfoUserAgent"
    case ignoreFailedRemoteFile
    case agePublicKey = "age-public-key"
  }

  var normalizedType: FileKind {
    FileKind(rawBackendValue: type)
  }

  var displayTitle: String {
    displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name
  }
}

enum FileKind: String, CaseIterable, Identifiable, Sendable {
  case regular = "file"
  case mihomo = "mihomoConfig"

  var id: Self { self }
  var title: String { self == .regular ? "普通文件" : "Mihomo 配置" }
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
    case .subscription: "单条订阅"
    case .collection: "组合订阅"
    case .local: "本地文件"
    case .remote: "远程文件"
    case .none: "无"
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
    case .auto: "自动识别"
    case .json: "JSON"
    case .yaml: "YAML"
    case .javascript: "JavaScript"
    case .text: "纯文本"
    }
  }
}

struct FilePreviewResult: Codable, Equatable, Sendable {
  let original: String?
  let processed: String
}
