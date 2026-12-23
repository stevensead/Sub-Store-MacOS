import Foundation

/// 常用快捷配置（`Quick Setting Operator` / CommonBlock）的 9 项参数键，1:1 对齐 Sub-Store 前端 v2.34.6。
nonisolated enum QuickSettingOptionKey: String, CaseIterable, Identifiable, Hashable, Sendable {
  case useless = "useless"
  case udp = "udp"
  case scert = "scert"
  case tfo = "tfo"
  case vmessAEAD = "vmess aead"
  case reuse = "reuse"
  case blockQuic = "block-quic"
  case ecn = "ecn"
  case ipVersion = "ip-version"

  enum ControlKind: Equatable, Sendable {
    case segmented
    case picker
  }

  struct OptionChoice: Identifiable, Equatable, Hashable, Sendable {
    let value: String
    let title: String

    var id: String { value }
  }

  var id: String { rawValue }

  /// 展示标题。
  var title: String {
    switch self {
    case .useless: L10n.tr("过滤无用节点")
    case .udp: L10n.tr("UDP 转发")
    case .scert: L10n.tr("跳过证书验证")
    case .tfo: "TCP Fast Open"
    case .vmessAEAD: "VMess AEAD"
    case .reuse: L10n.tr("连接复用")
    case .blockQuic: L10n.tr("阻止 QUIC")
    case .ecn: "ECN"
    case .ipVersion: L10n.tr("IP 版本")
    }
  }

  /// 未配置时的哨兵值（与后端约定一致）。
  var emptyValue: String {
    self == .useless ? "DISABLED" : "DEFAULT"
  }

  /// 点击 Chip 首次启用时的默认值。
  var defaultEnabledValue: String {
    switch self {
    case .blockQuic, .ecn:
      "auto"
    case .ipVersion:
      "dual"
    default:
      "ENABLED"
    }
  }

  /// 控件形态。
  var controlKind: ControlKind {
    self == .ipVersion ? .picker : .segmented
  }

  /// 可选值列表。
  var choices: [OptionChoice] {
    switch self {
    case .useless, .udp, .scert, .tfo, .vmessAEAD, .reuse:
      [
        OptionChoice(value: "ENABLED", title: L10n.tr("开启")),
        OptionChoice(value: "DISABLED", title: L10n.tr("关闭")),
      ]
    case .blockQuic, .ecn:
      [
        OptionChoice(value: "auto", title: L10n.tr("自动")),
        OptionChoice(value: "on", title: L10n.tr("开启")),
        OptionChoice(value: "off", title: L10n.tr("关闭")),
      ]
    case .ipVersion:
      [
        OptionChoice(value: "dual", title: L10n.tr("双栈 (dual)")),
        OptionChoice(value: "v4-only", title: L10n.tr("仅 IPv4")),
        OptionChoice(value: "v6-only", title: L10n.tr("仅 IPv6")),
        OptionChoice(value: "prefer-v4", title: L10n.tr("优先 IPv4")),
        OptionChoice(value: "prefer-v6", title: L10n.tr("优先 IPv6")),
      ]
    }
  }

  /// 兼容后端历史遗留值并规范化。
  func normalizedValue(from raw: String?) -> String {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
    else {
      return emptyValue
    }
    if self == .ecn {
      if trimmed == "ENABLED" { return "on" }
      if trimmed == "DISABLED" { return "off" }
    }
    return trimmed
  }
}

