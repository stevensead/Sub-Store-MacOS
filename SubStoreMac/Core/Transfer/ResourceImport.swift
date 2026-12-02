import Foundation

enum ResourceImportKind: Equatable, Sendable {
  case subscriptions
  case files
  case backup
}

enum ResourceImportClassifier {
  static func classify(data: Data, filename: String) -> ResourceImportKind {
    if filename.localizedCaseInsensitiveContains("backup") {
      return .backup
    }
    guard let object = try? JSONSerialization.jsonObject(with: data) else {
      return .files
    }
    if let dictionary = object as? [String: Any] {
      if dictionary["subscriptions"] != nil
        || dictionary["collections"] != nil
        || dictionary["files"] != nil
      {
        return .backup
      }
      return isFileDefinition(dictionary) ? .files : .subscriptions
    }
    if let items = object as? [[String: Any]],
      items.contains(where: isFileDefinition)
    {
      return .files
    }
    return .subscriptions
  }

  private static func isFileDefinition(_ value: [String: Any]) -> Bool {
    guard let type = value["type"] as? String else { return false }
    return ["file", "mihomoConfig", "mihomoProfile"].contains(type)
  }
}
