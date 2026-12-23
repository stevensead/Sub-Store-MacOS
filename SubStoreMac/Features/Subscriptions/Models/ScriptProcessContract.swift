import Foundation

enum ScriptProcessMode: String, CaseIterable, Identifiable, Sendable {
  case link
  case script

  var id: Self { self }
  var title: String { self == .link ? L10n.tr("远程链接") : L10n.tr("本地脚本") }
}

struct ScriptProcessParameter: Identifiable, Equatable, Sendable {
  var id = UUID()
  var key: String
  var value: String
  var isFlag: Bool
}

struct ScriptProcessDraft: Equatable, Sendable {
  var mode: ScriptProcessMode
  var linkURL: String
  var scriptContent: String
  var editorLanguage: String
  var parameters: [ScriptProcessParameter]
  var noCache: Bool
  var insecure: Bool
  var preservedArguments: [String: JSONValue]
}

enum ScriptProcessContract {
  static let supportedTypes: Set<String> = [
    "Script Filter", "Script Operator", "Response Transformer",
  ]

  static func supports(_ type: String) -> Bool {
    supportedTypes.contains(type)
  }

  static func draft(from process: SubscriptionProcess) -> ScriptProcessDraft {
    var arguments: [String: JSONValue] = [:]
    if case .object(let value) = process.args {
      arguments = value
    }

    let mode = arguments["mode"]?.stringValue.flatMap(ScriptProcessMode.init(rawValue:)) ?? .link
    let content = arguments["content"]?.stringValue ?? ""
    let language = arguments["editorLanguage"]?.stringValue ?? "javascript"
    let parameterValues = arguments["arguments"]?.objectValue ?? [:]
    arguments.removeValue(forKey: "mode")
    arguments.removeValue(forKey: "content")
    arguments.removeValue(forKey: "editorLanguage")
    arguments.removeValue(forKey: "arguments")

    if mode == .link {
      let parsed = parseLink(content)
      return ScriptProcessDraft(
        mode: mode,
        linkURL: parsed.url,
        scriptContent: "",
        editorLanguage: language,
        parameters: parsed.parameters,
        noCache: parsed.noCache,
        insecure: parsed.insecure,
        preservedArguments: arguments
      )
    }

    return ScriptProcessDraft(
      mode: mode,
      linkURL: "",
      scriptContent: content,
      editorLanguage: language,
      parameters: parameters(from: parameterValues),
      noCache: false,
      insecure: false,
      preservedArguments: arguments
    )
  }

  static func applying(
    _ draft: ScriptProcessDraft,
    to process: SubscriptionProcess
  ) -> SubscriptionProcess {
    var updated = process
    var arguments = draft.preservedArguments
    arguments["mode"] = .string(draft.mode.rawValue)
    arguments["content"] = .string(
      draft.mode == .link
        ? buildLink(
          url: draft.linkURL,
          parameters: draft.parameters,
          noCache: draft.noCache,
          insecure: draft.insecure
        )
        : draft.scriptContent
    )

    if draft.mode == .script {
      let language = draft.editorLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
      if !language.isEmpty, language != "javascript" {
        arguments["editorLanguage"] = .string(language)
      }
      arguments["arguments"] = .object(parameterObject(from: draft.parameters))
    }

    updated.args = .object(arguments)
    return updated
  }

