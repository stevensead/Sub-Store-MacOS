import Foundation

// MARK: - JSONValue 通用辅助访问

nonisolated extension JSONValue {
  var stringValue: String? {
    guard case .string(let value) = self else { return nil }
    return value
  }

  var numberValue: Double? {
    guard case .number(let value) = self else { return nil }
    return value
  }

  var objectValue: [String: JSONValue]? {
    guard case .object(let value) = self else { return nil }
    return value
  }

  var arrayValue: [JSONValue]? {
    guard case .array(let value) = self else { return nil }
    return value
  }

  /// 将后端可能以字符串或数字存储的标量统一转为去空白字符串。
  var scalarStringValue: String? {
    switch self {
    case .string(let text):
      return text.trimmingCharacters(in: .whitespacesAndNewlines)
    case .number(let number):
      if number.rounded(.towardZero) == number, number >= Double(Int.min), number <= Double(Int.max)
      {
        return String(Int(number))
      }
      return String(number)
    default:
      return nil
    }
  }
}

// MARK: - 1. Flag Operator（旗帜操作）

nonisolated struct FlagOperatorDraft: Equatable, Sendable {
  enum Mode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case add
    case remove

    var id: Self { self }
    var title: String { self == .add ? L10n.tr("添加旗帜") : L10n.tr("移除旗帜") }
  }

  enum TaiwanFlag: String, CaseIterable, Identifiable, Hashable, Sendable {
    case cn
    case ws
    case tw

    var id: Self { self }

    var title: String {
      switch self {
      case .cn: "🇨🇳 CN"
      case .ws: "🇼🇸 WS"
      case .tw: "🇹🇼 TW"
      }
    }

    var shortCode: String { rawValue.uppercased() }
  }

  var mode: Mode = .add
  var tw: TaiwanFlag = .cn
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> FlagOperatorDraft {
    var object = args?.objectValue ?? [:]
    let mode = object.removeValue(forKey: "mode")?.stringValue.flatMap(Mode.init(rawValue:)) ?? .add
    let tw =
      object.removeValue(forKey: "tw")?.stringValue.flatMap(TaiwanFlag.init(rawValue:)) ?? .cn
    return FlagOperatorDraft(mode: mode, tw: tw, preservedArguments: object)
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["mode"] = .string(mode.rawValue)
    object["tw"] = .string(tw.rawValue)
    return .object(object)
  }
}

// MARK: - 2. Sort Operator（节点排序）

nonisolated struct SortOperatorDraft: Equatable, Sendable {
  enum Order: String, CaseIterable, Identifiable, Hashable, Sendable {
    case asc
    case desc
    case random

    var id: Self { self }

    var title: String {
      switch self {
      case .asc: L10n.tr("正序排序")
      case .desc: L10n.tr("逆序排序")
      case .random: L10n.tr("随机排序")
      }
    }

    var subtitle: String {
      switch self {
      case .asc: L10n.tr("按节点名称 A → Z 升序排列")
      case .desc: L10n.tr("按节点名称 Z → A 降序排列")
      case .random: L10n.tr("每次拉取随机打乱节点顺序")
      }
    }
  }

  var order: Order = .asc

  static func parse(from args: JSONValue?) -> SortOperatorDraft {
    let order = args?.stringValue.flatMap(Order.init(rawValue:)) ?? .asc
    return SortOperatorDraft(order: order)
  }

  func encodeToJSONValue() -> JSONValue {
    .string(order.rawValue)
  }
}

// MARK: - 3. Resolve Domain Operator（域名解析）

