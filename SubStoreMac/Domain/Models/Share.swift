import Foundation

enum ShareResourceType: Hashable, Sendable {
  case subscription
  case collection
  case file
  case unknown(String)

  static let knownCases: [ShareResourceType] = [.subscription, .collection, .file]

  init(rawValue: String) {
    switch rawValue {
    case "sub": self = .subscription
    case "col": self = .collection
    case "file": self = .file
    default: self = .unknown(rawValue)
    }
  }

  var rawValue: String {
    switch self {
    case .subscription: "sub"
    case .collection: "col"
    case .file: "file"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .subscription: L10n.tr("单条订阅")
    case .collection: L10n.tr("组合订阅")
    case .file: L10n.tr("文件")
    case .unknown(let value):
      value.isEmpty ? L10n.tr("未知来源") : L10n.tr("未知类型（%@）", value)
    }
  }

  var systemImage: String {
    switch self {
    case .subscription: "link"
    case .collection: "atom"
    case .file: "doc.text"
    case .unknown: "questionmark.folder"
    }
  }
}

extension ShareResourceType: Codable {
  init(from decoder: Decoder) throws {
    self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

enum ShareExpirationMode: Hashable, Sendable {
  case forever
  case duration
  case dateTime
  case count
  case unknown(String)

  static let editorCases: [ShareExpirationMode] = [.forever, .duration, .dateTime, .count]

  var rawValue: String? {
    switch self {
    case .forever: nil
    case .duration: "duration"
    case .dateTime: "datetime"
    case .count: "count"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .forever: L10n.tr("永不过期")
    case .duration: L10n.tr("按时长")
    case .dateTime: L10n.tr("按日期时间")
    case .count: L10n.tr("按次数")
    case .unknown(let value):
      value.isEmpty ? L10n.tr("未知") : L10n.tr("未知（%@）", value)
    }
  }
}

extension ShareExpirationMode: Codable {
  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    guard !container.decodeNil() else {
      self = .forever
      return
    }
    let value = try container.decode(String.self)
    switch value {
    case "duration": self = .duration
    case "datetime": self = .dateTime
    case "count": self = .count
    default: self = .unknown(value)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    if let rawValue {
      try container.encode(rawValue)
    } else {
      try container.encodeNil()
    }
  }
}

enum ShareExpirationUnit: String, Codable, CaseIterable, Identifiable, Sendable {
  case day
  case month
  case season
  case year

  var id: Self { self }

  var title: String {
    switch self {
    case .day: L10n.tr("天")
    case .month: L10n.tr("月")
    case .season: L10n.tr("季")
    case .year: L10n.tr("年")
    }
  }

  var dayMultiplier: Double {
    switch self {
    case .day: 1
    case .month: 30
    case .season: 90
    case .year: 365
    }
  }
}

struct ShareRecord: Codable, Equatable, Sendable, Identifiable {
  var id: String {
    "\(type.rawValue)-\(name)-\(token ?? "missing-token")"
  }

  var type: ShareResourceType
  var name: String
  var displayName: String?
  var remark: String?
  var tag: [String]?
  var icon: String?
  var isIconColor: Bool?
  var iconFit: ImageFitMode?
  var token: String?
  var agePublicKey: String?
  var mode: ShareExpirationMode?
  var expiresIn: String?
  var expiresValue: String?
  var expiresUnit: ShareExpirationUnit?
  var expiresAt: Int64?
  var exp: Int64?
  var count: Int?
  var usedCount: Int?
  var createdAt: Int64?

  enum CodingKeys: String, CodingKey {
    case type, name, displayName, remark, tag, icon, isIconColor, iconFit, token, mode
    case expiresIn, expiresValue, expiresUnit, expiresAt, exp, count, usedCount, createdAt
    case agePublicKey = "age-public-key"
  }

  var displayTitle: String {
    displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name
  }

  var effectiveExpirationMode: ShareExpirationMode {
    if let mode { return mode }
    if count != nil { return .count }
    if exp != nil { return .dateTime }
    if expiresIn != nil || expiresAt != nil { return .duration }
    return .forever
  }

  var expirationDate: Date? {
    (exp ?? expiresAt).map(SubStoreTimestamp.date(from:))
  }

  var createdDate: Date? {
    createdAt.map(SubStoreTimestamp.date(from:))
  }

  enum ExpirationStatus: Equatable, Sendable {
    case valid
    case expiringSoon
    case expired

    var title: String {
      switch self {
      case .valid: L10n.tr("有效")
      case .expiringSoon: L10n.tr("即将过期")
      case .expired: L10n.tr("已过期")
      }
    }
  }

  var isExpired: Bool {
    switch effectiveExpirationMode {
    case .dateTime, .duration:
      return expirationDate.map { $0 <= .now } ?? false
    case .count:
      guard let count else { return false }
      return (usedCount ?? 0) >= count
    default:
      return false
    }
  }

  var expirationStatus: ExpirationStatus {
    if isExpired { return .expired }
    switch effectiveExpirationMode {
    case .dateTime, .duration:
      if let expirationDate {
        let remaining = expirationDate.timeIntervalSinceNow
        if remaining > 0 && remaining <= 7 * 86_400 {
          return .expiringSoon
        }
      }
      return .valid
    case .count:
      if let count, count > 0 {
        let used = usedCount ?? 0
        if Double(used) / Double(count) >= 0.8 {
          return .expiringSoon
        }
      }
      return .valid
    default:
      return .valid
    }
  }

  var expirationSummary: String {
    switch effectiveExpirationMode {
    case .forever:
      return L10n.tr("永不过期")
    case .duration:
      if let expirationDate {
        return L10n.tr("有效至 %@", Self.formattedDate(expirationDate))
      }
      return expiresIn.map { L10n.tr("有效时长 %@", $0) } ?? L10n.tr("按时长失效")
    case .dateTime:
      return expirationDate.map { L10n.tr("有效至 %@", Self.formattedDate($0)) }
        ?? L10n.tr("按日期时间失效")
    case .count:
      return L10n.tr("已使用 %lld / %lld 次", usedCount ?? 0, count ?? 0)
    case .unknown(let value):
      return value.isEmpty ? L10n.tr("失效方式未知") : L10n.tr("失效方式：%@", value)
    }
  }

  func publicURL(baseURL: URL) -> URL? {
    publicURL(baseURL: baseURL, target: .universal, options: .init())
  }

  /// 构造带客户端目标与导出参数的公开分享链接：
  /// `{baseURL}/share/{sub|col|file}/{name}?token={token}[&target=...&includeUnsupportedProxy=1&prettyYaml=1&noFlow=1]`
  func publicURL(
    baseURL: URL,
    target: ExportTarget,
    options: SubscriptionDownloadOptions = .init()
  ) -> URL? {
    guard let token, !token.isEmpty else { return nil }
    let pathURL =
      baseURL
      .appending(path: "share", directoryHint: .isDirectory)
      .appending(path: type.rawValue, directoryHint: .isDirectory)
      .appending(path: name, directoryHint: .notDirectory)
    var components = URLComponents(url: pathURL, resolvingAgainstBaseURL: false)
    var items = [URLQueryItem(name: "token", value: token)]
    if type != .file {
      items.append(contentsOf: options.queryItems(for: target))
    }
    components?.queryItems = items
    return components?.url
  }

  private static func formattedDate(_ date: Date) -> String {
    date.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened)
        .locale(AppLocalization.currentLocale)
    )
  }
}

struct ShareCreationResult: Codable, Equatable, Sendable {
  let token: String
}
