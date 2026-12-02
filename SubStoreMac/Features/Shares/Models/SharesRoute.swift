import Foundation

enum SharesRoute: Hashable {
  case create
  case createSource(type: ShareResourceType, name: String)
  case edit(type: ShareResourceType, name: String, token: String)
}

struct ShareSourceRoute: Hashable {
  let type: ShareResourceType
  let name: String
}
