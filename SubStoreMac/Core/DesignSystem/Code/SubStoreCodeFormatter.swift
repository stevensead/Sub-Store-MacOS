import Foundation

/// 语法校验结果。
nonisolated struct CodeValidationResult: Equatable, Sendable {
  let isValid: Bool
  let message: String
  let line: Int?
}

/// 格式化结果。
nonisolated struct CodeFormatResult: Equatable, Sendable {
  let formatted: String
  let message: String
  let didChange: Bool
}

nonisolated enum CodeFormatError: LocalizedError, Equatable, Sendable {
  case invalidJSON(message: String, line: Int?)

  var errorDescription: String? {
    switch self {
    case .invalidJSON(let message, let line):
      if let line {
        return L10n.tr("JSON 语法错误（第 %lld 行）：%@", line, message)
      }
      return L10n.tr("JSON 语法错误：%@", message)
    }
  }
}

/// 纯 Swift 零依赖代码格式化与语法校验器（覆盖 JSON / YAML / JS / TS）。
nonisolated enum SubStoreCodeFormatter {
  /// 格式化代码并返回可读结果。
  static func format(
    _ text: String,
    language: SubStoreCodeLanguage
  ) throws -> CodeFormatResult {
    switch language {
    case .json:
      return try formatJSON(text)
    case .yaml:
      return formatYAML(text)
    case .ini:
      return formatINI(text)
    case .javascript, .typescript:
      return formatScript(text)
    case .plainText:
      let normalized = normalizeTrailingWhitespace(text)
      return CodeFormatResult(
        formatted: normalized,
        message: normalized == text ? L10n.tr("文本无需调整") : L10n.tr("已清理行尾空白与换行符"),
        didChange: normalized != text
      )
    }
  }

  /// 执行语法校验（不修改原文本）。
  static func validate(
    _ text: String,
    language: SubStoreCodeLanguage
  ) -> CodeValidationResult {
    switch language {
    case .json:
      return validateJSON(text)
    case .yaml:
      return validateYAML(text)
    case .ini:
      return validateINI(text)
    case .javascript, .typescript:
      return validateBrackets(text)
    case .plainText:
      let info = SubStoreSyntaxHighlighter.metrics(for: text)
      return CodeValidationResult(
        isValid: true,
        message: L10n.tr("纯文本 · 共 %lld 行", info.lines),
        line: nil
      )
    }
  }

  // MARK: - JSON 格式化与校验（精确 2 空格缩进 + 无斜杠转义）

  private static func formatJSON(_ text: String) throws -> CodeFormatResult {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return CodeFormatResult(formatted: "", message: L10n.tr("内容为空"), didChange: false)
    }
    do {
      let data = Data(trimmed.utf8)
      let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
      let formatted = serializeJSON(object, indentLevel: 0)
      return CodeFormatResult(
        formatted: formatted,
        message: formatted == text ? L10n.tr("JSON 格式已规范") : L10n.tr("已按 2 空格格式化 JSON"),
        didChange: formatted != text
      )
    } catch let error as NSError {
      let detail = extractJSONErrorDetail(error, in: text)
      throw CodeFormatError.invalidJSON(message: detail.message, line: detail.line)
    }
  }

  private static func validateJSON(_ text: String) -> CodeValidationResult {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return CodeValidationResult(isValid: false, message: L10n.tr("JSON 内容不能为空"), line: 1)
    }
    do {
      _ = try JSONSerialization.jsonObject(with: Data(trimmed.utf8), options: [.fragmentsAllowed])
      return CodeValidationResult(isValid: true, message: L10n.tr("JSON 语法校验通过"), line: nil)
    } catch let error as NSError {
      let detail = extractJSONErrorDetail(error, in: text)
      let message: String =
        if let line = detail.line {
          L10n.tr("JSON 语法错误（第 %lld 行）：%@", line, detail.message)
        } else {
          L10n.tr("JSON 语法错误：%@", detail.message)
        }
      return CodeValidationResult(
        isValid: false,
        message: message,
        line: detail.line
      )
    }
  }

  private static func extractJSONErrorDetail(
    _ error: NSError,
    in source: String
  ) -> (message: String, line: Int?) {
    let debug =
      (error.userInfo[NSDebugDescriptionErrorKey] as? String) ?? error.localizedDescription
    if let range = debug.range(of: "line "),
      let lineNumber = Int(debug[range.upperBound...].prefix(while: \.isNumber))
    {
      return (debug, lineNumber)
    }
    if let range = debug.range(of: "around character "),
      let offset = Int(debug[range.upperBound...].prefix(while: \.isNumber))
    {
      let prefix = source.prefix(min(offset, source.count))
      let line = prefix.filter { $0 == "\n" }.count + 1
      return (debug, line)
    }
    return (debug, nil)
  }

  private static func serializeJSON(_ value: Any, indentLevel: Int) -> String {
    let indent = String(repeating: "  ", count: indentLevel)
    let childIndent = String(repeating: "  ", count: indentLevel + 1)

    if value is NSNull {
      return "null"
    }
    if let number = value as? NSNumber {
      // 区分 Bool 与普通数字
      if CFGetTypeID(number) == CFBooleanGetTypeID() {
        return number.boolValue ? "true" : "false"
      }
      return number.stringValue
    }
    if let string = value as? String {
      return escapeJSONString(string)
    }
    if let array = value as? [Any] {
      if array.isEmpty { return "[]" }
      let items = array.map { "\(childIndent)\(serializeJSON($0, indentLevel: indentLevel + 1))" }
      return "[\n\(items.joined(separator: ",\n"))\n\(indent)]"
    }
    if let dict = value as? [String: Any] {
      if dict.isEmpty { return "{}" }
      let keys = dict.keys.sorted()
      let entries = keys.map { key -> String in
        let rendered = serializeJSON(dict[key] ?? NSNull(), indentLevel: indentLevel + 1)
        return "\(childIndent)\(escapeJSONString(key)): \(rendered)"
      }
      return "{\n\(entries.joined(separator: ",\n"))\n\(indent)}"
    }
    return "null"
  }

  private static func escapeJSONString(_ value: String) -> String {
    var result = "\""
    result.reserveCapacity(value.count + 2)
    for scalar in value.unicodeScalars {
      switch scalar.value {
      case 0x22: result.append("\\\"")
      case 0x5C: result.append("\\\\")
      case 0x08: result.append("\\b")
      case 0x0C: result.append("\\f")
      case 0x0A: result.append("\\n")
      case 0x0D: result.append("\\r")
      case 0x09: result.append("\\t")
      case 0x00..<0x20:
        result.append(String(format: "\\u%04x", scalar.value))
      default:
        result.unicodeScalars.append(scalar)
      }
    }
    result.append("\"")
    return result
  }

  // MARK: - YAML 规范化与基础校验

  private static func formatYAML(_ text: String) -> CodeFormatResult {
    let unified = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let rawLines = unified.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var replacedTabs = 0
    var trimmedLines = 0
    var collapsedBlankLines = 0

    let cleanedLines = rawLines.map { line -> String in
      var current = line
      // 仅将前导制表符替换为 2 个空格（YAML 规范严禁缩进使用 Tab）
      var leadingTabs = 0
      var index = current.startIndex
      while index < current.endIndex && (current[index] == "\t" || current[index] == " ") {
        if current[index] == "\t" { leadingTabs += 1 }
        index = current.index(after: index)
      }
      if leadingTabs > 0 {
        replacedTabs += leadingTabs
        let prefix = current[..<index].replacingOccurrences(of: "\t", with: "  ")
        current = prefix + current[index...]
      }
      let trimmed = trimTrailingSpaces(current)
      if trimmed != current { trimmedLines += 1 }
      return trimmed
    }

    // 合并超过 1 行的连续空行（保留末尾单换行）
    var normalizedLines: [String] = []
    normalizedLines.reserveCapacity(cleanedLines.count)
    var consecutiveEmpty = 0
    for (idx, line) in cleanedLines.enumerated() {
      if line.isEmpty {
        // 保留文件结尾的尾随换行标记
        if idx == cleanedLines.count - 1 {
          normalizedLines.append(line)
        } else {
          consecutiveEmpty += 1
          if consecutiveEmpty <= 1 {
            normalizedLines.append(line)
          } else {
            collapsedBlankLines += 1
          }
        }
      } else {
        consecutiveEmpty = 0
        normalizedLines.append(line)
      }
    }

    let formatted = normalizedLines.joined(separator: "\n")
    let validation = validateYAML(formatted)
    if !validation.isValid {
      return CodeFormatResult(
        formatted: formatted,
        message: L10n.tr("已清理格式，但仍存在问题：%@", validation.message),
        didChange: formatted != text
      )
    }

    var notes: [String] = []
    if replacedTabs > 0 { notes.append(L10n.tr("已转换 %lld 处缩进 Tab 为 2 空格", replacedTabs)) }
    if trimmedLines > 0 { notes.append(L10n.tr("已清理 %lld 行尾空白", trimmedLines)) }
    if collapsedBlankLines > 0 { notes.append(L10n.tr("已规范 %lld 处多余空行", collapsedBlankLines)) }
    let message =
      notes.isEmpty
      ? L10n.tr("YAML 格式规范，未发现语法问题")
      : notes.joined(separator: L10n.tr("，"))
    return CodeFormatResult(formatted: formatted, message: message, didChange: formatted != text)
  }

  private static func validateYAML(_ text: String) -> CodeValidationResult {
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
    var trailingSpaceCount = 0

    for (idx, rawLine) in lines.enumerated() {
      let lineNumber = idx + 1
      let line = String(rawLine)
      if line.hasSuffix(" ") || line.hasSuffix("\t") {
        trailingSpaceCount += 1
      }

      // 检查前导 Tab
      for ch in line {
        if ch == "\t" {
          return CodeValidationResult(
            isValid: false,
            message: L10n.tr("第 %lld 行缩进包含制表符 (Tab)，YAML 仅允许使用空格缩进", lineNumber),
            line: lineNumber
          )
        }
        if ch != " " { break }
      }

      // 忽略纯注释行
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

      // 检查单双引号是否闭合（排除 # 后注释）
      if let unclosedQuote = findUnclosedYAMLQuote(in: line) {
        return CodeValidationResult(
          isValid: false,
          message: L10n.tr("第 %lld 行存在未闭合的 %@ 引号", lineNumber, unclosedQuote),
          line: lineNumber
        )
      }
    }

    if trailingSpaceCount > 0 {
      return CodeValidationResult(
        isValid: true,
        message: L10n.tr("YAML 校验通过（提示：有 %lld 行含行尾空白，可用格式化清理）", trailingSpaceCount),
        line: nil
      )
    }
    return CodeValidationResult(isValid: true, message: L10n.tr("YAML 基础语法校验通过"), line: nil)
  }

  private static func findUnclosedYAMLQuote(in line: String) -> String? {
    var activeQuote: Character?
    var escaped = false
    var prevWasSpace = true

    for ch in line {
      if let quote = activeQuote {
        if quote == "\"", escaped {
          escaped = false
          continue
        }
        if quote == "\"", ch == "\\" {
          escaped = true
          continue
        }
        if ch == quote {
          activeQuote = nil
        }
        continue
      }

      if ch == "#", prevWasSpace {
        break
      }
      if ch == "\"" || ch == "'" {
        activeQuote = ch
      }
      prevWasSpace = (ch == " " || ch == "\t" || ch == ":" || ch == "[" || ch == "{" || ch == ",")
    }

    return activeQuote.map(String.init)
  }

  // MARK: - Conf / INI 规范化与基础校验

  private static func formatINI(_ text: String) -> CodeFormatResult {
    let unified = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let rawLines = unified.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var trimmedLines = 0
    var collapsedBlankLines = 0
    var normalizedLines: [String] = []
    normalizedLines.reserveCapacity(rawLines.count)

    var consecutiveEmpty = 0
    for (idx, rawLine) in rawLines.enumerated() {
      let cleaned = trimTrailingSpaces(rawLine)
      if cleaned != rawLine { trimmedLines += 1 }
      if cleaned.isEmpty {
        if idx == rawLines.count - 1 {
          normalizedLines.append("")
        } else {
          consecutiveEmpty += 1
          if consecutiveEmpty <= 1 {
            normalizedLines.append("")
          } else {
            collapsedBlankLines += 1
          }
        }
      } else {
        consecutiveEmpty = 0
        normalizedLines.append(cleaned)
      }
    }

    let formatted = normalizedLines.joined(separator: "\n")
    let validation = validateINI(formatted)
    if !validation.isValid {
      return CodeFormatResult(
        formatted: formatted,
        message: L10n.tr("已清理行尾空白，但存在问题：%@", validation.message),
        didChange: formatted != text
      )
    }

    var notes: [String] = []
    if trimmedLines > 0 { notes.append(L10n.tr("已清理 %lld 行尾空白", trimmedLines)) }
    if collapsedBlankLines > 0 { notes.append(L10n.tr("已规范 %lld 处多余空行", collapsedBlankLines)) }
    let message =
      notes.isEmpty
      ? L10n.tr("Conf / INI 格式规范，未发现语法问题")
      : notes.joined(separator: L10n.tr("，"))
    return CodeFormatResult(formatted: formatted, message: message, didChange: formatted != text)
  }

  private static func validateINI(_ text: String) -> CodeValidationResult {
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
    for (idx, rawLine) in lines.enumerated() {
      let lineNumber = idx + 1
      let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(";")
        || trimmed.hasPrefix("//")
      {
        continue
      }
      if trimmed.hasPrefix("["), !trimmed.contains("]") {
        return CodeValidationResult(
          isValid: false,
          message: L10n.tr("第 %lld 行配置节头缺少闭合的 ]", lineNumber),
          line: lineNumber
        )
      }
    }
    return CodeValidationResult(isValid: true, message: L10n.tr("Conf / INI 基础语法校验通过"), line: nil)
  }

  // MARK: - JavaScript / TypeScript 基础缩进与括号平衡检查

  private static func formatScript(_ text: String) -> CodeFormatResult {
    let cleaned = normalizeTrailingWhitespace(text)
    let validation = validateBrackets(cleaned)
    guard validation.isValid else {
      return CodeFormatResult(
        formatted: cleaned,
        message: validation.message,
        didChange: cleaned != text
      )
    }

    let indented = reindentScriptLines(cleaned)
    let didChange = indented != text
    let message =
      didChange
      ? L10n.tr("已按 2 空格规整缩进并清理行尾空白，语法检查通过")
      : L10n.tr("代码缩进与语法已规范")
    return CodeFormatResult(formatted: indented, message: message, didChange: didChange)
  }

  /// 对 JS/TS 执行基于括号栈的 2 空格自动缩进（跳过多行模板字符串与块注释内部）。
  private static func reindentScriptLines(_ text: String) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var result: [String] = []
    result.reserveCapacity(lines.count)

    var bracketIndentStack: [Int] = []
    var inBlockComment = false
    var inTemplateString = false

    for rawLine in lines {
      if inTemplateString {
        result.append(rawLine)
        scanScriptLine(
          rawLine,
          startIndex: 0,
          lineIndent: bracketIndentStack.last.map { $0 + 1 } ?? 0,
          bracketIndentStack: &bracketIndentStack,
          inBlockComment: &inBlockComment,
          inTemplateString: &inTemplateString
        )
        continue
      }

      let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty {
        result.append("")
        continue
      }

      let currentIndent = bracketIndentStack.last.map { $0 + 1 } ?? 0

      if inBlockComment {
        let indent = String(repeating: "  ", count: currentIndent)
        let prefix = trimmed.hasPrefix("*") ? " " : ""
        result.append("\(indent)\(prefix)\(trimmed)")
        scanScriptLine(
          trimmed,
          startIndex: 0,
          lineIndent: currentIndent,
          bracketIndentStack: &bracketIndentStack,
          inBlockComment: &inBlockComment,
          inTemplateString: &inTemplateString
        )
        continue
      }

      // 行首连续闭合符号逐个回退到对应开括号所在行的缩进层级（如 `})` 回到 `.map(p => {` 所在层级）
      let chars = Array(trimmed)
      var leadingIndex = 0
      var lineIndent = currentIndent
      while leadingIndex < chars.count {
        let ch = chars[leadingIndex]
        if ch == "}" || ch == "]" || ch == ")" {
          if let matchedIndent = bracketIndentStack.popLast() {
            lineIndent = matchedIndent
          } else {
            lineIndent = max(0, lineIndent - 1)
          }
          leadingIndex += 1
        } else {
          break
        }
      }

      let indent = String(repeating: "  ", count: lineIndent)
      result.append("\(indent)\(trimmed)")

      scanScriptLine(
        trimmed,
        startIndex: leadingIndex,
        lineIndent: lineIndent,
        bracketIndentStack: &bracketIndentStack,
        inBlockComment: &inBlockComment,
        inTemplateString: &inTemplateString
      )
    }

    return result.joined(separator: "\n")
  }

  private static func scanScriptLine(
    _ line: String,
    startIndex: Int,
    lineIndent: Int,
    bracketIndentStack: inout [Int],
    inBlockComment: inout Bool,
    inTemplateString: inout Bool
  ) {
    let chars = Array(line)
    let count = chars.count
    var i = startIndex

    while i < count {
      let ch = chars[i]

      if inBlockComment {
        if ch == "*", i + 1 < count, chars[i + 1] == "/" {
          inBlockComment = false
          i += 2
          continue
        }
        i += 1
        continue
      }

      if inTemplateString {
        if ch == "\\" {
          i += 2
          continue
        }
        if ch == "`" {
          inTemplateString = false
        }
        i += 1
        continue
      }

      if ch == "/", i + 1 < count {
        if chars[i + 1] == "/" {
          break
        }
        if chars[i + 1] == "*" {
          inBlockComment = true
          i += 2
          continue
        }
      }

      if ch == "\"" || ch == "'" {
        let quote = ch
        i += 1
        while i < count {
          if chars[i] == "\\" {
            i += 2
            continue
          }
          if chars[i] == quote {
            i += 1
            break
          }
          i += 1
        }
        continue
      }

      if ch == "`" {
        inTemplateString = true
        i += 1
        continue
      }

      if ch == "{" || ch == "[" || ch == "(" {
        bracketIndentStack.append(lineIndent)
      } else if ch == "}" || ch == "]" || ch == ")" {
        _ = bracketIndentStack.popLast()
      }

      i += 1
    }
  }

  private static func validateBrackets(_ text: String) -> CodeValidationResult {
    struct OpenToken {
      let char: Character
      let line: Int
    }

    var stack: [OpenToken] = []
    let chars = Array(text)
    let count = chars.count
    var i = 0
    var line = 1

    while i < count {
      let ch = chars[i]
      if ch == "\n" {
        line += 1
        i += 1
        continue
      }

      // 注释跳过
      if ch == "/", i + 1 < count {
        if chars[i + 1] == "/" {
          i += 2
          while i < count && chars[i] != "\n" { i += 1 }
          continue
        }
        if chars[i + 1] == "*" {
          let commentStartLine = line
          i += 2
          var closed = false
          while i + 1 < count {
            if chars[i] == "\n" { line += 1 }
            if chars[i] == "*" && chars[i + 1] == "/" {
              i += 2
              closed = true
              break
            }
            i += 1
          }
          if !closed {
            return CodeValidationResult(
              isValid: false,
              message: L10n.tr("第 %lld 行的块注释 /* 未闭合", commentStartLine),
              line: commentStartLine
            )
          }
          continue
        }
      }

      // 字符串 / 模板字符串
      if ch == "\"" || ch == "'" || ch == "`" {
        let quote = ch
        let quoteLine = line
        i += 1
        var closed = false
        while i < count {
          if chars[i] == "\\" {
            i += 2
            continue
          }
          if chars[i] == "\n" {
            if quote != "`" { break }
            line += 1
          }
          if chars[i] == quote {
            i += 1
            closed = true
            break
          }
          i += 1
        }
        if !closed {
          return CodeValidationResult(
            isValid: false,
            message: L10n.tr("第 %lld 行存在未闭合的字符串 %@", quoteLine, String(quote)),
            line: quoteLine
          )
        }
        continue
      }

      // 括号配对
      if ch == "(" || ch == "[" || ch == "{" {
        stack.append(OpenToken(char: ch, line: line))
      } else if ch == ")" || ch == "]" || ch == "}" {
        guard let last = stack.popLast() else {
          return CodeValidationResult(
            isValid: false,
            message: L10n.tr("第 %lld 行出现多余的闭合符号 '%@'", line, String(ch)),
            line: line
          )
        }
        let expected: Character =
          switch last.char {
          case "(": ")"
          case "[": "]"
          default: "}"
          }
        if ch != expected {
          return CodeValidationResult(
            isValid: false,
            message: L10n.tr(
              "第 %lld 行符号 '%@' 与第 %lld 行的 '%@' 不匹配",
              line,
              String(ch),
              last.line,
              String(last.char)
            ),
            line: line
          )
        }
      }

      i += 1
    }

    if let unclosed = stack.last {
      return CodeValidationResult(
        isValid: false,
        message: L10n.tr("第 %lld 行的 '%@' 未闭合", unclosed.line, String(unclosed.char)),
        line: unclosed.line
      )
    }

    return CodeValidationResult(isValid: true, message: L10n.tr("括号与引号平衡检查通过"), line: nil)
  }

  private static func normalizeTrailingWhitespace(_ text: String) -> String {
    text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map { trimTrailingSpaces(String($0)) }
      .joined(separator: "\n")
  }

  private static func trimTrailingSpaces(_ line: String) -> String {
    var end = line.endIndex
    while end > line.startIndex {
      let prev = line.index(before: end)
      if line[prev] == " " || line[prev] == "\t" {
        end = prev
      } else {
        break
      }
    }
    return String(line[..<end])
  }
}
