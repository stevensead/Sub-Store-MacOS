import Observation

/// 按 Key 细粒度隔离的可观察状态槽位容器（`@MainActor` 严格并发安全）。
///
/// 当列表中的单条订阅流量拉取或单节点测速结果更新时，仅读取该 `Key` 的视图会重绘，
/// 避免直接观察整个字典导致的整表级联刷新。
@MainActor
final class ObservedByKey<Key: Hashable, Value> {
  /// 槽位一经创建便保留在字典中，确保在值尚未到达前读取某 Key 的视图在后续写入时也能收到通知。
  private var slots: [Key: ObservedValue<Value>] = [:]

  subscript(key: Key) -> Value? {
    get { slot(for: key).value }
    set { slot(for: key).value = newValue }
  }

  /// 是否已为该 `Key` 分配过观察槽位。
  func hasSlot(forKey key: Key) -> Bool {
    slots[key] != nil
  }

  /// 当前是否无任何非空值（非观察遍历，供测试与诊断使用）。
  var isEmpty: Bool {
    slots.values.allSatisfy { $0.value == nil }
  }

  /// 清空指定 `Key` 的值（保留槽位以持续追踪后续写入）。
  func removeValue(forKey key: Key) {
    slots[key]?.value = nil
  }

  /// 清空全部已存值，并按需移除所有槽位。
  func removeAll(keepingSlots: Bool = true) {
    for slot in slots.values {
      slot.value = nil
    }
    if !keepingSlots {
      slots.removeAll()
    }
  }

  private func slot(for key: Key) -> ObservedValue<Value> {
    if let existing = slots[key] {
      return existing
    }
    let created = ObservedValue<Value>()
    slots[key] = created
    return created
  }
}

/// 单个 Key 对应的独立 `@Observable` 槽位。
@MainActor
@Observable
final class ObservedValue<Value> {
  var value: Value?
}
