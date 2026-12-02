import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 查找与替换引擎

nonisolated struct CodeSearchMatch: Equatable, Sendable {
  let range: NSRange
}

nonisolated enum CodeSearchEngine {
  static func matches(
    in text: String,
    query: String,
    caseSensitive: Bool,
    isRegex: Bool
  ) -> [NSRange] {
    guard !query.isEmpty, !text.isEmpty else { return [] }
    let fullRange = NSRange(location: 0, length: (text as NSString).length)
    if isRegex {
      let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
      guard let regex = try? NSRegularExpression(pattern: query, options: options) else {
        return []
      }
      return regex.matches(in: text, options: [], range: fullRange).map(\.range).filter {
        $0.length > 0
      }
    }

    let nsText = text as NSString
    let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
    var results: [NSRange] = []
    var searchLocation = 0
    while searchLocation < fullRange.length {
      let remaining = NSRange(location: searchLocation, length: fullRange.length - searchLocation)
      let found = nsText.range(of: query, options: options, range: remaining)
      guard found.location != NSNotFound, found.length > 0 else { break }
      results.append(found)
      searchLocation = found.location + found.length
    }
    return results
  }

  static func replacing(
    in text: String,
    range: NSRange,
    with replacement: String
  ) -> String {
    let nsText = text as NSString
    guard range.location >= 0, range.location + range.length <= nsText.length else { return text }
    return nsText.replacingCharacters(in: range, with: replacement)
  }

  static func replacingAll(
    in text: String,
    query: String,
    replacement: String,
    caseSensitive: Bool,
    isRegex: Bool
  ) -> (text: String, count: Int) {
    let found = matches(in: text, query: query, caseSensitive: caseSensitive, isRegex: isRegex)
    guard !found.isEmpty else { return (text, 0) }
    let mutable = NSMutableString(string: text)
    for range in found.reversed() {
      mutable.replaceCharacters(in: range, with: replacement)
    }
    return (mutable as String, found.count)
  }
}

// MARK: - macOS 代码编辑器视图

/// macOS 高性能代码高亮编辑器（零第三方依赖，基于 `NSTextView` + 同步行号标尺 + 120ms 防抖高亮 + 150KB 大文件保护）。
struct SubStoreCodeEditorView: View {
  @Environment(\.dismiss) private var dismiss

  let title: String
  @Binding var text: String
  @Binding var language: SubStoreCodeLanguage
  /// 嵌入其他页面时设为 `true`，隐藏独立关闭按钮。
  var embedded: Bool = false
  /// 是否允许在顶栏切换语言。
  var allowsLanguageSwitching: Bool = true
  /// 是否允许从本地文件导入。
  var allowsFileImport: Bool = true
  /// 是否允许直接格式化。
  var allowsFormatting: Bool = true
  /// 无障碍标识。
  var editorAccessibilityIdentifier: String = "全屏代码编辑器"
  /// 额外的关闭回调（为空时使用 `dismiss()`）。
  var onClose: (() -> Void)?

  @State private var wrapsLines = true
  @State private var showsFindBar = false
  @State private var showsReplaceRow = false
  @State private var searchQuery = ""
  @State private var replaceText = ""
  @State private var caseSensitive = false
  @State private var useRegex = false
  @State private var activeMatchIndex = 0
  @State private var scrollToRangeToken = UUID()
  @State private var targetScrollRange: NSRange?
  @State private var showsFileImporter = false
  @State private var bannerMessage: (text: String, tone: SubStoreTone)?
  @State private var bannerDismissTask: Task<Void, Never>?

  private var stats: (lines: Int, bytes: Int) {
    SubStoreSyntaxHighlighter.metrics(for: text)
  }

  private var byteSizeText: String {
    ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
  }

  private var subtitleText: String {
    "\(language.shortTitle) · \(stats.lines) 行 · \(byteSizeText)"
  }

  private var isLargeFileProtected: Bool {
    SubStoreSyntaxHighlighter.requiresLargeFileProtection(text)
  }

