import Foundation

enum ProcessPreviewContract {
  static let nonPreviewableTypes: Set<String> = ["Response Transformer"]

  static func canPreview(_ process: SubscriptionProcess) -> Bool {
    !nonPreviewableTypes.contains(process.type)
  }

  static func processesForPreview(
    _ processes: [SubscriptionProcess],
    excluding excludedIDs: Set<String>
  ) -> [SubscriptionProcess] {
    processes.filter { process in
      canPreview(process)
        && !(process.id.map(excludedIDs.contains) ?? false)
    }
  }
}
