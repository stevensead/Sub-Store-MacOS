import Foundation
import Observation

@MainActor
@Observable
final class LogsStore {
  enum AutoRefreshInterval: Int, CaseIterable, Identifiable {
    case off = 0
    case tenSeconds = 10
    case thirtySeconds = 30
    case sixtySeconds = 60

    var id: Int { rawValue }

    var title: String {
      switch self {
      case .off: L10n.tr("关闭")
      case .tenSeconds: L10n.tr("10 秒")
      case .thirtySeconds: L10n.tr("30 秒")
      case .sixtySeconds: L10n.tr("60 秒")
      }
    }
  }

  enum LevelFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case info
    case warning
    case error

    var id: Self { self }

    var title: String {
      switch self {
      case .all: L10n.tr("全部")
      case .info: "INFO"
      case .warning: "WARN"
      case .error: "ERROR"
      }
    }

    func matches(_ level: BackendLogLevel) -> Bool {
      switch self {
      case .all: true
      case .info: level == .info
      case .warning: level == .warning
      case .error: level == .error
      }
    }
  }

  enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
  }

  private(set) var loadState: LoadState = .idle
  private(set) var logs: [BackendLog] = []
  private(set) var total = 0
  private(set) var maxCount = 0
  private(set) var writeError: String?

  var keyword = ""
  var usesRegex = false
  var ignoresCase = true
  var autoRefreshInterval = AutoRefreshInterval.off
  var levelFilter = LevelFilter.all
  var isSelectionMode = false
  var selectedIDs = Set<String>()

  @ObservationIgnored private var service: LogService?
  @ObservationIgnored private var baseURL: URL?

  var visibleLogs: [BackendLog] {
    logs.filter { levelFilter.matches($0.level) }
  }

  func configure(client: any APIClient, baseURL: URL?) {
    logs = []
    total = 0
    maxCount = 0
    writeError = nil
    loadState = .idle
    isSelectionMode = false
    selectedIDs = []
    self.baseURL = baseURL
    service = LogService(client: client)
  }

  func load(showsProgress: Bool = true) async {
    if showsProgress {
      loadState = .loading
    }
    writeError = nil
    guard let baseURL, let service else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    do {
      let page = try await service.list(
        keyword: keyword,
        regex: usesRegex,
        ignoreCase: ignoresCase,
        baseURL: baseURL
      )
      logs = page.logs
      total = page.total
      maxCount = page.maxCount
      loadState = logs.isEmpty ? .empty : .loaded
    } catch is CancellationError {
      return
    } catch {
      loadState = .failed(error.localizedDescription)
    }
  }

  @discardableResult
  func clear() async -> Bool {
    writeError = nil
    guard let baseURL, let service else {
      writeError = L10n.tr("尚未连接后端")
      return false
    }
    do {
      try await service.clear(baseURL: baseURL)
      logs.removeAll()
      selectedIDs.removeAll()
      total = 0
      loadState = .empty
      return true
    } catch {
      writeError = error.localizedDescription
      return false
    }
  }

  func toggleSelection(_ log: BackendLog) {
    if selectedIDs.contains(log.id) {
      selectedIDs.remove(log.id)
    } else {
      selectedIDs.insert(log.id)
    }
  }

  func toggleSelectAllVisible() {
    let ids = Set(visibleLogs.map(\.id))
    if ids.isSubset(of: selectedIDs) {
      selectedIDs.subtract(ids)
    } else {
      selectedIDs.formUnion(ids)
    }
  }

  func exitSelectionMode() {
    selectedIDs.removeAll()
    isSelectionMode = false
  }

  func clearError() {
    writeError = nil
  }

  /// 从日志正文中提取方括号标签（如 `[Sub-Store]`、`[Cache]`），供用户点击快速填入过滤词。
  nonisolated static func extractTags(from message: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: #"\[([^\[\]\r\n]{1,28})\]"#) else {
      return []
    }
    let range = NSRange(message.startIndex..<message.endIndex, in: message)
    let matches = regex.matches(in: message, range: range)
    var seen = Set<String>()
    var tags: [String] = []
    for match in matches {
      guard match.numberOfRanges >= 2,
        let tagRange = Range(match.range(at: 1), in: message)
      else { continue }
      let tag = String(message[tagRange]).trimmingCharacters(in: .whitespacesAndNewlines)
      if !tag.isEmpty, seen.insert(tag).inserted {
        tags.append(tag)
      }
      if tags.count >= 4 { break }
    }
    return tags
  }
}