  private var searchMatches: [NSRange] {
    guard showsFindBar, !searchQuery.isEmpty else { return [] }
    return CodeSearchEngine.matches(
      in: text,
      query: searchQuery,
      caseSensitive: caseSensitive,
      isRegex: useRegex
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      editorToolbar
      editorCore
    }
    .fileImporter(
      isPresented: $showsFileImporter,
      allowedContentTypes: [.plainText, .json, .yaml, .sourceCode, .data],
      allowsMultipleSelection: false
    ) { result in
      handleFileImport(result)
    }
    .onChange(of: searchQuery) { _, _ in
      activeMatchIndex = 0
      jumpToCurrentMatch()
    }
    .onChange(of: caseSensitive) { _, _ in
      activeMatchIndex = 0
      jumpToCurrentMatch()
    }
    .onChange(of: useRegex) { _, _ in
      activeMatchIndex = 0
      jumpToCurrentMatch()
    }
    .onDisappear {
      bannerDismissTask?.cancel()
    }
  }

  // MARK: - 顶部工具栏

  private var editorToolbar: some View {
    HStack(spacing: 8) {
      if !embedded {
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(verbatim: subtitleText)
            .font(SubStoreTypography.pill)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }
      } else {
        KindTag(verbatim: language.shortTitle)
        Text(verbatim: "\(stats.lines) 行 · \(byteSizeText)")
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 8)

      if allowsLanguageSwitching {
        languageMenu
      }
      findToggleButton
      moreActionsMenu

      if !embedded {
        Button("完成") {
          if let onClose {
            onClose()
          } else {
            dismiss()
          }
        }
        .buttonStyle(.primary(.small))
        .accessibilityIdentifier("关闭代码编辑器")
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(SubStorePalette.card)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  private var editorCore: some View {
    VStack(spacing: 0) {
      if isLargeFileProtected {
        largeFileCapsuleBar
      }

      if showsFindBar {
        findAndReplaceBar
      }

      if let bannerMessage {
        statusBanner(text: bannerMessage.text, tone: bannerMessage.tone)
      }

      MacCodeEditorRepresentable(
        text: $text,
        language: language,
        wrapsLines: wrapsLines,
        searchMatches: searchMatches,
        activeMatchIndex: searchMatches.isEmpty
          ? nil
          : min(activeMatchIndex, searchMatches.count - 1),
        targetScrollRange: targetScrollRange,
        scrollToRangeToken: scrollToRangeToken,
        accessibilityIdentifier: editorAccessibilityIdentifier
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(SubStorePalette.codeBlock)
    }
    .background(SubStorePalette.codeBlock)
  }

  private var languageMenu: some View {
    Menu {
      ForEach(SubStoreCodeLanguage.allCases) { item in
        Button {
          language = item
        } label: {
          if language == item {
            Label(item.title, systemImage: "checkmark")
          } else {
            Text(item.title)
          }
        }
      }
    } label: {
      Text(verbatim: language.shortTitle)
        .font(SubStoreTypography.pill)
        .foregroundStyle(SubStorePalette.ink2)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(SubStorePalette.subtle, in: Capsule())
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .accessibilityLabel("切换代码语言")
    .accessibilityIdentifier("切换代码语言")
  }

  private var findToggleButton: some View {
    Button {
      withAnimation(.snappy(duration: 0.2)) {
        showsFindBar.toggle()
        if !showsFindBar {
          showsReplaceRow = false
        }
      }
    } label: {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(showsFindBar ? SubStorePalette.control : SubStorePalette.ink2)
        .frame(width: 26, height: 26)
    }
    .buttonStyle(.plain)
    .keyboardShortcut("f", modifiers: .command)
    .help("查找与替换 (⌘F)")
    .accessibilityLabel("查找与替换")
    .accessibilityIdentifier("切换查找替换")
  }

  private var moreActionsMenu: some View {
    Menu {
      if allowsFormatting {
        Button("格式化代码", systemImage: "text.alignleft") {
          performFormat()
        }
      }
      Button("语法校验", systemImage: "checkmark.seal") {
        performValidation()
      }
      Divider()
      Button(
        wrapsLines ? "切换为横向滚动" : "切换为自动换行",
        systemImage: wrapsLines ? "arrow.left.and.right.text.vertical" : "text.word.spacing"
      ) {
        wrapsLines.toggle()
      }
      if allowsFileImport {
        Button("从本地文件导入…", systemImage: "square.and.arrow.down") {
          showsFileImporter = true
        }
      }
      Button("复制全文", systemImage: "doc.on.doc") {
        ClipboardService.copy(text)
        showBanner("已复制全文", tone: .ok)
      }
    } label: {
      Image(systemName: "ellipsis.circle")
        .foregroundStyle(SubStorePalette.ink2)
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .accessibilityLabel("更多代码操作")
    .accessibilityIdentifier("代码编辑器更多菜单")
  }

  private var largeFileCapsuleBar: some View {
    HStack(spacing: 6) {
      Image(systemName: "bolt.shield")
        .font(SubStoreTypography.icon(12, .medium))
      Text("大文件保护已开启（>150KB / 4000行）：自动降级纯文本以保持流畅输入")
        .font(SubStoreTypography.pill)
        .lineLimit(1)
      Spacer(minLength: 0)
    }
    .foregroundStyle(SubStorePalette.warning)
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(SubStorePalette.warningTint)
  }

  private var findAndReplaceBar: some View {
    let matches = searchMatches
    let countLabel =
      matches.isEmpty
      ? (searchQuery.isEmpty ? "0" : "0 / 0")
      : "\(min(activeMatchIndex, matches.count - 1) + 1) / \(matches.count)"

    return VStack(spacing: 8) {
      HStack(spacing: 6) {
        Button {
          withAnimation(.snappy(duration: 0.18)) {
            showsReplaceRow.toggle()
          }
        } label: {
          Image(systemName: showsReplaceRow ? "chevron.down" : "chevron.right")
            .font(SubStoreTypography.icon(12, .semibold))
            .foregroundStyle(SubStorePalette.ink2)
            .frame(width: 24, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsReplaceRow ? "收起替换栏" : "展开替换栏")

        TextField("查找内容", text: $searchQuery)
          .font(SubStoreTypography.code)
          .textFieldStyle(.plain)
          .autocorrectionDisabled()
          .padding(.horizontal, 9)
          .frame(height: 28)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )
          .accessibilityIdentifier("代码查找输入框")

        Button {
          caseSensitive.toggle()
        } label: {
          Text("Aa")
            .font(SubStoreTypography.pill)
            .foregroundStyle(caseSensitive ? SubStorePalette.onFill : SubStorePalette.ink2)
            .frame(width: 28, height: 26)
            .background(
              caseSensitive ? SubStorePalette.inkFill : SubStorePalette.card,
              in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("区分大小写")

        Button {
          useRegex.toggle()
        } label: {
          Text(".*")
            .font(SubStoreTypography.pill)
            .foregroundStyle(useRegex ? SubStorePalette.onFill : SubStorePalette.ink2)
            .frame(width: 28, height: 26)
            .background(
              useRegex ? SubStorePalette.inkFill : SubStorePalette.card,
              in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("正则表达式查找")

        Text(verbatim: countLabel)
          .font(SubStoreTypography.pill)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
          .frame(minWidth: 36, alignment: .trailing)

        Button {
          stepMatch(delta: -1)
        } label: {
          Image(systemName: "chevron.up")
            .font(SubStoreTypography.icon(12, .semibold))
            .frame(width: 24, height: 26)
        }
        .buttonStyle(.plain)
        .disabled(matches.isEmpty)
        .foregroundStyle(matches.isEmpty ? SubStorePalette.disabled : SubStorePalette.ink)

        Button {
          stepMatch(delta: 1)
        } label: {
          Image(systemName: "chevron.down")
            .font(SubStoreTypography.icon(12, .semibold))
            .frame(width: 24, height: 26)
        }
        .buttonStyle(.plain)
        .disabled(matches.isEmpty)
        .foregroundStyle(matches.isEmpty ? SubStorePalette.disabled : SubStorePalette.ink)
      }

      if showsReplaceRow {
        HStack(spacing: 6) {
          Spacer().frame(width: 24)

          TextField("替换为", text: $replaceText)
            .font(SubStoreTypography.code)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
              SubStorePalette.card,
              in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .accessibilityIdentifier("代码替换输入框")

          Button("替换") {
            replaceCurrent()
          }
          .buttonStyle(.secondary(.small))
          .disabled(matches.isEmpty)

          Button("全部替换") {
            replaceAll()
          }
          .buttonStyle(.primary(.small))
          .disabled(matches.isEmpty)
        }
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(SubStorePalette.subtle)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  private func statusBanner(text: String, tone: SubStoreTone) -> some View {
    HStack(spacing: 8) {
      Image(systemName: tone == .bad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        .font(SubStoreTypography.icon(14, .medium))
      Text(verbatim: text)
        .font(SubStoreTypography.facts)
        .lineLimit(2)
      Spacer(minLength: 4)
      Button {
        bannerMessage = nil
      } label: {
        Image(systemName: "xmark")
          .font(SubStoreTypography.icon(11, .semibold))
      }
      .buttonStyle(.plain)
    }
    .foregroundStyle(tone.ink)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(tone.tint)
  }

  // MARK: - 交互逻辑

  private func stepMatch(delta: Int) {
    let matches = searchMatches
    guard !matches.isEmpty else { return }
    activeMatchIndex = (activeMatchIndex + delta + matches.count) % matches.count
    jumpToCurrentMatch()
  }

  private func jumpToCurrentMatch() {
    let matches = searchMatches
    guard !matches.isEmpty else {
      targetScrollRange = nil
      return
    }
    let idx = min(activeMatchIndex, matches.count - 1)
    targetScrollRange = matches[idx]
    scrollToRangeToken = UUID()
  }

  private func replaceCurrent() {
    let matches = searchMatches
    guard !matches.isEmpty else { return }
    let idx = min(activeMatchIndex, matches.count - 1)
    text = CodeSearchEngine.replacing(in: text, range: matches[idx], with: replaceText)
    let remaining = searchMatches.count
    if remaining > 0 {
      activeMatchIndex = min(idx, remaining - 1)
      jumpToCurrentMatch()
    } else {
      activeMatchIndex = 0
    }
    showBanner("已替换 1 处匹配", tone: .ok)
  }

  private func replaceAll() {
    let result = CodeSearchEngine.replacingAll(
      in: text,
      query: searchQuery,
      replacement: replaceText,
      caseSensitive: caseSensitive,
      isRegex: useRegex
    )
    guard result.count > 0 else { return }
    text = result.text
    activeMatchIndex = 0
    showBanner("已全部替换 \(result.count) 处匹配", tone: .ok)
  }

  private func performFormat() {
    do {
      let result = try SubStoreCodeFormatter.format(text, language: language)
      text = result.formatted
      showBanner(result.message, tone: .ok)
    } catch {
      showBanner(error.localizedDescription, tone: .bad)
    }
  }

  private func performValidation() {
    let result = SubStoreCodeFormatter.validate(text, language: language)
    showBanner(result.message, tone: result.isValid ? .ok : .bad)
  }

  private func handleFileImport(_ result: Result<[URL], Error>) {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      do {
        let data = try Data(contentsOf: url)
        guard let imported = String(data: data, encoding: .utf8) else {
          showBanner("文件不是有效的 UTF-8 文本", tone: .bad)
          return
        }
        text = imported
        if allowsLanguageSwitching {
          let detected = SubStoreCodeLanguage.detect(
            content: imported,
            filenameHint: url.lastPathComponent
          )
          if detected != .plainText {
            language = detected
          }
        }
        showBanner("已导入 \(url.lastPathComponent)", tone: .ok)
      } catch {
        showBanner("读取文件失败：\(error.localizedDescription)", tone: .bad)
      }
    case .failure(let error):
      showBanner("导入失败：\(error.localizedDescription)", tone: .bad)
    }
  }

  private func showBanner(_ message: String, tone: SubStoreTone) {
    bannerDismissTask?.cancel()
    bannerMessage = (message, tone)
    bannerDismissTask = Task {
      try? await Task.sleep(for: .seconds(3.2))
      guard !Task.isCancelled else { return }
      bannerMessage = nil
    }
  }
}

// MARK: - AppKit 底层配置工厂（便于单元测试验证 NSTextView 配置不变量）

@MainActor
enum CodeEditorTextViewFactory {
  static let editorFont = SubStoreTypography.monoNSFont(13)
  static let lineSpacing: CGFloat = 3.5

  static var paragraphStyle: NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lineSpacing
    return style
  }

  /// 构建已完成编程编辑配置的标准 `NSTextView`（开启原生 Find Bar、Undo，禁用智能替换）。
  static func makeConfiguredTextView(frame: NSRect = .zero) -> NSTextView {
    let textView = NSTextView(frame: frame)
    textView.isEditable = true
    textView.isSelectable = true
    textView.isRichText = false
    textView.importsGraphics = false
    textView.allowsUndo = true
    textView.usesFindBar = true
    textView.isIncrementalSearchingEnabled = true

    // 禁用所有会破坏代码字符的智能替换与自动纠错
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.isContinuousSpellCheckingEnabled = false
    textView.isGrammarCheckingEnabled = false
    textView.isAutomaticDataDetectionEnabled = false
    textView.isAutomaticLinkDetectionEnabled = false
    textView.smartInsertDeleteEnabled = false

    textView.font = editorFont
    textView.textColor = SubStoreCodeColors.nsColor(.plain)
    textView.insertionPointColor = SubStorePalette.nsControl
    textView.backgroundColor = SubStorePalette.nsCodeBlock
    textView.drawsBackground = true
    textView.textContainerInset = NSSize(width: 10, height: 10)
    textView.typingAttributes = [
      .font: editorFont,
      .foregroundColor: SubStoreCodeColors.nsColor(.plain),
      .paragraphStyle: paragraphStyle,
    ]
    return textView
  }
}

// MARK: - NSViewRepresentable：NSScrollView + NSTextView + 同步行号标尺

private struct MacCodeEditorRepresentable: NSViewRepresentable {
  @Binding var text: String
  let language: SubStoreCodeLanguage
  let wrapsLines: Bool
  let searchMatches: [NSRange]
  let activeMatchIndex: Int?
  let targetScrollRange: NSRange?
  let scrollToRangeToken: UUID
  let accessibilityIdentifier: String

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let scrollView = NSScrollView()
    scrollView.borderType = .noBorder
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = !wrapsLines
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = true
    scrollView.backgroundColor = SubStorePalette.nsCodeBlock

    let textView = CodeEditorTextViewFactory.makeConfiguredTextView()
    textView.minSize = NSSize(width: 0, height: 0)
    textView.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude,
      height: CGFloat.greatestFiniteMagnitude
    )
    textView.isVerticallyResizable = true
    textView.autoresizingMask = [.width]
    textView.delegate = context.coordinator
    textView.setAccessibilityIdentifier(accessibilityIdentifier)

    scrollView.documentView = textView

    let ruler = CodeLineNumberRulerView(scrollView: scrollView, textView: textView)
    scrollView.verticalRulerView = ruler
    scrollView.hasVerticalRuler = true
    scrollView.rulersVisible = true

    context.coordinator.scrollView = scrollView
    context.coordinator.textView = textView
    context.coordinator.rulerView = ruler
    context.coordinator.applyWrapping(wrapsLines)
    context.coordinator.applyInitialContent(
      text: text,
      language: language,
      matches: searchMatches,
      activeIndex: activeMatchIndex
    )
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    let coordinator = context.coordinator
    coordinator.parent = self
    guard let textView = coordinator.textView else { return }

    textView.setAccessibilityIdentifier(accessibilityIdentifier)
    coordinator.applyWrapping(wrapsLines)

    let hasMarked = textView.hasMarkedText()
    let textChangedExternally = textView.string != text && !hasMarked
    let styleChanged =
      coordinator.lastLanguage != language
      || coordinator.lastMatches != searchMatches
      || coordinator.lastActiveMatchIndex != activeMatchIndex

    if textChangedExternally {
      let savedRange = textView.selectedRange()
      let savedOrigin = scrollView.contentView.bounds.origin
      coordinator.isProgrammaticUpdate = true
      textView.string = text
      coordinator.lastKnownText = text
      coordinator.isProgrammaticUpdate = false
      coordinator.applyHighlightImmediately(
        language: language,
        matches: searchMatches,
        activeIndex: activeMatchIndex
      )
      let nsLength = (text as NSString).length
      let clampedLocation = min(savedRange.location, nsLength)
      let clampedLength = min(savedRange.length, nsLength - clampedLocation)
      textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
      scrollView.contentView.scroll(to: savedOrigin)
      scrollView.reflectScrolledClipView(scrollView.contentView)
      coordinator.refreshRuler()
    } else if styleChanged && !hasMarked {
      coordinator.applyHighlightImmediately(
        language: language,
        matches: searchMatches,
        activeIndex: activeMatchIndex
      )
    }

    if coordinator.lastScrollToken != scrollToRangeToken {
      coordinator.lastScrollToken = scrollToRangeToken
      let nsLength = (textView.string as NSString).length
      if let range = targetScrollRange, range.location + range.length <= nsLength {
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
        coordinator.refreshRuler()
      }
    }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: MacCodeEditorRepresentable
    weak var scrollView: NSScrollView?
    weak var textView: NSTextView?
    weak var rulerView: CodeLineNumberRulerView?

    var isProgrammaticUpdate = false
    var lastKnownText = ""
    var lastLanguage: SubStoreCodeLanguage?
    var lastMatches: [NSRange] = []
    var lastActiveMatchIndex: Int?
    var lastScrollToken = UUID()
    private var lastWrapsLines: Bool?
    private var highlightTask: Task<Void, Never>?

    init(parent: MacCodeEditorRepresentable) {
      self.parent = parent
    }

    deinit {
      highlightTask?.cancel()
    }

    func applyWrapping(_ wraps: Bool) {
      guard lastWrapsLines != wraps, let scrollView, let textView else { return }
      lastWrapsLines = wraps
      scrollView.hasHorizontalScroller = !wraps
      textView.isHorizontallyResizable = !wraps
      if wraps {
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
          width: max(scrollView.contentSize.width, 1),
          height: CGFloat.greatestFiniteMagnitude
        )
      } else {
        textView.autoresizingMask = []
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(
          width: CGFloat.greatestFiniteMagnitude,
          height: CGFloat.greatestFiniteMagnitude
        )
      }
      refreshRuler()
    }

    func applyInitialContent(
      text: String,
      language: SubStoreCodeLanguage,
      matches: [NSRange],
      activeIndex: Int?
    ) {
      guard let textView else { return }
      isProgrammaticUpdate = true
      textView.string = text
      lastKnownText = text
      isProgrammaticUpdate = false
      applyHighlightImmediately(language: language, matches: matches, activeIndex: activeIndex)
      refreshRuler()
    }

    func textDidChange(_ notification: Notification) {
      guard !isProgrammaticUpdate, let textView else { return }
      // 保护中文 / IME 组合态输入：组合态中绝不打断 markedText 或重写属性
      if textView.hasMarkedText() {
        refreshRuler()
        return
      }
      let latest = textView.string
      if lastKnownText != latest {
        lastKnownText = latest
        if parent.text != latest {
          parent.text = latest
        }
      }
      refreshRuler()
      scheduleDebouncedHighlight()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      refreshRuler()
    }

    func refreshRuler() {
      rulerView?.needsDisplay = true
    }

    private func scheduleDebouncedHighlight() {
      highlightTask?.cancel()
      let language = parent.language
      let matches = parent.searchMatches
      let activeIndex = parent.activeMatchIndex
      highlightTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled, let self else { return }
        guard let textView = self.textView, !textView.hasMarkedText() else { return }
        self.applyHighlightImmediately(
          language: language,
          matches: matches,
          activeIndex: activeIndex
        )
      }
    }

    func applyHighlightImmediately(
      language: SubStoreCodeLanguage,
      matches: [NSRange],
      activeIndex: Int?
    ) {
      guard let textView, let textStorage = textView.textStorage else { return }
      guard !textView.hasMarkedText() else { return }

      lastLanguage = language
      lastMatches = matches
      lastActiveMatchIndex = activeIndex

      let currentText = textView.string
      let savedRange = textView.selectedRange()
      let font = CodeEditorTextViewFactory.editorFont
      let paragraph = CodeEditorTextViewFactory.paragraphStyle
      let totalLength = textStorage.length

      // 直接原地更新 textStorage 视觉属性：完整保留 NSUndoManager 撤销栈且不跳光标
      isProgrammaticUpdate = true
      textStorage.beginEditing()
      let fullRange = NSRange(location: 0, length: totalLength)
      textStorage.removeAttribute(.backgroundColor, range: fullRange)
      textStorage.setAttributes(
        [
          .font: font,
          .foregroundColor: SubStoreCodeColors.nsColor(.plain),
          .paragraphStyle: paragraph,
        ],
        range: fullRange
      )

      let shouldHighlight =
        language != .plainText
        && !SubStoreSyntaxHighlighter.requiresLargeFileProtection(currentText)

      if shouldHighlight {
        let spans = SubStoreSyntaxHighlighter.tokenize(currentText, language: language)
        for span in spans {
          guard span.utf16Location >= 0, span.utf16Location + span.utf16Length <= totalLength else {
            continue
          }
          textStorage.addAttribute(
            .foregroundColor,
            value: SubStoreCodeColors.nsColor(span.token),
            range: span.nsRange
          )
        }
      }

      if !matches.isEmpty {
        let matchBg = SubStoreCodeColors.matchNSColor
        let activeBg = SubStoreCodeColors.activeMatchNSColor
        for (index, range) in matches.enumerated() {
          guard range.location >= 0, range.location + range.length <= totalLength else { continue }
          textStorage.addAttribute(
            .backgroundColor,
            value: index == activeIndex ? activeBg : matchBg,
            range: range
          )
        }
      }

      textStorage.endEditing()
      isProgrammaticUpdate = false

      textView.typingAttributes = [
        .font: font,
        .foregroundColor: SubStoreCodeColors.nsColor(.plain),
        .paragraphStyle: paragraph,
      ]
      let clampedLocation = min(savedRange.location, totalLength)
      let clampedLength = min(savedRange.length, totalLength - clampedLocation)
      textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
      refreshRuler()
    }
  }
}

// MARK: - 同步滚动行号标尺 (NSRulerView)

@MainActor
private final class CodeLineNumberRulerView: NSRulerView {
  private weak var textView: NSTextView?
  private let lineNumberFont = SubStoreTypography.monoNSFont(11)

  init(scrollView: NSScrollView, textView: NSTextView) {
    self.textView = textView
    super.init(scrollView: scrollView, orientation: .verticalRuler)
    clientView = textView
    ruleThickness = 42
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleViewportChange),
      name: NSView.boundsDidChangeNotification,
      object: scrollView.contentView
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleViewportChange),
      name: NSView.frameDidChangeNotification,
      object: textView
    )
  }

  @available(*, unavailable)
  required init(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  @objc
  private func handleViewportChange() {
    needsDisplay = true
  }

  override func drawHashMarksAndLabels(in rect: NSRect) {
    SubStorePalette.nsCodeBlock.setFill()
    rect.fill()

    // 右侧 0.5pt 发丝分割线
    SubStorePalette.nsLine.setFill()
    NSRect(x: bounds.maxX - 0.5, y: rect.minY, width: 0.5, height: rect.height).fill()

    guard
      let textView,
      let layoutManager = textView.layoutManager,
      let textContainer = textView.textContainer
    else {
      return
    }

    let visibleRect = scrollView?.contentView.bounds ?? textView.visibleRect
    let insetTop = textView.textContainerInset.height
    let nsString = textView.string as NSString
    let visibleGlyphRange = layoutManager.glyphRange(
      forBoundingRect: visibleRect,
      in: textContainer
    )
    let visibleCharRange = layoutManager.characterRange(
      forGlyphRange: visibleGlyphRange,
      actualGlyphRange: nil
    )

    var lineNumber = 1
    var index = 0
    while index < visibleCharRange.location {
      index = NSMaxRange(nsString.lineRange(for: NSRange(location: index, length: 0)))
      lineNumber += 1
    }

    let attributes: [NSAttributedString.Key: Any] = [
      .font: lineNumberFont,
      .foregroundColor: SubStorePalette.nsInk3,
    ]

    let maxChar = NSMaxRange(visibleCharRange)
    var charIndex = visibleCharRange.location
    if nsString.length == 0 {
      drawLineNumber(1, atY: insetTop - visibleRect.minY, attributes: attributes)
      return
    }

    while charIndex <= maxChar, charIndex < nsString.length {
      let lineRange = nsString.lineRange(for: NSRange(location: charIndex, length: 0))
      let glyphRange = layoutManager.glyphRange(
        forCharacterRange: lineRange,
        actualCharacterRange: nil
      )
      var lineRect = layoutManager.lineFragmentRect(
        forGlyphAt: glyphRange.location,
        effectiveRange: nil
      )
      lineRect.origin.y += insetTop - visibleRect.minY
      drawLineNumber(lineNumber, atY: lineRect.minY, attributes: attributes)

      lineNumber += 1
      charIndex = NSMaxRange(lineRange)
    }
  }

  private func drawLineNumber(
    _ number: Int,
    atY y: CGFloat,
    attributes: [NSAttributedString.Key: Any]
  ) {
    let label = "\(number)" as NSString
    let size = label.size(withAttributes: attributes)
    let point = NSPoint(x: ruleThickness - size.width - 8, y: y + 1)
    label.draw(at: point, withAttributes: attributes)
  }
}