nonisolated struct ResolveDomainOperatorDraft: Equatable, Sendable {
  enum Provider: String, CaseIterable, Identifiable, Hashable, Sendable {
    case google = "Google"
    case ipAPI = "IP-API"
    case cloudflare = "Cloudflare"
    case ali = "Ali"
    case tencent = "Tencent"
    case custom = "Custom"

    var id: Self { self }

    var title: String {
      switch self {
      case .google: "Google"
      case .ipAPI: "IP-API"
      case .cloudflare: "Cloudflare"
      case .ali: L10n.tr("阿里 DNS")
      case .tencent: L10n.tr("腾讯 DNS")
      case .custom: L10n.tr("自定义 DNS")
      }
    }
  }

  enum RecordType: String, CaseIterable, Identifiable, Hashable, Sendable {
    case ipv4 = "IPv4"
    case ipv6 = "IPv6"

    var id: Self { self }
    var title: String { rawValue }
  }

  enum FilterMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case disabled
    case removeFailed
    case ipOnly = "IPOnly"
    case ipv4Only = "IPv4Only"
    case ipv6Only = "IPv6Only"

    var id: Self { self }

    var title: String {
      switch self {
      case .disabled: L10n.tr("不过滤")
      case .removeFailed: L10n.tr("移除失败")
      case .ipOnly: L10n.tr("仅保留 IP")
      case .ipv4Only: L10n.tr("仅保留 IPv4")
      case .ipv6Only: L10n.tr("仅保留 IPv6")
      }
    }
  }

  enum ToggleMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case enabled
    case disabled

    var id: Self { self }
    var isEnabled: Bool { self == .enabled }
    var title: String { self == .enabled ? L10n.tr("开启") : L10n.tr("关闭") }
  }

  var provider: Provider = .custom
  var type: RecordType = .ipv4
  var filter: FilterMode = .disabled
  var cache: ToggleMode = .enabled
  var tlsSkipCertVerify: ToggleMode = .disabled
  var url: String = ""
  var edns: String = ""
  var dnsConcurrency: String = ""
  var concurrency: String = ""
  var timeout: String = ""
  var cacheTtl: String = ""
  var preservedArguments: [String: JSONValue] = [:]

  /// IP-API 仅支持 IPv4 解析。
  var hasIPAPIIPv6Conflict: Bool {
    provider == .ipAPI && type == .ipv6
  }

  static func parse(from args: JSONValue?) -> ResolveDomainOperatorDraft {
    var object = args?.objectValue ?? [:]
    let provider =
      object.removeValue(forKey: "provider")?.stringValue.flatMap(Provider.init(rawValue:))
      ?? .custom

    let rawType = object.removeValue(forKey: "type")?.stringValue ?? "IPv4"
    let normalizedType: RecordType = (rawType == "IP4P" || rawType == "IPv6") ? .ipv6 : .ipv4

    let filter =
      object.removeValue(forKey: "filter")?.stringValue.flatMap(FilterMode.init(rawValue:))
      ?? .disabled
    let cache =
      object.removeValue(forKey: "cache")?.stringValue.flatMap(ToggleMode.init(rawValue:))
      ?? .enabled
    let tlsSkip =
      object.removeValue(forKey: "tlsSkipCertVerify")?.stringValue.flatMap(
        ToggleMode.init(rawValue:))
      ?? .disabled

    let url = object.removeValue(forKey: "url")?.stringValue ?? ""
    let edns = object.removeValue(forKey: "edns")?.scalarStringValue ?? ""
    let dnsConcurrency = object.removeValue(forKey: "dnsConcurrency")?.scalarStringValue ?? ""
    let concurrency = object.removeValue(forKey: "concurrency")?.scalarStringValue ?? ""
    let timeout = object.removeValue(forKey: "timeout")?.scalarStringValue ?? ""
    let cacheTtl = object.removeValue(forKey: "cacheTtl")?.scalarStringValue ?? ""

    return ResolveDomainOperatorDraft(
      provider: provider,
      type: normalizedType,
      filter: filter,
      cache: cache,
      tlsSkipCertVerify: tlsSkip,
      url: url,
      edns: edns,
      dnsConcurrency: dnsConcurrency,
      concurrency: concurrency,
      timeout: timeout,
      cacheTtl: cacheTtl,
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["provider"] = .string(provider.rawValue)
    object["type"] = .string(type.rawValue)
    object["filter"] = .string(filter.rawValue)
    object["cache"] = .string(cache.rawValue)
    object["tlsSkipCertVerify"] = .string(tlsSkipCertVerify.rawValue)

    if provider == .custom {
      let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmedURL.isEmpty {
        object["url"] = .string(trimmedURL)
      }
      let trimmedDNSConcurrency = dnsConcurrency.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmedDNSConcurrency.isEmpty {
        object["dnsConcurrency"] = .string(trimmedDNSConcurrency)
      }
    }

    let trimmedEdns = edns.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedEdns.isEmpty {
      object["edns"] = .string(trimmedEdns)
    }

    let trimmedConcurrency = concurrency.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedConcurrency.isEmpty {
      object["concurrency"] = .string(trimmedConcurrency)
    }

    let trimmedTimeout = timeout.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedTimeout.isEmpty {
      object["timeout"] = .string(trimmedTimeout)
    }

    if cache == .enabled {
      let trimmedCacheTTL = cacheTtl.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmedCacheTTL.isEmpty {
        object["cacheTtl"] = .string(trimmedCacheTTL)
      }
    }

    return .object(object)
  }
}

// MARK: - 4. Region Filter（区域过滤）