/// `Quick Setting Operator` 强类型草稿，支持未知字段无损保留。
nonisolated struct QuickSettingDraft: Equatable, Sendable {
  var id: String?
  var customName: String?
  var disabled: Bool?
  var values: [QuickSettingOptionKey: String]
  var preservedArguments: [String: JSONValue]

  init(
    id: String? = nil,
    customName: String? = nil,
    disabled: Bool? = nil,
    values: [QuickSettingOptionKey: String] = Self.defaultValues,
    preservedArguments: [String: JSONValue] = [:]
  ) {
    self.id = id
    self.customName = customName
    self.disabled = disabled
    var merged = Self.defaultValues
    for (key, value) in values {
      merged[key] = key.normalizedValue(from: value)
    }
    self.values = merged
    self.preservedArguments = preservedArguments
  }

  static var defaultValues: [QuickSettingOptionKey: String] {
    Dictionary(uniqueKeysWithValues: QuickSettingOptionKey.allCases.map { ($0, $0.emptyValue) })
  }

  /// 读取某项当前值。
  func value(for key: QuickSettingOptionKey) -> String {
    values[key] ?? key.emptyValue
  }

  /// 更新某项当前值。
  mutating func setValue(_ value: String, for key: QuickSettingOptionKey) {
    values[key] = key.normalizedValue(from: value)
  }

  /// 该项是否已被配置（不等于 `emptyValue`）。
  func isConfigured(_ key: QuickSettingOptionKey) -> Bool {
    let current = value(for: key)
    return !current.isEmpty && current != key.emptyValue
  }

  /// 已启用配置的项，按官方顺序排列。
  var configuredKeys: [QuickSettingOptionKey] {
    QuickSettingOptionKey.allCases.filter(isConfigured)
  }

  /// 已启用项数量。
  var configuredCount: Int {
    configuredKeys.count
  }

  /// 启用指定项（写入其默认启用值）。
  mutating func enable(_ key: QuickSettingOptionKey) {
    guard !isConfigured(key) else { return }
    values[key] = key.defaultEnabledValue
  }

  /// 移除指定项（重置回 `emptyValue`）。
  mutating func remove(_ key: QuickSettingOptionKey) {
    values[key] = key.emptyValue
  }

  /// 切换指定项的启用状态。
  mutating func toggle(_ key: QuickSettingOptionKey) {
    if isConfigured(key) {
      remove(key)
    } else {
      enable(key)
    }
  }
}

/// `Quick Setting Operator` 双向序列化与兼容迁移契约。
nonisolated enum QuickSettingContract {
  static let processType = "Quick Setting Operator"

  /// 从后端 `process` 列表中拆分首条 `Quick Setting Operator` 与其余普通处理器列表。
  static func extract(
    from processes: [SubscriptionProcess]
  ) -> (quickSetting: QuickSettingDraft, remainingProcesses: [SubscriptionProcess]) {
    let quickProcess = processes.first { $0.type == processType }
    let remaining = processes.filter { $0.type != processType }
    return (draft(from: quickProcess), remaining)
  }

  /// 将 `Quick Setting Operator` 节点解析为强类型草稿，兼容 `ecn` 旧值并保留未知字段。
  static func draft(from process: SubscriptionProcess?) -> QuickSettingDraft {
    guard let process else {
      return QuickSettingDraft()
    }
    var arguments: [String: JSONValue] = [:]
    if case .object(let object) = process.args {
      arguments = object
    }

    var values = QuickSettingDraft.defaultValues
    for key in QuickSettingOptionKey.allCases {
      if let raw = arguments.removeValue(forKey: key.rawValue) {
        if case .string(let text) = raw {
          values[key] = key.normalizedValue(from: text)
        } else {
          values[key] = key.emptyValue
        }
      }
    }

    return QuickSettingDraft(
      id: process.id,
      customName: process.customName,
      disabled: process.disabled,
      values: values,
      preservedArguments: arguments
    )
  }

  /// 将强类型草稿序列化为标准 `Quick Setting Operator` 处理器，始终置于 `process` 数组首部。
  static func makeProcess(from draft: QuickSettingDraft) -> SubscriptionProcess {
    var arguments = draft.preservedArguments
    for key in QuickSettingOptionKey.allCases {
      arguments[key.rawValue] = .string(draft.value(for: key))
    }
    return SubscriptionProcess(
      type: processType,
      id: draft.id,
      customName: draft.customName,
      args: .object(arguments),
      disabled: draft.disabled
    )
  }
}
