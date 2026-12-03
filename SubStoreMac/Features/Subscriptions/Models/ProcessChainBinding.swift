import SwiftUI

/// 处理器链安全绑定与单步内联同步契约：
/// - 删除处理器或动画退场期间按 ID 精确定位，彻底避免越界崩溃；
/// - 为内联卡片提供 `SubscriptionProcess`、`OperatorVisualDraft`、`ScriptProcessDraft` 与单步 JSON 双向同步能力，
///   全链路严格保留未知扩展字段（`preservedArguments`）与处理器元数据。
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

  /// 安全定位单条处理器的双向 `Binding<SubscriptionProcess>`，删除退场期间不会越界。
  @MainActor
  static func makeProcessBinding(
    for process: SubscriptionProcess,
    fallbackIndex: Int,
    processes: Binding<[SubscriptionProcess]>
  ) -> Binding<SubscriptionProcess> {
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
          return process
        }
        return current[resolved]
      },
      set: { updated in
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
        processes.wrappedValue[resolved] = updated
      }
    )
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

  /// 非脚本处理器可视化草稿双向绑定：读写实时经过 `OperatorArgumentsContract`，保留全部未知扩展字段。
  @MainActor
  static func makeVisualDraftBinding(
    for process: Binding<SubscriptionProcess>
  ) -> Binding<OperatorVisualDraft> {
    Binding(
      get: { OperatorArgumentsContract.draft(from: process.wrappedValue) },
      set: { newDraft in
        process.wrappedValue = OperatorArgumentsContract.applying(
          newDraft,
          to: process.wrappedValue
        )
      }
    )
  }

  /// 脚本处理器草稿双向绑定：读写实时经过 `ScriptProcessContract`，保留全部未知扩展字段。
  @MainActor
  static func makeScriptDraftBinding(
    for process: Binding<SubscriptionProcess>
  ) -> Binding<ScriptProcessDraft> {
    Binding(
      get: { ScriptProcessContract.draft(from: process.wrappedValue) },
      set: { newDraft in
        process.wrappedValue = ScriptProcessContract.applying(
          newDraft,
          to: process.wrappedValue
        )
      }
    )
  }
}

/// 单步内联「表单 ↔ JSON」模式切换无损同步契约。
nonisolated enum InlineProcessJSONContract {
  /// 将单步处理器的 `args` 编码为可读格式化 JSON 文本。
  static func encodeArguments(of process: SubscriptionProcess) -> String {
    OperatorArgumentsContract.prettyJSONString(from: process.args)
  }

  /// 解析单步 JSON 文本并写回 `process.args`，保持处理器 `id`、`type`、`customName`、`disabled` 与未知扩展字段无损。
  static func applyingArgumentsJSON(
    _ jsonText: String,
    to process: SubscriptionProcess
  ) throws -> SubscriptionProcess {
    let parsed = try OperatorArgumentsContract.parseJSONValue(from: jsonText)
    var updated = process
    updated.args = parsed
    return updated
  }

  /// 在「表单 ↔ JSON」之间切换时，校验文本并同步返回最新处理器与格式化 JSON。
  static func synchronizeFromJSON(
    _ jsonText: String,
    into process: SubscriptionProcess
  ) throws -> (process: SubscriptionProcess, formattedJSON: String) {
    let updated = try applyingArgumentsJSON(jsonText, to: process)
    return (updated, encodeArguments(of: updated))
  }
}
