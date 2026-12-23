import Foundation

enum BackendLogLevel: Hashable, Sendable {
  case debug
  case info
  case warning
  case error
  case unknown(String)

  var rawValue: String {
    switch self {
    case .debug: "DEBUG"
    case .info: "INFO"
    case .warning: "WARN"
    case .error: "ERROR"
    case .unknown(let value): value
    }
  }

  var title: String {
    switch self {
    case .debug: L10n.tr("调试")
    case .info: L10n.tr("信息")
    case .warning: L10n.tr("警告")
    case .error: L10n.tr("错误")
    case .unknown(let value): value.isEmpty ? L10n.tr("未知") : value
    }
  }

  var systemImage: String {
    switch self {
    case .debug: "ladybug"
    case .info: "info.circle"
    case .warning: "exclamationmark.triangle"
    case .error: "xmark.octagon"
    case .unknown: "questionmark.circle"
    }
  }
}

extension BackendLogLevel: Codable {
  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    switch value.uppercased() {
    case "DEBUG": self = .debug
    case "INFO": self = .info
    case "WARN", "WARNING": self = .warning
    case "ERROR": self = .error
    default: self = .unknown(value)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

struct BackendLog: Codable, Equatable, Identifiable, Sendable {
  let id: String
  let time: Int64
  let level: BackendLogLevel
  let message: String

  var date: Date {
    SubStoreTimestamp.date(from: time)
  }
}

struct BackendLogPage: Codable, Equatable, Sendable {
  let logs: [BackendLog]
  let total: Int
  let maxCount: Int
}
