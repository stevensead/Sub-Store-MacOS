import Foundation

/// 按后端返回数组首次出现顺序保序去重并过滤空字符串，严格对齐官方 Web 前端 JS `Set` 语义，不做字母重排。
nonisolated func orderedUniqueTags(_ lists: [[String]]) -> [String] {
  var seen = Set<String>()
  var result: [String] = []
  for list in lists {
    for tag in list where !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      if seen.insert(tag).inserted {
        result.append(tag)
      }
    }
  }
  return result
}

enum ResourceTags {
  static func parse(_ value: String) -> [String] {
    var seen = Set<String>()
    return value.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  static func format(_ tags: [String]) -> String {
    var seen = Set<String>()

    return
      tags
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
      .joined(separator: ", ")
  }

  static func merged(_ suggestions: [String], selected: [String]) -> [String] {
    var seen = Set<String>()

    return (selected + suggestions)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }
}
