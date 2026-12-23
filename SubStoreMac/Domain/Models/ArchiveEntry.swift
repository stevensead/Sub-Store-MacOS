import Foundation

enum ArchiveItemType: Hashable, Sendable {
  case subscription
  case collection
  case file
  case artifact
  case share
  case unknown(String)

  static let knownCases: [ArchiveItemType] = [
    .subscription, .collection, .file, .artifact, .share,
  ]

  var rawValue: String {
    switch self {
    case .subscription: "sub"
    case .collection: "col"
    case .file: "file"
    case .artifact: "artifact"
    case .share: "share"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .subscription: L10n.tr("单条订阅")
    case .collection: L10n.tr("组合订阅")
    case .file: L10n.tr("文件")
    case .artifact: "Artifact"
    case .share: L10n.tr("分享")
    case .unknown(let value): value.isEmpty ? L10n.tr("未知类型") : L10n.tr("未知（%@）", value)
    }
  }

  var systemImage: String {
    switch self {
    case .subscription: "link"
    case .collection: "atom"
    case .file: "doc.text"
    case .artifact: "arrow.triangle.2.circlepath"
    case .share: "square.and.arrow.up"
    case .unknown: "questionmark.folder"
    }
  }
}

extension ArchiveItemType: Codable {
  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    switch value {
    case "sub": self = .subscription
    case "col": self = .collection
    case "file": self = .file
    case "artifact": self = .artifact
    case "share": self = .share
    default: self = .unknown(value)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

struct ArchiveEntry: Codable, Equatable, Sendable, Identifiable {
  let id: String
  let archivedAt: Int64?
  let itemType: ArchiveItemType
  let shareType: ShareResourceType?
  let name: String?
  let displayName: String?
  let remark: String?
  let tag: [String]?
  let snapshot: JSONValue?

  var displayTitle: String {
    displayName.flatMap { $0.isEmpty ? nil : $0 }
      ?? name.flatMap { $0.isEmpty ? nil : $0 }
      ?? L10n.tr("未命名归档")
  }

  var archivedDate: Date? {
    archivedAt.map(SubStoreTimestamp.date(from:))
  }

  var sourceDescription: String {
    if itemType == .share, let shareType {
      return L10n.tr("分享 · %@", shareType.title)
    }
    return itemType.title
  }
}
