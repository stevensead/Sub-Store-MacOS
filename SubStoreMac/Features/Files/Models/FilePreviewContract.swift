import Foundation

enum FilePreviewSide: String, CaseIterable, Identifiable, Sendable {
  case original
  case processed

  var id: Self { self }
  var title: String { self == .original ? L10n.tr("原始内容") : L10n.tr("处理后内容") }
}

enum FilePreviewContract {
  static func content(_ result: FilePreviewResult, side: FilePreviewSide) -> String {
    side == .original ? result.original ?? L10n.tr("无原始内容") : result.processed
  }

  static func filteredContent(_ content: String, query: String) -> String {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return content }

    return
      content
      .split(separator: "\n", omittingEmptySubsequences: false)
      .filter { $0.localizedCaseInsensitiveContains(query) }
      .joined(separator: "\n")
  }
}
