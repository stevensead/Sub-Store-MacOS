import Foundation

enum ArtifactSourceType: Hashable, Sendable {
  case subscription
  case collection
  case file
  case unknown(String)

  static let knownCases: [ArtifactSourceType] = [.subscription, .collection, .file]

  init(rawValue: String) {
    switch rawValue {
    case "subscription": self = .subscription
    case "collection": self = .collection
    case "file": self = .file
    default: self = .unknown(rawValue)
    }
  }

  var rawValue: String {
    switch self {
    case .subscription: "subscription"
    case .collection: "collection"
    case .file: "file"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .subscription: L10n.tr("单条订阅")
    case .collection: L10n.tr("组合订阅")
    case .file: L10n.tr("文件")
    case .unknown(let value): value.isEmpty ? L10n.tr("未知来源") : L10n.tr("未知类型（%@）", value)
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

extension ArtifactSourceType: Codable {
  init(from decoder: Decoder) throws {
    self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

enum ArtifactPlatform: Hashable, Sendable {
  case surge
  case surgeMac
  case quantumultX
  case loon
  case clash
  case surfboard
  case stash
  case shadowRocket
  case egern
  case clashMeta
  case singBox
  case v2Ray
  case uri
  case json
  case unknown(String)

  static let knownCases: [ArtifactPlatform] = [
    .stash,
    .egern,
    .clashMeta,
    .surfboard,
    .surge,
    .surgeMac,
    .loon,
    .shadowRocket,
    .quantumultX,
    .singBox,
    .v2Ray,
    .uri,
    .json,
    .clash,
  ]

  var rawValue: String {
    switch self {
    case .surge: "Surge"
    case .surgeMac: "SurgeMac"
    case .quantumultX: "QX"
    case .loon: "Loon"
    case .clash: "Clash"
    case .surfboard: "Surfboard"
    case .stash: "Stash"
    case .shadowRocket: "ShadowRocket"
    case .egern: "Egern"
    case .clashMeta: "ClashMeta"
    case .singBox: "sing-box"
    case .v2Ray: "V2Ray"
    case .uri: "URI"
    case .json: "JSON"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .surge: "Surge"
    case .surgeMac: "Surge Mac"
    case .quantumultX: "Quantumult X"
    case .loon: "Loon"
    case .clash: L10n.tr("Clash（已弃用）")
    case .surfboard: "Surfboard"
    case .stash: "Stash"
    case .shadowRocket: "Shadowrocket"
    case .egern: "Egern"
    case .clashMeta: "Mihomo"
    case .singBox: "sing-box"
    case .v2Ray: "V2Ray"
    case .uri: "URI"
    case .json: "JSON"
    case .unknown(let value): value.isEmpty ? L10n.tr("未知平台") : L10n.tr("未知平台（%@）", value)
    }
  }
}

extension ArtifactPlatform: Codable {
  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    switch value {
    case "Surge": self = .surge
    case "SurgeMac": self = .surgeMac
    case "QX": self = .quantumultX
    case "Loon": self = .loon
    case "Clash": self = .clash
    case "Surfboard": self = .surfboard
    case "Stash": self = .stash
    case "ShadowRocket": self = .shadowRocket
    case "Egern": self = .egern
    case "ClashMeta": self = .clashMeta
    case "sing-box": self = .singBox
    case "V2Ray": self = .v2Ray
    case "URI": self = .uri
    case "JSON": self = .json
    default: self = .unknown(value)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

struct Artifact: Codable, Equatable, Sendable, Identifiable {
  var id: String { name }

  var name: String
  var displayName: String?
  var legacyDisplayName: String?
  var remark: String?
  var icon: String?
  var isIconColor: Bool?
  var iconFit: ImageFitMode?
  var type: ArtifactSourceType?
  var source: String?
  var platform: ArtifactPlatform?
  var tag: [String]?
  var sync: Bool?
  var cron: String?
  var upload: Bool?
  var includeUnsupportedProxy: Bool?
  var prettyYaml: Bool?
  var agePublicKey: String?
  var updated: Int64?
  var url: String?

  enum CodingKeys: String, CodingKey {
    case name, displayName, remark, icon, isIconColor, iconFit, type, source, platform
    case tag, sync, cron, upload, includeUnsupportedProxy, prettyYaml, updated, url
    case agePublicKey = "age-public-key"
    case legacyDisplayName = "display-name"
  }

  var displayTitle: String {
    displayName.flatMap { $0.isEmpty ? nil : $0 }
      ?? legacyDisplayName.flatMap { $0.isEmpty ? nil : $0 }
      ?? name
  }

  var lastUpdated: Date? {
    updated.map(SubStoreTimestamp.date(from:))
  }

  var canOpenRemote: Bool {
    upload != false && URL(string: url ?? "") != nil
  }
}

enum ArtifactRemoteDeletionStatus: Equatable, Sendable {
  case notAttempted
  case deleted
  case placeholderRetained
  case failed
  case unknown(String)

  var rawValue: String {
    switch self {
    case .notAttempted: "not_attempted"
    case .deleted: "deleted"
    case .placeholderRetained: "placeholder_retained"
    case .failed: "failed"
    case .unknown(let value): value
    }
  }
}

extension ArtifactRemoteDeletionStatus: Codable {
  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    switch value {
    case "not_attempted": self = .notAttempted
    case "deleted": self = .deleted
    case "placeholder_retained": self = .placeholderRetained
    case "failed": self = .failed
    default: self = .unknown(value)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

struct ArtifactRemoteDeletion: Codable, Equatable, Sendable {
  let attempted: Bool
  let status: ArtifactRemoteDeletionStatus
  let placeholderFilename: String?
  let message: String?
}

struct ArtifactDeletionResult: Codable, Equatable, Sendable {
  let artifact: Artifact
  let remote: ArtifactRemoteDeletion
}

struct ArtifactSyncSummary: Equatable, Sendable {
  enum Outcome: Equatable, Sendable {
    case succeeded
    case partiallyFailed
    case failed
    case canceled
  }

  let outcome: Outcome
  let total: Int
  let succeeded: Int
  let failed: Int
  let message: String

  static func completed(total: Int) -> ArtifactSyncSummary {
    ArtifactSyncSummary(
      outcome: .succeeded,
      total: total,
      succeeded: total,
      failed: 0,
      message: total == 0 ? L10n.tr("没有启用同步的 Artifact") : L10n.tr("已同步 %lld 项", total)
    )
  }

  static func from(error: Error, total: Int) -> ArtifactSyncSummary {
    if error is CancellationError || (error as? NetworkError) == .canceled {
      return ArtifactSyncSummary(
        outcome: .canceled,
        total: total,
        succeeded: 0,
        failed: 0,
        message: L10n.tr("同步已取消")
      )
    }

    let details: String
    if case .business(let body) = error as? NetworkError {
      details = [body.message, body.details].compactMap(\.self).joined(separator: " ")
    } else {
      details = error.localizedDescription
    }

    if let counts = partialCounts(in: details), counts.succeeded > 0, counts.failed > 0 {
      return ArtifactSyncSummary(
        outcome: .partiallyFailed,
        total: max(total, counts.succeeded + counts.failed),
        succeeded: counts.succeeded,
        failed: counts.failed,
        message: L10n.tr("同步完成：成功 %lld 项，失败 %lld 项", counts.succeeded, counts.failed)
      )
    }

    return ArtifactSyncSummary(
      outcome: .failed,
      total: total,
      succeeded: 0,
      failed: max(total, 1),
      message: error.localizedDescription
    )
  }

  private static func partialCounts(in message: String) -> (succeeded: Int, failed: Int)? {
    let expression = try? NSRegularExpression(
      pattern: #"成功\s*(\d+)\s*个[，,\s]+失败\s*(\d+)\s*个"#
    )
    let range = NSRange(message.startIndex..<message.endIndex, in: message)
    guard let match = expression?.firstMatch(in: message, range: range),
      let successRange = Range(match.range(at: 1), in: message),
      let failedRange = Range(match.range(at: 2), in: message),
      let succeeded = Int(message[successRange]),
      let failed = Int(message[failedRange])
    else {
      return nil
    }
    return (succeeded, failed)
  }
}
