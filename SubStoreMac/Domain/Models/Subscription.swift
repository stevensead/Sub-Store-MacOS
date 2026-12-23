import Foundation

struct SubscriptionProcess: Codable, Equatable, Sendable, Identifiable {
  var type: String
  var id: String?
  var customName: String?
  var args: JSONValue?
  var disabled: Bool?
}

enum SubscriptionSource: String, Codable, CaseIterable, Sendable {
  case remote
  case local

  var title: String {
    switch self {
    case .remote: L10n.tr("远程订阅")
    case .local: L10n.tr("本地订阅")
    }
  }
}

enum ImageFitMode: String, Codable, CaseIterable, Sendable {
  case contain
  case cover
  case fill
  case none
  case scaleDown = "scale-down"
  case inherit = "__inherit__"

  static var allCases: [ImageFitMode] {
    [.contain, .cover, .fill, .none, .scaleDown]
  }

  var title: String {
    switch self {
    case .contain: L10n.tr("完整显示")
    case .cover: L10n.tr("裁剪填充")
    case .fill: L10n.tr("拉伸填充")
    case .none: L10n.tr("原始尺寸")
    case .scaleDown: L10n.tr("自动缩小")
    case .inherit: L10n.tr("跟随全局设置")
    }
  }

  var resourceOverride: ImageFitMode? {
    self == .inherit ? nil : self
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let rawValue = try container.decode(String.self)
    self = ImageFitMode(rawValue: rawValue) ?? .inherit
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

struct Subscription: Codable, Equatable, Sendable, Identifiable {
  var id: String { name }

  var name: String
  var content: String?
  var displayName: String?
  var remark: String?
  var url: String?
  var source: SubscriptionSource
  var icon: String?
  var isIconColor: Bool?
  var iconFit: ImageFitMode?
  var ua: String?
  var passThroughUA: Bool?
  var mergeSources: String?
  var subUserinfo: String?
  var proxy: String?
  var tag: [String]?
  var agePublicKey: String?
  var ignoreFailedRemoteSub: JSONValue?
  var process: [SubscriptionProcess]
  /// 后端扩展或未来版本新增的未知顶层字段，编辑往返时无损保留。
  var preservedFields: [String: JSONValue]

  enum CodingKeys: String, CodingKey, CaseIterable {
    case name, content, displayName, remark, url, source, icon, isIconColor, iconFit, ua
    case passThroughUA, mergeSources, subUserinfo, proxy, tag, process
    case agePublicKey = "age-public-key"
    case ignoreFailedRemoteSub
  }

  private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

  init(
    name: String,
    content: String? = nil,
    displayName: String? = nil,
    remark: String? = nil,
    url: String? = nil,
    source: SubscriptionSource,
    icon: String? = nil,
    isIconColor: Bool? = nil,
    iconFit: ImageFitMode? = nil,
    ua: String? = nil,
    passThroughUA: Bool? = nil,
    mergeSources: String? = nil,
    subUserinfo: String? = nil,
    proxy: String? = nil,
    tag: [String]? = nil,
    agePublicKey: String? = nil,
    ignoreFailedRemoteSub: JSONValue? = nil,
    process: [SubscriptionProcess],
    preservedFields: [String: JSONValue] = [:]
  ) {
    self.name = name
    self.content = content
    self.displayName = displayName
    self.remark = remark
    self.url = url
    self.source = source
    self.icon = icon
    self.isIconColor = isIconColor
    self.iconFit = iconFit
    self.ua = ua
    self.passThroughUA = passThroughUA
    self.mergeSources = mergeSources
    self.subUserinfo = subUserinfo
    self.proxy = proxy
    self.tag = tag
    self.agePublicKey = agePublicKey
    self.ignoreFailedRemoteSub = ignoreFailedRemoteSub
    self.process = process
    self.preservedFields = preservedFields
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    content = try container.decodeIfPresent(String.self, forKey: .content)
    displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
    remark = try container.decodeIfPresent(String.self, forKey: .remark)
    url = try container.decodeIfPresent(String.self, forKey: .url)
    source = try container.decode(SubscriptionSource.self, forKey: .source)
    icon = try container.decodeIfPresent(String.self, forKey: .icon)
    isIconColor = try container.decodeIfPresent(Bool.self, forKey: .isIconColor)
    iconFit = try container.decodeIfPresent(ImageFitMode.self, forKey: .iconFit)
    ua = try container.decodeIfPresent(String.self, forKey: .ua)
    passThroughUA = try container.decodeIfPresent(Bool.self, forKey: .passThroughUA)
    mergeSources = try container.decodeIfPresent(String.self, forKey: .mergeSources)
    subUserinfo = try container.decodeIfPresent(String.self, forKey: .subUserinfo)
    proxy = try container.decodeIfPresent(String.self, forKey: .proxy)
    tag = try container.decodeIfPresent([String].self, forKey: .tag)
    agePublicKey = try container.decodeIfPresent(String.self, forKey: .agePublicKey)
    ignoreFailedRemoteSub = try container.decodeIfPresent(
      JSONValue.self, forKey: .ignoreFailedRemoteSub
    )
    process = try container.decode([SubscriptionProcess].self, forKey: .process)

    let dynamicContainer = try decoder.container(keyedBy: SubscriptionDynamicKey.self)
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
      var dynamicContainer = encoder.container(keyedBy: SubscriptionDynamicKey.self)
      for (key, value) in preservedFields where !Self.knownKeys.contains(key) {
        try dynamicContainer.encode(value, forKey: SubscriptionDynamicKey(key))
      }
    }
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(content, forKey: .content)
    try container.encodeIfPresent(displayName, forKey: .displayName)
    try container.encodeIfPresent(remark, forKey: .remark)
    try container.encodeIfPresent(url, forKey: .url)
    try container.encode(source, forKey: .source)
    try container.encodeIfPresent(icon, forKey: .icon)
    try container.encodeIfPresent(isIconColor, forKey: .isIconColor)
    try container.encodeIfPresent(iconFit, forKey: .iconFit)
    try container.encodeIfPresent(ua, forKey: .ua)
    try container.encodeIfPresent(passThroughUA, forKey: .passThroughUA)
    try container.encodeIfPresent(mergeSources, forKey: .mergeSources)
    try container.encodeIfPresent(subUserinfo, forKey: .subUserinfo)
    try container.encodeIfPresent(proxy, forKey: .proxy)
    try container.encodeIfPresent(tag, forKey: .tag)
    try container.encodeIfPresent(agePublicKey, forKey: .agePublicKey)
    try container.encodeIfPresent(ignoreFailedRemoteSub, forKey: .ignoreFailedRemoteSub)
    try container.encode(process, forKey: .process)
  }
}

struct Collection: Codable, Equatable, Sendable, Identifiable {
  var id: String { name }

