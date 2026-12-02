import Foundation

enum FilesRoute: Hashable {
  case create(FileKind)
  case edit(String)
}
