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
    case .remote: "远程订阅"
    case .local: "本地订阅"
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
    case .contain: "完整显示"
    case .cover: "裁剪填充"
    case .fill: "拉伸填充"
    case .none: "原始尺寸"
    case .scaleDown: "自动缩小"
    case .inherit: "跟随全局设置"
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

  enum CodingKeys: String, CodingKey {
    case name, content, displayName, remark, url, source, icon, isIconColor, iconFit, ua
    case passThroughUA, mergeSources, subUserinfo, proxy, tag, process
    case agePublicKey = "age-public-key"
    case ignoreFailedRemoteSub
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

  enum CodingKeys: String, CodingKey {
    case name, displayName, remark, process, subscriptions, subscriptionTags, firstSubFlow
    case subUserinfo, proxy, icon, isIconColor, iconFit, tag
    case agePublicKey = "age-public-key"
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
    return "\(used) / \(totalText) · \(date.formatted(date: .numeric, time: .omitted))"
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