  var name: String
  var displayName: String?
  var remark: String?
  var process: [SubscriptionProcess]
  var subscriptions: [String]
  var subscriptionTags: [String]?
  var firstSubFlow: Bool?
  var subUserinfo: String?
  var proxy: String?
  var icon: String?
  var isIconColor: Bool?
  var iconFit: ImageFitMode?
  var tag: [String]?
  var agePublicKey: String?
  /// 后端扩展或未来版本新增的未知顶层字段，编辑往返时无损保留。
  var preservedFields: [String: JSONValue]

  enum CodingKeys: String, CodingKey, CaseIterable {
    case name, displayName, remark, process, subscriptions, subscriptionTags, firstSubFlow
    case subUserinfo, proxy, icon, isIconColor, iconFit, tag
    case agePublicKey = "age-public-key"
  }

  private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

  init(
    name: String,
    displayName: String? = nil,
    remark: String? = nil,
    process: [SubscriptionProcess],
    subscriptions: [String],
    subscriptionTags: [String]? = nil,
    firstSubFlow: Bool? = nil,
    subUserinfo: String? = nil,
    proxy: String? = nil,
    icon: String? = nil,
    isIconColor: Bool? = nil,
    iconFit: ImageFitMode? = nil,
    tag: [String]? = nil,
    agePublicKey: String? = nil,
    preservedFields: [String: JSONValue] = [:]
  ) {
    self.name = name
    self.displayName = displayName
    self.remark = remark
    self.process = process
    self.subscriptions = subscriptions
    self.subscriptionTags = subscriptionTags
    self.firstSubFlow = firstSubFlow
    self.subUserinfo = subUserinfo
    self.proxy = proxy
    self.icon = icon
    self.isIconColor = isIconColor
    self.iconFit = iconFit
    self.tag = tag
    self.agePublicKey = agePublicKey
    self.preservedFields = preservedFields
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
    remark = try container.decodeIfPresent(String.self, forKey: .remark)
    process = try container.decode([SubscriptionProcess].self, forKey: .process)
    subscriptions = try container.decode([String].self, forKey: .subscriptions)
    subscriptionTags = try container.decodeIfPresent([String].self, forKey: .subscriptionTags)
    firstSubFlow = try container.decodeIfPresent(Bool.self, forKey: .firstSubFlow)
    subUserinfo = try container.decodeIfPresent(String.self, forKey: .subUserinfo)
    proxy = try container.decodeIfPresent(String.self, forKey: .proxy)
    icon = try container.decodeIfPresent(String.self, forKey: .icon)
    isIconColor = try container.decodeIfPresent(Bool.self, forKey: .isIconColor)
    iconFit = try container.decodeIfPresent(ImageFitMode.self, forKey: .iconFit)
    tag = try container.decodeIfPresent([String].self, forKey: .tag)
    agePublicKey = try container.decodeIfPresent(String.self, forKey: .agePublicKey)

    let dynamicContainer = try decoder.container(keyedBy: SubscriptionDynamicKey.self)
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
      var dynamicContainer = encoder.container(keyedBy: SubscriptionDynamicKey.self)
      for (key, value) in preservedFields where !Self.knownKeys.contains(key) {
        try dynamicContainer.encode(value, forKey: SubscriptionDynamicKey(key))
      }
    }
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(displayName, forKey: .displayName)
    try container.encodeIfPresent(remark, forKey: .remark)
    try container.encode(process, forKey: .process)
    try container.encode(subscriptions, forKey: .subscriptions)
    try container.encodeIfPresent(subscriptionTags, forKey: .subscriptionTags)
    try container.encodeIfPresent(firstSubFlow, forKey: .firstSubFlow)
    try container.encodeIfPresent(subUserinfo, forKey: .subUserinfo)
    try container.encodeIfPresent(proxy, forKey: .proxy)
    try container.encodeIfPresent(icon, forKey: .icon)
    try container.encodeIfPresent(isIconColor, forKey: .isIconColor)
    try container.encodeIfPresent(iconFit, forKey: .iconFit)
    try container.encodeIfPresent(tag, forKey: .tag)
    try container.encodeIfPresent(agePublicKey, forKey: .agePublicKey)
  }
}