  static func duplicateKeys(in parameters: [ScriptProcessParameter]) -> Set<String> {
    let keys = parameters.map { $0.key.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let counts = Dictionary(grouping: keys, by: { $0 }).mapValues(\.count)
    return Set(counts.compactMap { $0.value > 1 ? $0.key : nil })
  }

  static func hasEmptyKeys(in parameters: [ScriptProcessParameter]) -> Bool {
    parameters.contains { $0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }

  static func parseLink(_ value: String) -> (
    url: String,
    parameters: [ScriptProcessParameter],
    noCache: Bool,
    insecure: Bool
  ) {
    let components = value.trimmingCharacters(in: .whitespacesAndNewlines)
      .split(separator: "#", omittingEmptySubsequences: false)
      .map(String.init)
    let url = components.first ?? ""
    var parsed: [String: JSONValue] = [:]

    if components.count > 1, !components[1].isEmpty {
      let decoded = components[1].removingPercentEncoding ?? components[1]
      if let data = decoded.data(using: .utf8),
        let object = try? JSONDecoder().decode([String: JSONValue].self, from: data)
      {
        parsed = object
      } else {
        parsed = parsePairs(components[1])
      }
    }

    var noCache = false
    var insecure = false
    if components.count > 2 {
      let flags = parsePairs(components[2])
      noCache = flags["noCache"] != nil
      insecure = flags["insecure"] != nil
    } else {
      noCache = parsed.removeValue(forKey: "noCache") != nil
      insecure = parsed.removeValue(forKey: "insecure") != nil
    }

    return (url, parameters(from: parsed), noCache, insecure)
  }

  static func buildLink(
    url: String,
    parameters: [ScriptProcessParameter],
    noCache: Bool,
    insecure: Bool
  ) -> String {
    let baseURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
    let pairs =
      parameters
      .map { parameter in
        (
          key: parameter.key.trimmingCharacters(in: .whitespacesAndNewlines),
          value: parameter.value,
          isFlag: parameter.isFlag
        )
      }
      .filter { !$0.key.isEmpty }
      .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
      .map { item in
        item.isFlag ? item.key : "\(item.key)=\(encodeComponent(item.value))"
      }

    var result = baseURL
    if !pairs.isEmpty {
      result += "#\(pairs.joined(separator: "&"))"
    }
    let flags = [(noCache, "noCache"), (insecure, "insecure")]
      .compactMap { $0.0 ? $0.1 : nil }
    if !flags.isEmpty {
      if baseURL.isEmpty, pairs.isEmpty {
        result += "#"
      }
      result += "#\(flags.joined(separator: "&"))"
    }
    return result
  }

  static func placeholder(for type: String, context: ProcessEditorContext) -> String {
    if type == "Response Transformer" {
      return """
        // \(L10n.tr("修改响应"))
        $res.status = 200
        $res.header['X-Custom'] = 'new'
        $res.body = $res.body
        """
    }
    if case .file(let kind) = context {
      let prefix =
        kind == .mihomo
        ? "// \(L10n.tr("Mihomo 配置覆写：$content 是已生成的基础配置"))\n"
        : "// \(L10n.tr("文件脚本：$content 是当前内容，$files 是来源文件数组"))\n"
      return prefix + "$content = JSON.stringify({}, null, 2)"
    }
    if type == "Script Operator" {
      return """
        // \(L10n.tr("脚本操作"))
        async function operator(proxies, targetPlatform, context) {
          return proxies
        }
        """
    }
    return """
      // \(L10n.tr("脚本过滤"))
      async function filter(proxies, targetPlatform) {
        return proxies.map(() => true)
      }
      """
  }

  private static func parameters(from object: [String: JSONValue]) -> [ScriptProcessParameter] {
    object.keys.sorted().map { key in
      let value = object[key] ?? .null
      if value == .bool(true) {
        return ScriptProcessParameter(key: key, value: "", isFlag: true)
      }
      return ScriptProcessParameter(key: key, value: displayValue(value), isFlag: false)
    }
  }

  private static func parameterObject(
    from parameters: [ScriptProcessParameter]
  ) -> [String: JSONValue] {
    parameters.reduce(into: [:]) { result, parameter in
      let key = parameter.key.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !key.isEmpty else { return }
      result[key] = parameter.isFlag ? .bool(true) : .string(parameter.value)
    }
  }

  private static func parsePairs(_ value: String) -> [String: JSONValue] {
    value.split(separator: "&", omittingEmptySubsequences: true).reduce(into: [:]) { result, pair in
      let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      let key = String(parts[0])
      guard !key.isEmpty else { return }
      if parts.count == 1 || parts[1].isEmpty {
        result[key] = .bool(true)
      } else {
        let rawValue = String(parts[1])
        result[key] = .string(rawValue.removingPercentEncoding ?? rawValue)
      }
    }
  }

  private static func displayValue(_ value: JSONValue) -> String {
    if case .string(let string) = value { return string }
    guard let data = try? JSONEncoder().encode(value) else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }

  private static func encodeComponent(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "#&=")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
  }
}

enum ProcessEditorContext: Equatable, Sendable {
  case subscription
  case file(FileKind)
}
