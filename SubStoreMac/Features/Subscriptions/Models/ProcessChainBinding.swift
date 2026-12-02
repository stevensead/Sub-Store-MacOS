import SwiftUI

/// 处理器链安全启用绑定辅助：删除处理器或动画退场期间按 ID 精确定位，彻底避免越界崩溃。
enum ProcessChainBinding {
  static func resolvedProcessIndex(
    for process: SubscriptionProcess,
    fallbackIndex: Int,
    in processes: [SubscriptionProcess]
  ) -> Int? {
    if let id = process.id {
      return processes.firstIndex(where: { $0.id == id })
    }
    guard processes.indices.contains(fallbackIndex) else { return nil }
    return fallbackIndex
  }

  @MainActor
  static func makeEnabledBinding(
    for process: SubscriptionProcess,
    fallbackIndex: Int,
    processes: Binding<[SubscriptionProcess]>
  ) -> Binding<Bool> {
    Binding(
      get: {
        let current = processes.wrappedValue
        guard
          let resolved = resolvedProcessIndex(
            for: process,
            fallbackIndex: fallbackIndex,
            in: current
          )
        else {
          return false
        }
        return current[resolved].disabled != true
      },
      set: { isEnabled in
        let current = processes.wrappedValue
        guard
          let resolved = resolvedProcessIndex(
            for: process,
            fallbackIndex: fallbackIndex,
            in: current
          )
        else {
          return
        }
        processes.wrappedValue[resolved].disabled = !isEnabled
      }
    )
  }
}
