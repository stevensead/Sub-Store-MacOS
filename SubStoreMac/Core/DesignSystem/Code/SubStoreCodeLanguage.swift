import Foundation

/// Sub-Store 零依赖语法高亮与编辑器语言模型（兼容既有 `EditorLanguage` 与脚本语言标识）。
nonisolated enum SubStoreCodeLanguage: String, CaseIterable, Identifiable, Hashable, Sendable {
  case yaml
  case json
  case ini
  case javascript
  case typescript
  case plainText

  var id: String { rawValue }

  var title: String {
    switch self {
    case .yaml: "YAML"
    case .json: "JSON"
    case .ini: "Conf / INI"
    case .javascript: "JavaScript"
    case .typescript: "TypeScript"
    case .plainText: L10n.tr("纯文本")
    }
  }

  var shortTitle: String {
    switch self {
    case .yaml: "YAML"
    case .json: "JSON"
    case .ini: "Conf"
    case .javascript: "JS"
    case .typescript: "TS"
    case .plainText: "Text"
    }
  }

  /// 从既有 `EditorLanguage` 映射；若为 `.auto` 则自动探测前 2KB 内容。
  init(
    editorLanguage: EditorLanguage,
    content: String = "",
    filenameHint: String? = nil
  ) {
    switch editorLanguage {
    case .auto:
      self = Self.detect(content: content, filenameHint: filenameHint)
    case .json:
      self = .json
    case .yaml:
      self = .yaml
    case .javascript:
      self = .javascript
    case .text:
      self = .plainText
    }
  }

  /// 从脚本处理器的 `editorLanguage` 字符串映射。
  init(scriptEditorLanguage: String) {
    switch scriptEditorLanguage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "typescript", "ts":
      self = .typescript
    case "javascript", "js":
      self = .javascript
    case "json":
      self = .json
    case "yaml", "yml":
      self = .yaml
    case "ini", "conf", "config", "surge", "shadowrocket", "loon", "qx":
      self = .ini
    default:
      self = .plainText
    }
  }

  /// 反向映射回既有 `EditorLanguage`。
  var editorLanguage: EditorLanguage {
    switch self {
    case .yaml: .yaml
    case .json: .json
    case .ini: .auto
    case .javascript, .typescript: .javascript
    case .plainText: .text
    }
  }

  /// 反向映射回脚本处理器 `editorLanguage` 字段值。
  var scriptLanguageRawValue: String {
    switch self {
    case .typescript: "typescript"
    case .javascript: "javascript"
    case .plainText: "text"
    case .json: "json"
    case .yaml: "yaml"
    case .ini: "ini"
    }
  }

  /// 快速扫描文件名提示与前 2KB 文本自动检测语言。
  static func detect(content: String, filenameHint: String? = nil) -> SubStoreCodeLanguage {
    if let hint = filenameHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      !hint.isEmpty
    {
      if hint.hasSuffix(".yaml") || hint.hasSuffix(".yml") {
        return .yaml
      }
      if hint.hasSuffix(".json") || hint.hasSuffix(".json5") || hint.hasSuffix(".jsonc") {
        return .json
      }
      if hint.hasSuffix(".conf") || hint.hasSuffix(".ini") || hint.hasSuffix(".cfg")
        || hint.hasSuffix(".sgmodule") || hint.hasSuffix(".srmodule")
        || hint.hasSuffix(".lpx") || hint.hasSuffix(".snippet") || hint.hasSuffix(".list")
      {
        return .ini
      }
      if hint.hasSuffix(".ts") || hint.hasSuffix(".mts") || hint.hasSuffix(".cts") {
        return .typescript
      }
      if hint.hasSuffix(".js") || hint.hasSuffix(".mjs") || hint.hasSuffix(".cjs") {
        return .javascript
      }
    }

    let sample = String(content.utf8.prefix(2048).isEmpty ? "" : content.prefix(2048))
    let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .plainText }

    // 1. JSON / JSON5 探测
    if (trimmed.hasPrefix("{") && (trimmed.contains(":") || trimmed.hasSuffix("}")))
      || (trimmed.hasPrefix("[")
        && (trimmed.contains("{") || trimmed.contains("\"") || trimmed.hasSuffix("]")))
    {
      if let data = trimmed.data(using: .utf8),
        (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
      {
        return .json
      }
      if trimmed.contains("\":") || trimmed.contains("\" :") {
        return .json
      }
    }

    // 2. TypeScript / JavaScript 探测
    let tsHints = ["interface ", ": string", ": number", ": boolean", "as const", "readonly "]
    let jsHints = [
      "async function", "function ", "const ", "let ", "=>", "return ",
      "$content", "$res.", "$files", "module.exports", "export default",
    ]
    if tsHints.contains(where: { sample.contains($0) }) {
      return .typescript
    }
    if jsHints.contains(where: { sample.contains($0) }) {
      return .javascript
    }

    // 3. Conf / INI / Shadowrocket / Surge 配置探测
    let lines = sample.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix(";") }

    let sampleLines = Array(lines.prefix(30))
    let knownConfigSections: Set<String> = [
      "[general]", "[proxy]", "[proxy group]", "[rule]", "[host]",
      "[url rewrite]", "[mitm]", "[script]", "[replica]", "[panel]",
      "[rewrite_local]", "[filter_local]", "[server_local]", "[dns]",
    ]
    if sampleLines.contains(where: { knownConfigSections.contains($0.lowercased()) }) {
      return .ini
    }

    let hasSectionHeader = sampleLines.contains { line in
      line.count >= 3 && line.hasPrefix("[") && line.hasSuffix("]")
        && !line.contains("\"") && !line.contains(",") && !line.contains("{")
    }
    let iniKeyValueCount = sampleLines.filter { line in
      guard let eq = line.firstIndex(of: "=") else { return false }
      let key = line[..<eq].trimmingCharacters(in: .whitespaces)
      return !key.isEmpty && !key.contains("://") && !key.contains("{")
        && !key.contains("(") && !key.hasPrefix("-")
    }.count
    let proxyRuleLineCount = sampleLines.filter { line in
      let upper = line.uppercased()
      return upper.hasPrefix("DOMAIN,") || upper.hasPrefix("DOMAIN-SUFFIX,")
        || upper.hasPrefix("DOMAIN-KEYWORD,") || upper.hasPrefix("IP-CIDR,")
        || upper.hasPrefix("IP-CIDR6,") || upper.hasPrefix("GEOIP,")
        || upper.hasPrefix("FINAL,") || upper.hasPrefix("RULE-SET,")
        || upper.hasPrefix("USER-AGENT,") || upper.hasPrefix("PROCESS-NAME,")
    }.count

    if (hasSectionHeader && (iniKeyValueCount >= 1 || proxyRuleLineCount >= 1))
      || iniKeyValueCount >= 2
      || proxyRuleLineCount >= 2
    {
      return .ini
    }

    // 4. YAML 探测
    if lines.first == "---" {
      return .yaml
    }
    let yamlKeyValueCount = lines.prefix(25).filter { line in
      if line.hasPrefix("- ") { return true }
      guard let colon = line.firstIndex(of: ":") else { return false }
      let key = line[..<colon]
      guard !key.isEmpty, !key.contains("://"), !key.contains(" ") else { return false }
      let after = line.index(after: colon)
      return after == line.endIndex || line[after] == " "
    }.count

    if yamlKeyValueCount >= 2
      || lines.contains(where: {
        $0.hasPrefix("proxies:") || $0.hasPrefix("rules:") || $0.hasPrefix("proxy-groups:")
      })
    {
      return .yaml
    }

    return .plainText
  }
}
