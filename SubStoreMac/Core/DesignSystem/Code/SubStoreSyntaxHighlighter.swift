import AppKit
import Foundation
import SwiftUI

/// 单个词法高亮区间（UTF-16 偏移，便于直接作用于 `NSAttributedString` 与 `AttributedString`）。
nonisolated struct CodeHighlightSpan: Equatable, Sendable {
  let utf16Location: Int
  let utf16Length: Int
  let token: SubStoreCodeColors.Token

  var nsRange: NSRange {
    NSRange(location: utf16Location, length: utf16Length)
  }
}

/// 纯 Swift 零依赖词法高亮引擎（单遍线性扫描，严格 `nonisolated Sendable`，内置大文件保护）。
nonisolated enum SubStoreSyntaxHighlighter {
  /// 大文件保护字节阈值（150 KB）。
  static let largeFileByteThreshold = 150 * 1024
  /// 大文件保护行数阈值（4,000 行）。
  static let largeFileLineThreshold = 4_000

  /// 判断文本是否达到大文件安全降级阈值。
  static func requiresLargeFileProtection(_ text: String) -> Bool {
    if text.utf8.count > largeFileByteThreshold {
      return true
    }
    var lineBreaks = 0
    for byte in text.utf8 where byte == 0x0A {
      lineBreaks += 1
      if lineBreaks >= largeFileLineThreshold {
        return true
      }
    }
    return false
  }

  /// 统计文本行数与 UTF-8 字节数。
  static func metrics(for text: String) -> (lines: Int, bytes: Int) {
    let bytes = text.utf8.count
    if text.isEmpty {
      return (1, 0)
    }
    var lines = 1
    for byte in text.utf8 where byte == 0x0A {
      lines += 1
    }
    return (lines, bytes)
  }

  /// 对整段文本执行线性词法扫描，返回非 `.plain` 着色区间。
  static func tokenize(
    _ text: String,
    language: SubStoreCodeLanguage
  ) -> [CodeHighlightSpan] {
    guard !text.isEmpty, language != .plainText else { return [] }
    let units = Array(text.utf16)
    switch language {
    case .json:
      return tokenizeJSON(units)
    case .yaml:
      return tokenizeYAML(units)
    case .ini:
      return tokenizeINI(units)
    case .javascript:
      return tokenizeScript(units, isTypeScript: false)
    case .typescript:
      return tokenizeScript(units, isTypeScript: true)
    case .plainText:
      return []
    }
  }

  /// 构建 `NSTextView` 使用的 `NSAttributedString`；超过大文件阈值自动安全降级为纯文本样式。
  static func nsAttributedString(
    for text: String,
    language: SubStoreCodeLanguage,
    font: NSFont = .monospacedSystemFont(ofSize: 13, weight: .regular),
    lineSpacing: CGFloat = 3.5,
    searchMatches: [NSRange] = [],
    activeMatchIndex: Int? = nil,
    respectLargeFileLimit: Bool = true
  ) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = lineSpacing

    let baseAttributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: SubStoreCodeColors.nsColor(.plain),
      .paragraphStyle: paragraph,
    ]
    let attributed = NSMutableAttributedString(string: text, attributes: baseAttributes)

    let shouldHighlight =
      language != .plainText
      && (!respectLargeFileLimit || !requiresLargeFileProtection(text))

    if shouldHighlight {
      let spans = tokenize(text, language: language)
      let length = attributed.length
      for span in spans {
        guard span.utf16Location >= 0, span.utf16Location + span.utf16Length <= length else {
          continue
        }
        attributed.addAttribute(
          .foregroundColor,
          value: SubStoreCodeColors.nsColor(span.token),
          range: span.nsRange
        )
      }
    }

    if !searchMatches.isEmpty {
      let totalLength = attributed.length
      let matchBg = SubStoreCodeColors.matchNSColor
      let activeBg = SubStoreCodeColors.activeMatchNSColor
      for (index, range) in searchMatches.enumerated() {
        guard range.location >= 0, range.location + range.length <= totalLength else { continue }
        attributed.addAttribute(
          .backgroundColor,
          value: index == activeMatchIndex ? activeBg : matchBg,
          range: range
        )
      }
    }

    return attributed
  }

  /// 构建单行 SwiftUI `AttributedString`，供 `SubStoreCodeView` 的 `LazyVStack` 按行懒渲染使用。
  static func attributedLine(
    _ line: String,
    language: SubStoreCodeLanguage,
    searchQuery: String = "",
    caseSensitive: Bool = false,
    allowHighlighting: Bool = true
  ) -> AttributedString {
    guard !line.isEmpty else { return AttributedString(" ") }
    var attributed = AttributedString(line)
    attributed.foregroundColor = SubStoreCodeColors.foreground

    if allowHighlighting, language != .plainText {
      let spans = tokenize(line, language: language)
      let utf16View = line.utf16
      for span in spans {
        guard
          let startUTF16 = utf16View.index(
            utf16View.startIndex,
            offsetBy: span.utf16Location,
            limitedBy: utf16View.endIndex
          ),
          let endUTF16 = utf16View.index(
            startUTF16,
            offsetBy: span.utf16Length,
            limitedBy: utf16View.endIndex
          ),
          let startIdx = AttributedString.Index(startUTF16, within: attributed),
          let endIdx = AttributedString.Index(endUTF16, within: attributed)
        else {
          continue
        }
        attributed[startIdx..<endIdx].foregroundColor = SubStoreCodeColors.color(span.token)
      }
    }

    let trimmedQuery = searchQuery
    if !trimmedQuery.isEmpty {
      let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
      var cursor = line.startIndex
      while cursor < line.endIndex,
        let found = line.range(of: trimmedQuery, options: options, range: cursor..<line.endIndex)
      {
        if let startIdx = AttributedString.Index(found.lowerBound, within: attributed),
          let endIdx = AttributedString.Index(found.upperBound, within: attributed)
        {
          attributed[startIdx..<endIdx].backgroundColor = SubStoreCodeColors.match
        }
        cursor = found.upperBound
      }
    }

    return attributed
  }

  // MARK: - JSON / JSON5 扫描器

  private static func tokenizeJSON(_ u: [UInt16]) -> [CodeHighlightSpan] {
    var spans: [CodeHighlightSpan] = []
    let n = u.count
    var i = 0

    while i < n {
      let ch = u[i]

      // 空白跳过
      if isSpace(ch) {
        i += 1
        continue
      }

      // JSON5 注释 // 与 /* */
      if ch == 0x2F, i + 1 < n {
        if u[i + 1] == 0x2F {
          let start = i
          i += 2
          while i < n && u[i] != 0x0A { i += 1 }
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .comment))
          continue
        } else if u[i + 1] == 0x2A {
          let start = i
          i += 2
          while i + 1 < n && !(u[i] == 0x2A && u[i + 1] == 0x2F) { i += 1 }
          i = min(n, i + 2)
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .comment))
          continue
        }
      }

      // 引号字符串（若后续紧跟冒号则是 JSON key；若未闭合则标记为 invalid）
      if ch == 0x22 || ch == 0x27 {
        let quote = ch
        let start = i
        var closed = false
        i += 1
        while i < n {
          if u[i] == 0x5C {  // '\'
            i += 2
            continue
          }
          if u[i] == quote {
            i += 1
            closed = true
            break
          }
          if u[i] == 0x0A {
            break
          }
          i += 1
        }
        var lookahead = i
        while lookahead < n && isInlineSpace(u[lookahead]) { lookahead += 1 }
        let isKey = closed && lookahead < n && u[lookahead] == 0x3A  // ':'
        let token: SubStoreCodeColors.Token =
          if !closed {
            .invalid
          } else if isKey {
            .tag
          } else {
            .string
          }
        spans.append(
          CodeHighlightSpan(
            utf16Location: start,
            utf16Length: i - start,
            token: token
          )
        )
        continue
      }

      // 数字
      if isDigit(ch) || (ch == 0x2D && i + 1 < n && isDigit(u[i + 1])) {
        let start = i
        i = scanNumber(u, from: i)
        spans.append(
          CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .constant))
        continue
      }

      // 标识符（true/false/null 或 JSON5 无引号 key）
      if isIdentStart(ch) {
        let start = i
        i += 1
        while i < n && (isIdentPart(u[i]) || u[i] == 0x2D) { i += 1 }
        let word = sliceASCII(u, start, i)
        var lookahead = i
        while lookahead < n && isInlineSpace(u[lookahead]) { lookahead += 1 }
        if lookahead < n && u[lookahead] == 0x3A {
          spans.append(CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .tag))
        } else if jsonLiterals.contains(word) {
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .constant))
        }
        continue
      }

      i += 1
    }

    return spans
  }

  // MARK: - YAML 扫描器

  private static func tokenizeYAML(_ u: [UInt16]) -> [CodeHighlightSpan] {
    var spans: [CodeHighlightSpan] = []
    let n = u.count
    var lineStart = 0

    while lineStart < n {
      var lineEnd = lineStart
      while lineEnd < n && u[lineEnd] != 0x0A { lineEnd += 1 }
      tokenizeYAMLLine(u, start: lineStart, end: lineEnd, spans: &spans)
      lineStart = lineEnd + 1
    }

    return spans
  }

  private static func tokenizeYAMLLine(
    _ u: [UInt16],
    start: Int,
    end: Int,
    spans: inout [CodeHighlightSpan]
  ) {
    var i = start
    while i < end && isInlineSpace(u[i]) { i += 1 }
    guard i < end else { return }

    // 整行注释
    if u[i] == 0x23 {  // '#'
      spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: end - i, token: .comment))
      return
    }

    // YAML 指令行（%YAML / %TAG）
    if u[i] == 0x25 {  // '%'
      spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: end - i, token: .keyword))
      return
    }

    // 文档分隔符 --- / ...
    if end - i >= 3,
      (u[i] == 0x2D && u[i + 1] == 0x2D && u[i + 2] == 0x2D)
        || (u[i] == 0x2E && u[i + 1] == 0x2E && u[i + 2] == 0x2E),
      i + 3 == end || isInlineSpace(u[i + 3])
    {
      spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: 3, token: .keyword))
      return
    }

    // 列表前缀 "- "
    if u[i] == 0x2D, i + 1 == end || isInlineSpace(u[i + 1]) {
      spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: 1, token: .keyword))
      i += 1
      while i < end && isInlineSpace(u[i]) { i += 1 }
      guard i < end else { return }
    }

    // 查找映射键 key:（避开引号内部和 URL 中的 ://）
    var valueStart = i
    if let colonIndex = findYAMLMappingColon(u, from: i, end: end) {
      let keyLength = colonIndex - i
      if keyLength > 0 {
        spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: keyLength, token: .tag))
      }
      valueStart = colonIndex + 1
    }

    // 扫描值区域（引号字符串、注释、块标量标识、锚点/别名、类型标签、布尔/null/数字）
    var cursor = valueStart
    while cursor < end {
      let ch = u[cursor]
      if isInlineSpace(ch) {
        cursor += 1
        continue
      }

      // 行尾注释（# 前为空白或在行首）
      if ch == 0x23, cursor == start || isInlineSpace(u[cursor - 1]) {
        spans.append(
          CodeHighlightSpan(utf16Location: cursor, utf16Length: end - cursor, token: .comment))
        return
      }

      // 块标量标识符（| / > / |- / >- / |+ / >+）
      if ch == 0x7C || ch == 0x3E, cursor == valueStart || isInlineSpace(u[cursor - 1]) {
        let blockStart = cursor
        cursor += 1
        if cursor < end && (u[cursor] == 0x2D || u[cursor] == 0x2B) {
          cursor += 1
        }
        if cursor == end || isInlineSpace(u[cursor]) {
          spans.append(
            CodeHighlightSpan(
              utf16Location: blockStart, utf16Length: cursor - blockStart, token: .keyword))
          continue
        }
        cursor = blockStart
      }

      // 引号字符串（未闭合时标记为 invalid）
      if ch == 0x22 || ch == 0x27 {
        let quote = ch
        let strStart = cursor
        var closed = false
        cursor += 1
        while cursor < end {
          if quote == 0x22 && u[cursor] == 0x5C {
            cursor += 2
            continue
          }
          if u[cursor] == quote {
            cursor += 1
            closed = true
            break
          }
          cursor += 1
        }
        spans.append(
          CodeHighlightSpan(
            utf16Location: strStart,
            utf16Length: cursor - strStart,
            token: closed ? .string : .invalid
          )
        )
        continue
      }

      // 锚点 &name / 别名 *name（归类为 keyword）
      if ch == 0x26 || ch == 0x2A {
        let anchorStart = cursor
        cursor += 1
        while cursor < end && !isInlineSpace(u[cursor]) && u[cursor] != 0x2C && u[cursor] != 0x5D
          && u[cursor] != 0x7D
        {
          cursor += 1
        }
        if cursor - anchorStart > 1 {
          spans.append(
            CodeHighlightSpan(
              utf16Location: anchorStart, utf16Length: cursor - anchorStart, token: .keyword))
        }
        continue
      }

      // YAML 特殊类型标签 !!type / !custom（归类为 type）
      if ch == 0x21 {
        let tagStart = cursor
        cursor += 1
        while cursor < end && !isInlineSpace(u[cursor]) && u[cursor] != 0x2C && u[cursor] != 0x5D
          && u[cursor] != 0x7D
        {
          cursor += 1
        }
        if cursor - tagStart > 1 {
          spans.append(
            CodeHighlightSpan(
              utf16Location: tagStart, utf16Length: cursor - tagStart, token: .type))
        }
        continue
      }

      // 流式数组/对象内的简单标量或嵌套键
      if ch == 0x7B || ch == 0x7D || ch == 0x5B || ch == 0x5D || ch == 0x2C || ch == 0x3A {
        cursor += 1
        continue
      }

      // 扫描单个词元到分隔符
      let wordStart = cursor
      while cursor < end {
        let c = u[cursor]
        if isInlineSpace(c) || c == 0x2C || c == 0x5D || c == 0x7D {
          break
        }
        if c == 0x3A, cursor + 1 == end || isInlineSpace(u[cursor + 1]) {
          break
        }
        cursor += 1
      }
      let len = cursor - wordStart
      if len > 0 {
        // 如果紧跟冒号且在流式对象里，视为嵌套键
        if cursor < end && u[cursor] == 0x3A {
          spans.append(CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .tag))
        } else {
          let word = sliceASCII(u, wordStart, cursor)
          let lowered = word.lowercased()
          if yamlLiterals.contains(lowered) || isYAMLNumber(word) {
            spans.append(
              CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .constant))
          }
        }
      }
    }
  }

  private static func findYAMLMappingColon(_ u: [UInt16], from start: Int, end: Int) -> Int? {
    var i = start
    if i < end && (u[i] == 0x22 || u[i] == 0x27) {
      let quote = u[i]
      i += 1
      while i < end {
        if quote == 0x22 && u[i] == 0x5C {
          i += 2
          continue
        }
        if u[i] == quote {
          i += 1
          break
        }
        i += 1
      }
      while i < end && isInlineSpace(u[i]) { i += 1 }
      if i < end && u[i] == 0x3A && (i + 1 == end || isInlineSpace(u[i + 1])) {
        return i
      }
      return nil
    }

    while i < end {
      let c = u[i]
      if c == 0x23 && (i == start || isInlineSpace(u[i - 1])) {
        return nil
      }
      if c == 0x3A {
        if i + 1 == end || isInlineSpace(u[i + 1]) {
          return i
        }
        // 避开 URL protocol://
        if i + 2 < end && u[i + 1] == 0x2F && u[i + 2] == 0x2F {
          return nil
        }
      }
      if c == 0x7B || c == 0x5B {
        return nil
      }
      i += 1
    }
    return nil
  }

  // MARK: - Conf / INI / Shadowrocket / Surge 配置扫描器

  private static func tokenizeINI(_ u: [UInt16]) -> [CodeHighlightSpan] {
    var spans: [CodeHighlightSpan] = []
    let n = u.count
    var lineStart = 0

    while lineStart < n {
      var lineEnd = lineStart
      while lineEnd < n && u[lineEnd] != 0x0A { lineEnd += 1 }
      tokenizeINILine(u, start: lineStart, end: lineEnd, spans: &spans)
      lineStart = lineEnd + 1
    }

    return spans
  }

  private static func tokenizeINILine(
    _ u: [UInt16],
    start: Int,
    end: Int,
    spans: inout [CodeHighlightSpan]
  ) {
    var i = start
    while i < end && isInlineSpace(u[i]) { i += 1 }
    guard i < end else { return }

    // 整行注释：# / ; / //
    if u[i] == 0x23 || u[i] == 0x3B
      || (u[i] == 0x2F && i + 1 < end && u[i + 1] == 0x2F)
    {
      spans.append(CodeHighlightSpan(utf16Location: i, utf16Length: end - i, token: .comment))
      return
    }

    // [Section] 节头
    if u[i] == 0x5B {  // '['
      var closeIdx = i + 1
      while closeIdx < end && u[closeIdx] != 0x5D { closeIdx += 1 }
      if closeIdx < end && u[closeIdx] == 0x5D {
        spans.append(
          CodeHighlightSpan(
            utf16Location: i,
            utf16Length: closeIdx - i + 1,
            token: .keyword
          )
        )
        var tail = closeIdx + 1
        while tail < end && isInlineSpace(u[tail]) { tail += 1 }
        if tail < end && (u[tail] == 0x23 || u[tail] == 0x3B) {
          spans.append(
            CodeHighlightSpan(utf16Location: tail, utf16Length: end - tail, token: .comment)
          )
        }
        return
      }
    }

    // 定位行尾注释（要求前导空白，避免误伤 URL 中的 # 锚点）
    let contentEnd = findINICommentStart(u, from: i, end: end) ?? end
    var effectiveEnd = contentEnd
    while effectiveEnd > i && isInlineSpace(u[effectiveEnd - 1]) { effectiveEnd -= 1 }

    // 1. key = value 配置行
    if let eqIndex = findINIEqualsSign(u, from: i, end: effectiveEnd) {
      var keyEnd = eqIndex
      while keyEnd > i && isInlineSpace(u[keyEnd - 1]) { keyEnd -= 1 }
      if keyEnd > i {
        spans.append(
          CodeHighlightSpan(utf16Location: i, utf16Length: keyEnd - i, token: .tag)
        )
      }
      var valStart = eqIndex + 1
      while valStart < effectiveEnd && isInlineSpace(u[valStart]) { valStart += 1 }
      if valStart < effectiveEnd {
        tokenizeINIValue(u, start: valStart, end: effectiveEnd, spans: &spans)
      }
    } else if tokenizeINIRuleLine(u, start: i, end: effectiveEnd, spans: &spans) {
      // 2. 代理规则行（DOMAIN-SUFFIX,apple.com,DIRECT 等）已完成着色
    } else {
      // 3. 通用配置行（例如 URL Rewrite / Host / 裸值）
      tokenizeINIValue(u, start: i, end: effectiveEnd, spans: &spans)
    }

    if contentEnd < end {
      spans.append(
        CodeHighlightSpan(utf16Location: contentEnd, utf16Length: end - contentEnd, token: .comment)
      )
    }
  }

  private static func findINICommentStart(_ u: [UInt16], from start: Int, end: Int) -> Int? {
    var i = start
    var activeQuote: UInt16 = 0
    while i < end {
      let c = u[i]
      if activeQuote != 0 {
        if c == 0x5C {
          i += 2
          continue
        }
        if c == activeQuote {
          activeQuote = 0
        }
        i += 1
        continue
      }
      if c == 0x22 || c == 0x27 {
        activeQuote = c
        i += 1
        continue
      }
      if c == 0x23 || c == 0x3B, i > start && isInlineSpace(u[i - 1]) {
        return i
      }
      if c == 0x2F, i + 1 < end && u[i + 1] == 0x2F, i > start && isInlineSpace(u[i - 1]) {
        return i
      }
      i += 1
    }
    return nil
  }

  private static func findINIEqualsSign(_ u: [UInt16], from start: Int, end: Int) -> Int? {
    var i = start
    while i < end {
      let c = u[i]
      if c == 0x3D {  // '='
        return i
      }
      if c == 0x2C || c == 0x22 || c == 0x27 {
        return nil
      }
      i += 1
    }
    return nil
  }

  private static func tokenizeINIRuleLine(
    _ u: [UInt16],
    start: Int,
    end: Int,
    spans: inout [CodeHighlightSpan]
  ) -> Bool {
    var comma = start
    while comma < end && u[comma] != 0x2C { comma += 1 }
    guard comma < end else { return false }

    var prefixEnd = comma
    while prefixEnd > start && isInlineSpace(u[prefixEnd - 1]) { prefixEnd -= 1 }
    guard prefixEnd > start else { return false }

    let prefix = sliceASCII(u, start, prefixEnd).uppercased()
    guard iniRulePrefixes.contains(prefix) else { return false }

    // 规则前缀（如 DOMAIN-SUFFIX / IP-CIDR / GEOIP / FINAL）
    spans.append(
      CodeHighlightSpan(utf16Location: start, utf16Length: prefixEnd - start, token: .type)
    )

    // 依次扫描逗号分隔的参数段
    var segStart = comma + 1
    var segmentIndex = 1
    while segStart <= end {
      var segEnd = segStart
      while segEnd < end && u[segEnd] != 0x2C { segEnd += 1 }

      var s = segStart
      while s < segEnd && isInlineSpace(u[s]) { s += 1 }
      var e = segEnd
      while e > s && isInlineSpace(u[e - 1]) { e -= 1 }

      if e > s {
        let tokenText = sliceASCII(u, s, e)
        let upper = tokenText.uppercased()
        if iniPolicyKeywords.contains(upper) {
          spans.append(CodeHighlightSpan(utf16Location: s, utf16Length: e - s, token: .keyword))
        } else if isINIIPOrCIDR(tokenText) || isYAMLNumber(tokenText)
          || iniLiterals.contains(tokenText.lowercased())
        {
          spans.append(CodeHighlightSpan(utf16Location: s, utf16Length: e - s, token: .constant))
        } else if segmentIndex == 1 {
          spans.append(CodeHighlightSpan(utf16Location: s, utf16Length: e - s, token: .string))
        } else {
          spans.append(CodeHighlightSpan(utf16Location: s, utf16Length: e - s, token: .function))
        }
      }

      if segEnd >= end { break }
      segStart = segEnd + 1
      segmentIndex += 1
    }

    return true
  }

  private static func tokenizeINIValue(
    _ u: [UInt16],
    start: Int,
    end: Int,
    spans: inout [CodeHighlightSpan]
  ) {
    var cursor = start
    while cursor < end {
      let ch = u[cursor]
      if isInlineSpace(ch) || ch == 0x2C {  // 空白或逗号
        cursor += 1
        continue
      }

      // 引号字符串
      if ch == 0x22 || ch == 0x27 {
        let quote = ch
        let strStart = cursor
        var closed = false
        cursor += 1
        while cursor < end {
          if quote == 0x22 && u[cursor] == 0x5C {
            cursor += 2
            continue
          }
          if u[cursor] == quote {
            cursor += 1
            closed = true
            break
          }
          cursor += 1
        }
        spans.append(
          CodeHighlightSpan(
            utf16Location: strStart,
            utf16Length: cursor - strStart,
            token: closed ? .string : .invalid
          )
        )
        continue
      }

      // 扫描一个值词元（支持 key=val 子参数或逗号分隔项）
      let wordStart = cursor
      while cursor < end && !isInlineSpace(u[cursor]) && u[cursor] != 0x2C {
        cursor += 1
      }
      let len = cursor - wordStart
      guard len > 0 else { continue }

      let word = sliceASCII(u, wordStart, cursor)
      let lowered = word.lowercased()
      if iniLiterals.contains(lowered) || isYAMLNumber(word) || isINIIPOrCIDR(word) {
        spans.append(
          CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .constant)
        )
      } else if iniProxyKeywords.contains(lowered)
        || iniPolicyKeywords.contains(word.uppercased())
      {
        spans.append(CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .keyword))
      } else if lowered.hasPrefix("http://") || lowered.hasPrefix("https://")
        || lowered.hasPrefix("tls://") || lowered.hasPrefix("quic://")
      {
        spans.append(CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .string))
      } else if let subEq = word.firstIndex(of: "=") {
        // 子参数如 encrypt-method=aes-256-gcm、tls=true
        let keyUTF16Count = word[..<subEq].utf16.count
        if keyUTF16Count > 0 {
          spans.append(
            CodeHighlightSpan(utf16Location: wordStart, utf16Length: keyUTF16Count, token: .tag)
          )
        }
        let valStart = wordStart + keyUTF16Count + 1
        if valStart < cursor {
          let subVal = sliceASCII(u, valStart, cursor)
          let subLower = subVal.lowercased()
          let subToken: SubStoreCodeColors.Token =
            if iniLiterals.contains(subLower) || isYAMLNumber(subVal) || isINIIPOrCIDR(subVal) {
              .constant
            } else {
              .string
            }
          spans.append(
            CodeHighlightSpan(
              utf16Location: valStart,
              utf16Length: cursor - valStart,
              token: subToken
            )
          )
        }
      } else {
        spans.append(CodeHighlightSpan(utf16Location: wordStart, utf16Length: len, token: .string))
      }
    }
  }

  private static func isINIIPOrCIDR(_ word: String) -> Bool {
    guard !word.isEmpty else { return false }
    let base: Substring
    if let slash = word.firstIndex(of: "/") {
      let mask = word[word.index(after: slash)...]
      guard !mask.isEmpty, mask.allSatisfy(\.isNumber) else { return false }
      base = word[..<slash]
    } else {
      base = Substring(word)
    }
    let parts = base.split(separator: ".", omittingEmptySubsequences: false)
    if parts.count == 4 {
      return parts.allSatisfy { part in
        guard let num = Int(part) else { return false }
        return num >= 0 && num <= 255
      }
    }
    // 简化的 IPv6 识别（至少 2 个冒号且仅含十六进制与冒号）
    let colonCount = base.filter { $0 == ":" }.count
    if colonCount >= 2 {
      return base.allSatisfy { $0 == ":" || $0.isHexDigit }
    }
    return false
  }

  // MARK: - JavaScript / TypeScript 扫描器

  private static func tokenizeScript(_ u: [UInt16], isTypeScript: Bool) -> [CodeHighlightSpan] {
    var spans: [CodeHighlightSpan] = []
    let n = u.count
    var i = 0
    var lastSignificant: UInt16 = 0

    while i < n {
      let ch = u[i]

      if isSpace(ch) {
        i += 1
        continue
      }

      // 单行与块注释
      if ch == 0x2F, i + 1 < n {
        if u[i + 1] == 0x2F {
          let start = i
          i += 2
          while i < n && u[i] != 0x0A { i += 1 }
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .comment))
          continue
        }
        if u[i + 1] == 0x2A {
          let start = i
          i += 2
          while i + 1 < n && !(u[i] == 0x2A && u[i + 1] == 0x2F) { i += 1 }
          i = min(n, i + 2)
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .comment))
          continue
        }
        // 正则字面量启发式识别
        if regexPredecessors.contains(lastSignificant) {
          let start = i
          var cursor = i + 1
          var inClass = false
          var closed = false
          while cursor < n && u[cursor] != 0x0A {
            if u[cursor] == 0x5C {
              cursor += 2
              continue
            }
            if u[cursor] == 0x5B {
              inClass = true
            } else if u[cursor] == 0x5D {
              inClass = false
            } else if u[cursor] == 0x2F && !inClass {
              cursor += 1
              while cursor < n && isASCIILetter(u[cursor]) { cursor += 1 }
              closed = true
              break
            }
            cursor += 1
          }
          if closed {
            spans.append(
              CodeHighlightSpan(utf16Location: start, utf16Length: cursor - start, token: .string))
            i = cursor
            lastSignificant = 0x2F
            continue
          }
        }
      }

      // 字符串 / 模板字符串
      if ch == 0x22 || ch == 0x27 || ch == 0x60 {
        let quote = ch
        let start = i
        i += 1
        while i < n {
          if u[i] == 0x5C {
            i += 2
            continue
          }
          if u[i] == quote {
            i += 1
            break
          }
          if quote != 0x60 && u[i] == 0x0A {
            break
          }
          i += 1
        }
        spans.append(
          CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .string))
        lastSignificant = quote
        continue
      }

      // 数字
      if isDigit(ch) {
        let start = i
        i = scanNumber(u, from: i)
        if i < n && u[i] == 0x6E { i += 1 }  // BigInt suffix 'n'
        spans.append(
          CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .constant))
        lastSignificant = 0x30
        continue
      }

      // 标识符 / 关键字 / 内置常量 / 类型 / 函数调用
      if isIdentStart(ch) {
        let start = i
        i += 1
        while i < n && isIdentPart(u[i]) { i += 1 }
        let word = sliceASCII(u, start, i)

        var lookahead = i
        while lookahead < n && isInlineSpace(u[lookahead]) { lookahead += 1 }

        if jsKeywords.contains(word) || (isTypeScript && tsExtraKeywords.contains(word)) {
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .keyword))
        } else if jsConstants.contains(word) {
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .constant))
        } else if jsBuiltInTypes.contains(word)
          || (isTypeScript && tsPrimitiveTypes.contains(word))
          || isPascalCaseTypeName(word)
        {
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .type))
        } else if lookahead < n && u[lookahead] == 0x28 {  // '('
          spans.append(
            CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .function))
        } else if lookahead < n && u[lookahead] == 0x3A,
          lastSignificant == 0x7B || lastSignificant == 0x2C || lastSignificant == 0
        {
          spans.append(CodeHighlightSpan(utf16Location: start, utf16Length: i - start, token: .tag))
        }
        lastSignificant = 0x61
        continue
      }

      lastSignificant = ch
      i += 1
    }

    return spans
  }

  // MARK: - 字符判定与常量集合

  private static let jsonLiterals: Set<String> = ["true", "false", "null", "NaN", "Infinity"]
  private static let yamlLiterals: Set<String> = [
    "true", "false", "null", "~", "yes", "no", "on", "off",
  ]
  private static let iniLiterals: Set<String> = [
    "true", "false", "yes", "no", "on", "off", "enabled", "disabled", "none", "auto", "system",
  ]
  private static let iniRulePrefixes: Set<String> = [
    "DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-SET", "DOMAIN-WILDCARD",
    "IP-CIDR", "IP-CIDR6", "IP-ASN", "GEOIP", "FINAL", "MATCH", "RULE-SET",
    "USER-AGENT", "URL-REGEX", "PROCESS-NAME", "DEST-PORT", "SRC-IP", "PROTOCOL",
    "SUBNET", "AND", "OR", "NOT", "SCRIPT", "HOST", "HOST-SUFFIX", "HOST-KEYWORD",
  ]
  private static let iniPolicyKeywords: Set<String> = [
    "DIRECT", "REJECT", "REJECT-TINYGIF", "REJECT-DROP", "REJECT-NO-DROP",
    "PROXY", "FINAL", "NO-RESOLVE", "FORCE-REMOTE-DNS", "PRE-MATCHING",
  ]
  private static let iniProxyKeywords: Set<String> = [
    "select", "url-test", "fallback", "load-balance", "subnet", "smart",
    "direct", "reject", "http", "https", "socks5", "socks5-tls", "ss", "ssr",
    "vmess", "vless", "trojan", "snell", "tuic", "hysteria", "hysteria2",
    "wireguard", "ssh", "external",
  ]
  private static let regexPredecessors: Set<UInt16> = [
    0, 0x28, 0x3D, 0x2C, 0x3A, 0x5B, 0x21, 0x26, 0x7C, 0x3F, 0x3B, 0x7B, 0x0A,
  ]

  private static let jsKeywords: Set<String> = [
    "async", "await", "break", "case", "catch", "class", "const", "continue",
    "debugger", "default", "delete", "do", "else", "export", "extends",
    "finally", "for", "from", "function", "if", "import", "in", "instanceof",
    "let", "new", "of", "return", "static", "super", "switch", "this",
    "throw", "try", "typeof", "var", "void", "while", "with", "yield",
  ]

  private static let tsExtraKeywords: Set<String> = [
    "interface", "type", "enum", "implements", "namespace", "readonly",
    "private", "public", "protected", "declare", "abstract", "as",
    "satisfies", "keyof", "infer",
  ]

  private static let tsPrimitiveTypes: Set<String> = [
    "unknown", "never", "any", "string", "number", "boolean", "bigint", "symbol",
  ]

  private static let jsConstants: Set<String> = [
    "true", "false", "null", "undefined", "NaN", "Infinity",
    "$content", "$files", "$res", "$arguments", "$options", "$server",
    "console",
  ]

  private static let jsBuiltInTypes: Set<String> = [
    "JSON", "Math", "Promise", "RegExp", "Date", "Array",
    "Object", "Map", "Set", "URL", "Error", "Buffer", "Proxy",
    "Record", "Partial", "Required", "Readonly", "Pick", "Omit",
    "Uint8Array", "URLSearchParams", "Response", "Request", "Headers",
  ]

  private static func isPascalCaseTypeName(_ word: String) -> Bool {
    guard word.count >= 2, let first = word.first, first.isUppercase else { return false }
    return word.dropFirst().contains(where: \.isLowercase)
  }

  private static func isSpace(_ c: UInt16) -> Bool {
    c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D
  }

  private static func isInlineSpace(_ c: UInt16) -> Bool {
    c == 0x20 || c == 0x09
  }

  private static func isDigit(_ c: UInt16) -> Bool {
    c >= 0x30 && c <= 0x39
  }

  private static func isASCIILetter(_ c: UInt16) -> Bool {
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
  }

  private static func isIdentStart(_ c: UInt16) -> Bool {
    isASCIILetter(c) || c == 0x5F || c == 0x24  // '_' or '$'
  }

  private static func isIdentPart(_ c: UInt16) -> Bool {
    isIdentStart(c) || isDigit(c)
  }

  private static func isHexDigit(_ c: UInt16) -> Bool {
    isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66)
  }

  private static func scanNumber(_ u: [UInt16], from start: Int) -> Int {
    let n = u.count
    var i = start
    if i < n && u[i] == 0x2D { i += 1 }
    if i + 1 < n && u[i] == 0x30 && (u[i + 1] == 0x78 || u[i + 1] == 0x58) {
      i += 2
      while i < n && (isHexDigit(u[i]) || u[i] == 0x5F) { i += 1 }
      return i
    }
    while i < n && (isDigit(u[i]) || u[i] == 0x5F) { i += 1 }
    if i + 1 < n && u[i] == 0x2E && isDigit(u[i + 1]) {
      i += 1
      while i < n && (isDigit(u[i]) || u[i] == 0x5F) { i += 1 }
    }
    if i < n && (u[i] == 0x65 || u[i] == 0x45) {
      var exp = i + 1
      if exp < n && (u[exp] == 0x2B || u[exp] == 0x2D) { exp += 1 }
      if exp < n && isDigit(u[exp]) {
        i = exp
        while i < n && isDigit(u[i]) { i += 1 }
      }
    }
    return i
  }

  private static func isYAMLNumber(_ word: String) -> Bool {
    guard !word.isEmpty else { return false }
    if word.hasPrefix("0x") || word.hasPrefix("0X") {
      return word.count > 2 && word.dropFirst(2).allSatisfy { $0.isHexDigit }
    }
    var hasDigit = false
    var hasDot = false
    for (idx, ch) in word.enumerated() {
      if ch.isNumber {
        hasDigit = true
      } else if ch == "." && !hasDot {
        hasDot = true
      } else if (ch == "-" || ch == "+") && idx == 0 {
        continue
      } else {
        return false
      }
    }
    return hasDigit
  }

  private static func sliceASCII(_ u: [UInt16], _ start: Int, _ end: Int) -> String {
    String(utf16CodeUnits: Array(u[start..<end]), count: end - start)
  }
}
