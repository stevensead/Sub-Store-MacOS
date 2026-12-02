import Foundation

enum SubscriptionsRoute: Hashable, Identifiable, Sendable {
  case create(SubscriptionResourceKind)
  case editSubscription(String)
  case editCollection(String)

  var id: String {
    switch self {
    case .create(let kind): "create:\(kind.rawValue)"
    case .editSubscription(let name): "sub:\(name)"
    case .editCollection(let name): "col:\(name)"
    }
  }
}