private struct SubscriptionDynamicKey: CodingKey {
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

struct SubscriptionFlow: Codable, Hashable, Sendable {
  struct Usage: Codable, Hashable, Sendable {
    let upload: Int64
    let download: Int64
  }

  let planName: String?
  let appURL: String?
  let remainingDays: Int?
  let expires: Int64?
  let total: Int64
  let usage: Usage

  enum CodingKeys: String, CodingKey {
    case planName, remainingDays, expires, total, usage
    case appURL = "appUrl"
  }

  var fractionUsed: Double? {
    guard total > 0 else { return nil }
    return min(max(Double(usage.upload + usage.download) / Double(total), 0), 1)
  }

  /// 剩余流量比例（`0...1`），用于卡片进度背景从左向右填充。
  var remainingFraction: Double? {
    guard let fractionUsed else { return nil }
    return min(max(1 - fractionUsed, 0), 1)
  }

  /// 兼容 10 位秒级与 13 位毫秒级时间戳的过期日期。
  var expiresDate: Date? {
    expires.map(SubStoreTimestamp.date(from:))
  }

  var summary: String {
    let used = SubStoreByteFormatter.string(fromByteCount: usage.upload + usage.download)
    let totalText = SubStoreByteFormatter.string(fromByteCount: total)
    guard let date = expiresDate else { return "\(used) / \(totalText)" }
    let formattedDate = date.formatted(
      Date.FormatStyle(date: .numeric, time: .omitted)
        .locale(AppLocalization.currentLocale)
    )
    return "\(used) / \(totalText) · \(formattedDate)"
  }
}

enum FlowState: Hashable, Sendable {
  case loading
  case available(SubscriptionFlow)
  case unavailable
  case failed
}

struct SubscriptionPreviewResult: Codable, Sendable, Equatable {
  let original: JSONValue
  let processed: JSONValue
}

struct NodeInfoResult: Codable, Sendable, Equatable {
  let shareURL: String?
  let info: JSONValue

  enum CodingKeys: String, CodingKey {
    case shareURL = "shareUrl"
    case info
  }
}