nonisolated struct RegionFilterOption: Identifiable, Equatable, Hashable, Sendable {
  let code: String
  let flag: String
  let name: String

  var id: String { code }

  static var presets: [RegionFilterOption] {
    [
      RegionFilterOption(code: "HK", flag: "🇭🇰", name: L10n.tr("香港")),
      RegionFilterOption(code: "TW", flag: "🇹🇼", name: L10n.tr("台湾")),
      RegionFilterOption(code: "SG", flag: "🇸🇬", name: L10n.tr("新加坡")),
      RegionFilterOption(code: "JP", flag: "🇯🇵", name: L10n.tr("日本")),
      RegionFilterOption(code: "UK", flag: "🇬🇧", name: L10n.tr("英国")),
      RegionFilterOption(code: "US", flag: "🇺🇸", name: L10n.tr("美国")),
      RegionFilterOption(code: "DE", flag: "🇩🇪", name: L10n.tr("德国")),
      RegionFilterOption(code: "KR", flag: "🇰🇷", name: L10n.tr("韩国")),
    ]
  }
}

nonisolated struct RegionFilterDraft: Equatable, Sendable {
  var keep: Bool = true
  var values: [String] = []
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> RegionFilterDraft {
    if case .array(let legacyValues) = args {
      let codes = deduplicated(legacyValues.compactMap(\.stringValue))
      return RegionFilterDraft(keep: true, values: codes, preservedArguments: [:])
    }
    var object = args?.objectValue ?? [:]
    let keep = object.removeValue(forKey: "keep")?.boolValue ?? true
    let rawValues = object.removeValue(forKey: "value")?.arrayValue?.compactMap(\.stringValue) ?? []
    return RegionFilterDraft(
      keep: keep,
      values: deduplicated(rawValues),
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["keep"] = .bool(keep)
    object["value"] = .array(values.map(JSONValue.string))
    return .object(object)
  }

  mutating func toggle(_ code: String) {
    if let index = values.firstIndex(of: code) {
      values.remove(at: index)
    } else {
      values.append(code)
    }
  }

  /// 保留未知自定义地区码，仅切换 8 个预设地区。
  var customCodes: [String] {
    let presetSet = Set(RegionFilterOption.presets.map(\.code))
    return values.filter { !presetSet.contains($0) }
  }

  mutating func selectAllPresets() {
    let custom = customCodes
    values = RegionFilterOption.presets.map(\.code) + custom
  }

  mutating func invertPresets() {
    let currentSet = Set(values)
    let custom = customCodes
    values = RegionFilterOption.presets.map(\.code).filter { !currentSet.contains($0) } + custom
  }

  mutating func clearPresets() {
    values = customCodes
  }

  private static func deduplicated(_ items: [String]) -> [String] {
    var seen = Set<String>()
    return items.filter { seen.insert($0).inserted }
  }
}

// MARK: - 5. Type Filter（协议过滤，完整 31 种协议 1:1 对齐 v2.35.1）

nonisolated struct ProxyProtocolOption: Identifiable, Equatable, Hashable, Sendable {
  let code: String
  let displayName: String
  let isCommon: Bool

  var id: String { code }

  static let all: [ProxyProtocolOption] = [
    .init(code: "ss", displayName: "SS", isCommon: true),
    .init(code: "ssr", displayName: "SSR", isCommon: false),
    .init(code: "vmess", displayName: "VMess", isCommon: true),
    .init(code: "vless", displayName: "VLESS", isCommon: true),
    .init(code: "trojan", displayName: "Trojan", isCommon: true),
    .init(code: "http", displayName: "HTTP", isCommon: true),
    .init(code: "h2-connect", displayName: "H2-Connect", isCommon: false),
    .init(code: "socks5", displayName: "SOCKS5", isCommon: true),
    .init(code: "snell", displayName: "Snell", isCommon: true),
    .init(code: "tuic", displayName: "TUIC", isCommon: true),
    .init(code: "hysteria", displayName: "Hysteria", isCommon: false),
    .init(code: "hysteria2", displayName: "HY2", isCommon: true),
    .init(code: "juicity", displayName: "Juicity", isCommon: false),
    .init(code: "tsubasa", displayName: "Tsubasa", isCommon: false),
    .init(code: "mieru", displayName: "Mieru", isCommon: false),
    .init(code: "sudoku", displayName: "Sudoku", isCommon: false),
    .init(code: "masque", displayName: "MASQUE", isCommon: false),
    .init(code: "masque-surge", displayName: "MASQUE-Surge", isCommon: false),
    .init(code: "shadowquic", displayName: "ShadowQUIC", isCommon: false),
    .init(code: "naive", displayName: "Naive", isCommon: false),
    .init(code: "anytls", displayName: "AnyTLS", isCommon: true),
    .init(code: "trusttunnel", displayName: "TrustTunnel", isCommon: false),
    .init(code: "openvpn", displayName: "OpenVPN", isCommon: false),
    .init(code: "gost-relay", displayName: "GOST-Relay", isCommon: false),
    .init(code: "zerotier", displayName: "ZeroTier", isCommon: false),
    .init(code: "tailscale", displayName: "Tailscale", isCommon: false),
    .init(code: "easytier", displayName: "EasyTier", isCommon: false),
    .init(code: "wireguard", displayName: "WireGuard", isCommon: true),
    .init(code: "ssh", displayName: "SSH", isCommon: false),
    .init(code: "external", displayName: "External", isCommon: false),
    .init(code: "direct", displayName: "Direct", isCommon: false),
  ]

  static let common: [ProxyProtocolOption] = all.filter(\.isCommon)

  static func displayTitle(for code: String) -> String {
    all.first { $0.code == code }?.displayName ?? code.uppercased()
  }
}

nonisolated struct TypeFilterDraft: Equatable, Sendable {
  var keep: Bool = true
  var values: [String] = []
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> TypeFilterDraft {
    if case .array(let legacyValues) = args {
      let types = deduplicated(legacyValues.compactMap(\.stringValue))
      return TypeFilterDraft(keep: true, values: types, preservedArguments: [:])
    }
    var object = args?.objectValue ?? [:]
    let keep = object.removeValue(forKey: "keep")?.boolValue ?? true
    let rawValues = object.removeValue(forKey: "value")?.arrayValue?.compactMap(\.stringValue) ?? []
    return TypeFilterDraft(
      keep: keep,
      values: deduplicated(rawValues),
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["keep"] = .bool(keep)
    object["value"] = .array(values.map(JSONValue.string))
    return .object(object)
  }

  mutating func toggle(_ code: String) {
    if let index = values.firstIndex(of: code) {
      values.remove(at: index)
    } else {
      values.append(code)
    }
  }

  var customCodes: [String] {
    let known = Set(ProxyProtocolOption.all.map(\.code))
    return values.filter { !known.contains($0) }
  }

  mutating func selectAll() {
    values = ProxyProtocolOption.all.map(\.code) + customCodes
  }

  mutating func selectCommon() {
    values = ProxyProtocolOption.common.map(\.code) + customCodes
  }

  mutating func clearKnown() {
    values = customCodes
  }

  private static func deduplicated(_ items: [String]) -> [String] {
    var seen = Set<String>()
    return items.filter { seen.insert($0).inserted }
  }
}

// MARK: - 6-9. 正则规则家族（Regex Filter / Sort / Delete / Rename）

nonisolated struct RegexPatternRule: Identifiable, Equatable, Hashable, Sendable {
  var id: UUID
  var pattern: String

  init(id: UUID = UUID(), pattern: String) {
    self.id = id
    self.pattern = pattern
  }

  /// 使用系统 `NSRegularExpression` 做非阻塞语法提示校验。
  var syntaxError: String? {
    RegexSyntaxChecker.validationMessage(for: pattern)
  }
}

nonisolated struct RegexRenameRule: Identifiable, Equatable, Sendable {
  var id: UUID
  var expr: String
  var now: String
  var preservedFields: [String: JSONValue]

  init(
    id: UUID = UUID(),
    expr: String,
    now: String,
    preservedFields: [String: JSONValue] = [:]
  ) {
    self.id = id
    self.expr = expr
    self.now = now
    self.preservedFields = preservedFields
  }

  var syntaxError: String? {
    RegexSyntaxChecker.validationMessage(for: expr)
  }
}

nonisolated enum RegexSyntaxChecker {
  static func validationMessage(for pattern: String) -> String? {
    guard !pattern.isEmpty else { return nil }
    do {
      _ = try NSRegularExpression(pattern: pattern, options: [])
      return nil
    } catch {
      return error.localizedDescription
    }
  }
}

nonisolated struct RegexFilterDraft: Equatable, Sendable {
  var keep: Bool = true
  var rules: [RegexPatternRule] = []
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> RegexFilterDraft {
    var object = args?.objectValue ?? [:]
    let keep = object.removeValue(forKey: "keep")?.boolValue ?? true
    let patterns = object.removeValue(forKey: "regex")?.arrayValue?.compactMap(\.stringValue) ?? []
    return RegexFilterDraft(
      keep: keep,
      rules: patterns.map { RegexPatternRule(pattern: $0) },
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["keep"] = .bool(keep)
    object["regex"] = .array(rules.map { .string($0.pattern) })
    return .object(object)
  }
}

nonisolated struct RegexSortOperatorDraft: Equatable, Sendable {
  enum Order: String, CaseIterable, Identifiable, Hashable, Sendable {
    case asc
    case desc
    case original

    var id: Self { self }

    var title: String {
      switch self {
      case .asc: L10n.tr("正序 (asc)")
      case .desc: L10n.tr("逆序 (desc)")
      case .original: L10n.tr("原序 (original)")
      }
    }
  }

  var order: Order = .asc
  var expressions: [RegexPatternRule] = []
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> RegexSortOperatorDraft {
    if case .array(let legacyValues) = args {
      let patterns = legacyValues.compactMap(\.stringValue)
      return RegexSortOperatorDraft(
        order: .asc,
        expressions: patterns.map { RegexPatternRule(pattern: $0) },
        preservedArguments: [:]
      )
    }
    var object = args?.objectValue ?? [:]
    let order =
      object.removeValue(forKey: "order")?.stringValue.flatMap(Order.init(rawValue:)) ?? .asc
    let patterns =
      object.removeValue(forKey: "expressions")?.arrayValue?.compactMap(\.stringValue) ?? []
    return RegexSortOperatorDraft(
      order: order,
      expressions: patterns.map { RegexPatternRule(pattern: $0) },
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["order"] = .string(order.rawValue)
    object["expressions"] = .array(expressions.map { .string($0.pattern) })
    return .object(object)
  }
}

nonisolated struct RegexDeleteOperatorDraft: Equatable, Sendable {
  var expressions: [RegexPatternRule] = []

  static func parse(from args: JSONValue?) -> RegexDeleteOperatorDraft {
    let patterns = args?.arrayValue?.compactMap(\.stringValue) ?? []
    return RegexDeleteOperatorDraft(expressions: patterns.map { RegexPatternRule(pattern: $0) })
  }

  func encodeToJSONValue() -> JSONValue {
    .array(expressions.map { .string($0.pattern) })
  }
}

nonisolated struct RegexRenameOperatorDraft: Equatable, Sendable {
  var rules: [RegexRenameRule] = []

  static func parse(from args: JSONValue?) -> RegexRenameOperatorDraft {
    let items = args?.arrayValue ?? []
    let parsed: [RegexRenameRule] = items.compactMap { item in
      guard var object = item.objectValue else { return nil }
      let expr = object.removeValue(forKey: "expr")?.stringValue ?? ""
      let now = object.removeValue(forKey: "now")?.stringValue ?? ""
      return RegexRenameRule(expr: expr, now: now, preservedFields: object)
    }
    return RegexRenameOperatorDraft(rules: parsed)
  }

  func encodeToJSONValue() -> JSONValue {
    .array(
      rules.map { rule in
        var object = rule.preservedFields
        object["expr"] = .string(rule.expr)
        object["now"] = .string(rule.now)
        return .object(object)
      }
    )
  }
}

// MARK: - 10. Handle Duplicate Operator（节点去重）

nonisolated struct HandleDuplicateOperatorDraft: Equatable, Sendable {
  enum Action: String, CaseIterable, Identifiable, Hashable, Sendable {
    case rename
    case delete

    var id: Self { self }
    var title: String { self == .rename ? L10n.tr("重命名加序号") : L10n.tr("删除重复") }
  }

  enum Position: String, CaseIterable, Identifiable, Hashable, Sendable {
    case front
    case back

    var id: Self { self }
    var title: String { self == .front ? L10n.tr("前缀 (front)") : L10n.tr("后缀 (back)") }
    var shortTitle: String { self == .front ? L10n.tr("前缀") : L10n.tr("后缀") }
  }

  struct TemplatePreset: Identifiable, Equatable, Sendable {
    let title: String
    let value: String

    var id: String { value }

    static var all: [TemplatePreset] {
      [
        .init(title: L10n.tr("数字 0-9"), value: "0 1 2 3 4 5 6 7 8 9"),
        .init(title: L10n.tr("两位 01-09"), value: "00 01 02 03 04 05 06 07 08 09"),
        .init(title: L10n.tr("圆圈 ①-⑨"), value: "⓪ ① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨"),
        .init(title: L10n.tr("罗马 Ⅰ-Ⅸ"), value: "〇 Ⅰ Ⅱ Ⅲ Ⅳ Ⅴ Ⅵ Ⅶ Ⅷ Ⅸ"),
        .init(title: L10n.tr("中文 一-九"), value: "零 一 二 三 四 五 六 七 八 九"),
      ]
    }
  }

  static let presetFields: [String] = ["name", "server", "port", "type"]

  var fields: [String] = ["name"]
  var action: Action = .rename
  var position: Position = .back
  var template: String = "0 1 2 3 4 5 6 7 8 9"
  var link: String = "-"
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> HandleDuplicateOperatorDraft {
    var object = args?.objectValue ?? [:]
    let action =
      object.removeValue(forKey: "action")?.stringValue.flatMap(Action.init(rawValue:)) ?? .rename
    let position =
      object.removeValue(forKey: "position")?.stringValue.flatMap(Position.init(rawValue:)) ?? .back
    let template = object.removeValue(forKey: "template")?.stringValue ?? "0 1 2 3 4 5 6 7 8 9"
    let link = object.removeValue(forKey: "link")?.stringValue ?? "-"
    let parsedFields =
      object.removeValue(forKey: "field")?.arrayValue?.compactMap(\.stringValue) ?? ["name"]

    return HandleDuplicateOperatorDraft(
      fields: parsedFields.isEmpty ? ["name"] : parsedFields,
      action: action,
      position: position,
      template: template,
      link: link,
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    let normalizedFields = fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    object["field"] = .array(
      (normalizedFields.isEmpty ? ["name"] : normalizedFields).map(JSONValue.string))
    object["action"] = .string(action.rawValue)
    object["position"] = .string(position.rawValue)
    object["template"] = .string(template)
    object["link"] = .string(link)
    return .object(object)
  }

  /// 根据当前 `position` + `link` + `template` 生成实时命名预览（默认示例：`香港-1 · 香港-2 · 香港-3`）。
  func previewRenamedSamples(baseName: String = L10n.tr("香港"), count: Int = 3) -> [String] {
    let tokens =
      template
      .split(whereSeparator: \.isWhitespace)
      .map(String.init)
    return (1...max(count, 1)).map { number in
      let formattedIndex = formatIndex(number, tokens: tokens)
      switch position {
      case .front:
        return "\(formattedIndex)\(link)\(baseName)"
      case .back:
        return "\(baseName)\(link)\(formattedIndex)"
      }
    }
  }

  private func formatIndex(_ number: Int, tokens: [String]) -> String {
    guard !tokens.isEmpty else { return "\(number)" }
    // Sub-Store 后端标准 10 符号位映射：按十进制每位映射到 tokens[0...9]
    if tokens.count == 10 {
      if tokens.allSatisfy({ $0.count > 1 }), number < tokens.count {
        return tokens[number]
      }
      let digits = String(number).compactMap { Int(String($0)) }
      return digits.map { tokens[$0] }.joined()
    }
    if number < tokens.count {
      return tokens[number]
    }
    if number - 1 < tokens.count {
      return tokens[number - 1]
    }
    return "\(number)"
  }
}

// MARK: - 11. Add Proxies From Subscription Operator（从订阅添加节点，Mihomo 专用）

nonisolated struct AddProxiesFromSubscriptionDraft: Equatable, Sendable {
  enum SourceType: String, CaseIterable, Identifiable, Hashable, Sendable {
    case subscription
    case collection

    var id: Self { self }
    var title: String { self == .subscription ? L10n.tr("单条订阅") : L10n.tr("组合订阅") }
    var shortTitle: String { self == .subscription ? L10n.tr("订阅") : L10n.tr("组合") }
  }

  enum Position: String, CaseIterable, Identifiable, Hashable, Sendable {
    case replace
    case front
    case back

    var id: Self { self }

    var title: String {
      switch self {
      case .replace: L10n.tr("替换原有")
      case .front: L10n.tr("插入顶部")
      case .back: L10n.tr("追加底部")
      }
    }

    var summaryTitle: String {
      switch self {
      case .replace: L10n.tr("替换 proxies")
      case .front: L10n.tr("插入顶部")
      case .back: L10n.tr("追加底部")
      }
    }
  }

  var sourceType: SourceType = .subscription
  var sourceName: String = ""
  var includeUnsupportedProxy: Bool = false
  var position: Position = .replace
  var preservedArguments: [String: JSONValue] = [:]

  static func parse(from args: JSONValue?) -> AddProxiesFromSubscriptionDraft {
    var object = args?.objectValue ?? [:]
    let sourceType =
      object.removeValue(forKey: "sourceType")?.stringValue.flatMap(SourceType.init(rawValue:))
      ?? .subscription
    let sourceName = object.removeValue(forKey: "sourceName")?.stringValue ?? ""
    let includeUnsupported =
      object.removeValue(forKey: "includeUnsupportedProxy")?.boolValue ?? false
    let position =
      object.removeValue(forKey: "position")?.stringValue.flatMap(Position.init(rawValue:))
      ?? .replace

    return AddProxiesFromSubscriptionDraft(
      sourceType: sourceType,
      sourceName: sourceName,
      includeUnsupportedProxy: includeUnsupported,
      position: position,
      preservedArguments: object
    )
  }

  func encodeToJSONValue() -> JSONValue {
    var object = preservedArguments
    object["sourceType"] = .string(sourceType.rawValue)
    object["sourceName"] = .string(sourceName.trimmingCharacters(in: .whitespacesAndNewlines))
    object["includeUnsupportedProxy"] = .bool(includeUnsupportedProxy)
    object["position"] = .string(position.rawValue)
    return .object(object)
  }
}

// MARK: - 统一 11 种非脚本可视化操作符枚举与契约入口

nonisolated enum OperatorVisualDraft: Equatable, Sendable {
  case flag(FlagOperatorDraft)
  case sort(SortOperatorDraft)
  case resolveDomain(ResolveDomainOperatorDraft)
  case regionFilter(RegionFilterDraft)
  case typeFilter(TypeFilterDraft)
  case regexFilter(RegexFilterDraft)
  case regexSort(RegexSortOperatorDraft)
  case regexDelete(RegexDeleteOperatorDraft)
  case regexRename(RegexRenameOperatorDraft)
  case handleDuplicate(HandleDuplicateOperatorDraft)
  case addProxiesFromSubscription(AddProxiesFromSubscriptionDraft)
  case unsupported(JSONValue?)

  var supportsVisualForm: Bool {
    if case .unsupported = self { return false }
    return true
  }

  func encodeToJSONValue() -> JSONValue? {
    switch self {
    case .flag(let draft): draft.encodeToJSONValue()
    case .sort(let draft): draft.encodeToJSONValue()
    case .resolveDomain(let draft): draft.encodeToJSONValue()
    case .regionFilter(let draft): draft.encodeToJSONValue()
    case .typeFilter(let draft): draft.encodeToJSONValue()
    case .regexFilter(let draft): draft.encodeToJSONValue()
    case .regexSort(let draft): draft.encodeToJSONValue()
    case .regexDelete(let draft): draft.encodeToJSONValue()
    case .regexRename(let draft): draft.encodeToJSONValue()
    case .handleDuplicate(let draft): draft.encodeToJSONValue()
    case .addProxiesFromSubscription(let draft): draft.encodeToJSONValue()
    case .unsupported(let value): value
    }
  }
}

nonisolated enum OperatorArgumentsContract {
  static let visualSupportedTypes: Set<String> = [
    "Flag Operator",
    "Sort Operator",
    "Resolve Domain Operator",
    "Region Filter",
    "Type Filter",
    "Regex Filter",
    "Regex Sort Operator",
    "Regex Delete Operator",
    "Regex Rename Operator",
    "Handle Duplicate Operator",
    "Add Proxies From Subscription Operator",
  ]

  static func supportsVisualForm(_ type: String) -> Bool {
    visualSupportedTypes.contains(type)
  }

  static func draft(from process: SubscriptionProcess) -> OperatorVisualDraft {
    draft(type: process.type, args: process.args)
  }

  static func draft(type: String, args: JSONValue?) -> OperatorVisualDraft {
    switch type {
    case "Flag Operator":
      .flag(FlagOperatorDraft.parse(from: args))
    case "Sort Operator":
      .sort(SortOperatorDraft.parse(from: args))
    case "Resolve Domain Operator":
      .resolveDomain(ResolveDomainOperatorDraft.parse(from: args))
    case "Region Filter":
      .regionFilter(RegionFilterDraft.parse(from: args))
    case "Type Filter":
      .typeFilter(TypeFilterDraft.parse(from: args))
    case "Regex Filter":
      .regexFilter(RegexFilterDraft.parse(from: args))
    case "Regex Sort Operator":
      .regexSort(RegexSortOperatorDraft.parse(from: args))
    case "Regex Delete Operator":
      .regexDelete(RegexDeleteOperatorDraft.parse(from: args))
    case "Regex Rename Operator":
      .regexRename(RegexRenameOperatorDraft.parse(from: args))
    case "Handle Duplicate Operator":
      .handleDuplicate(HandleDuplicateOperatorDraft.parse(from: args))
    case "Add Proxies From Subscription Operator":
      .addProxiesFromSubscription(AddProxiesFromSubscriptionDraft.parse(from: args))
    default:
      .unsupported(args)
    }
  }

  static func applying(
    _ draft: OperatorVisualDraft,
    to process: SubscriptionProcess
  ) -> SubscriptionProcess {
    var updated = process
    updated.args = draft.encodeToJSONValue()
    return updated
  }

  /// 将任意 `JSONValue?` 编码为格式化 JSON 文本，供 JSON 原文模式展示。
  static func prettyJSONString(from value: JSONValue?) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(value ?? .null),
      let text = String(data: data, encoding: .utf8)
    else {
      return "null"
    }
    return text
  }

  /// 从 JSON 文本解码为 `JSONValue`。
  static func parseJSONValue(from text: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
  }
}

// MARK: - 人类可读单行摘要引擎

nonisolated enum ProcessSummaryFormatter {
  static func summarize(_ process: SubscriptionProcess) -> String {
    switch process.type {
    case "Flag Operator":
      let draft = FlagOperatorDraft.parse(from: process.args)
      if draft.mode == .add {
        return L10n.tr("添加旗帜 · TW→%@", draft.tw.shortCode)
      }
      return L10n.tr("移除旗帜")

    case "Sort Operator":
      return SortOperatorDraft.parse(from: process.args).order.title

    case "Resolve Domain Operator":
      let draft = ResolveDomainOperatorDraft.parse(from: process.args)
      var parts = [draft.provider.title, draft.type.title]
      if draft.filter != .disabled {
        parts.append(draft.filter.title)
      }
      return parts.joined(separator: " · ")

    case "Region Filter":
      let draft = RegionFilterDraft.parse(from: process.args)
      let verb = draft.keep ? L10n.tr("保留") : L10n.tr("移除")
      guard !draft.values.isEmpty else { return L10n.tr("%@ · 未选择地区", verb) }
      return L10n.tr("%@ · %@", verb, compactList(draft.values, maxVisible: 4, unit: L10n.tr("项")))

    case "Type Filter":
      let draft = TypeFilterDraft.parse(from: process.args)
      let verb = draft.keep ? L10n.tr("保留") : L10n.tr("移除")
      guard !draft.values.isEmpty else { return L10n.tr("%@ · 未选择协议", verb) }
      let titles = draft.values.map(ProxyProtocolOption.displayTitle(for:))
      return L10n.tr("%@ · %@", verb, compactList(titles, maxVisible: 3, unit: L10n.tr("种协议")))

    case "Regex Filter":
      let draft = RegexFilterDraft.parse(from: process.args)
      let verb = draft.keep ? L10n.tr("保留") : L10n.tr("移除")
      return L10n.tr("%@ · %lld 条正则", verb, draft.rules.count)

    case "Regex Sort Operator":
      let draft = RegexSortOperatorDraft.parse(from: process.args)
      return L10n.tr("正则排序 (%@) · %lld 条", draft.order.rawValue, draft.expressions.count)

    case "Regex Delete Operator":
      let draft = RegexDeleteOperatorDraft.parse(from: process.args)
      return L10n.tr("删除匹配 · %lld 条正则", draft.expressions.count)

    case "Regex Rename Operator":
      let draft = RegexRenameOperatorDraft.parse(from: process.args)
      return L10n.tr("重命名 · %lld 组规则", draft.rules.count)

    case "Handle Duplicate Operator":
      let draft = HandleDuplicateOperatorDraft.parse(from: process.args)
      let fieldSummary = draft.fields.joined(separator: ", ")
      if draft.action == .delete {
        return L10n.tr("删除重复 · 按 %@", fieldSummary)
      }
      return L10n.tr(
        "重命名 · %@ \"%@\" · 按 %@",
        draft.position.shortTitle,
        draft.link,
        fieldSummary
      )

    case "Add Proxies From Subscription Operator":
      let draft = AddProxiesFromSubscriptionDraft.parse(from: process.args)
      let name = draft.sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
      if name.isEmpty {
        return L10n.tr("未选择%@ · %@", draft.sourceType.shortTitle, draft.position.summaryTitle)
      }
      return L10n.tr("%@「%@」· %@", draft.sourceType.shortTitle, name, draft.position.summaryTitle)

    case "Script Filter", "Script Operator", "Response Transformer":
      let draft = ScriptProcessContract.draft(from: process)
      if draft.mode == .link {
        let host = URL(string: draft.linkURL)?.host ?? ""
        if !host.isEmpty {
          return L10n.tr("远程脚本 · %@", host)
        }
        return draft.linkURL.isEmpty ? L10n.tr("远程脚本 · 未填写链接") : L10n.tr("远程脚本")
      }
      let lines =
        draft.scriptContent.isEmpty
        ? 0
        : draft.scriptContent.components(separatedBy: .newlines).count
      return lines == 0 ? L10n.tr("本地脚本 · 未编写") : L10n.tr("本地脚本 · %lld 行", lines)

    default:
      return ProcessDefinition.definition(for: process.type)?.summary ?? L10n.tr("后端扩展处理器")
    }
  }

  private static func compactList(_ items: [String], maxVisible: Int, unit: String) -> String {
    if items.count <= maxVisible {
      return items.joined(separator: ", ")
    }
    let head = items.prefix(maxVisible).joined(separator: ", ")
    return L10n.tr("%@ 等 %lld %@", head, items.count, unit)
  }
}
