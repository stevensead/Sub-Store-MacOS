import Foundation

struct ResourceSourceSelection: Equatable, Sendable {
  let groupID: String
  let itemID: String
}

struct ResourceSourceItem: Identifiable, Equatable, Sendable {
  let id: String
  let title: String
  var isAvailable = true
}

struct ResourceSourceGroup: Identifiable, Equatable, Sendable {
  let id: String
  let title: String
  let systemImage: String
  var items: [ResourceSourceItem]
}

extension [ResourceSourceGroup] {
  func contains(_ selection: ResourceSourceSelection) -> Bool {
    first { $0.id == selection.groupID }?.items.contains { $0.id == selection.itemID }
      == true
  }
}
