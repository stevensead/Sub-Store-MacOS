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
  /// 是否展示组件内置顶部工具栏（外层已有单层 Sheet 工具栏时设为 `false`，避免双层堆叠）。
  var showsToolbar: Bool = true
  /// 是否允许在顶栏切换语言。
  var allowsLanguageSwitching: Bool = true
  /// 是否允许从本地文件导入。
  var allowsFileImport: Bool = true
  /// 是否允许直接格式化。
  var allowsFormatting: Bool = true
  /// 可选外部自动换行状态绑定（用于外层单层工具栏协同控制）。
  var externalWrapsLines: Binding<Bool>?
  /// 可选外部查找栏显隐绑定（用于外层单层工具栏协同控制）。
  var externalShowsFindBar: Binding<Bool>?
  /// 可选外部触发「格式化」令牌。
  var externalFormatTrigger: UUID?
  /// 可选外部触发「语法校验」令牌。
  var externalValidateTrigger: UUID?
  /// 可选外部触发「导入本地文件」令牌。
  var externalImportTrigger: UUID?
  /// 无障碍标识。
  var editorAccessibilityIdentifier: String = "全屏代码编辑器"
  /// 额外的关闭回调（为空时使用 `dismiss()`）。
  var onClose: (() -> Void)?

  @State private var internalWrapsLines = true
  @State private var internalShowsFindBar = false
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
  @FocusState private var isSearchFieldFocused: Bool

  private var wrapsLinesBinding: Binding<Bool> {
    externalWrapsLines ?? $internalWrapsLines
  }

  private var showsFindBarBinding: Binding<Bool> {
    externalShowsFindBar ?? $internalShowsFindBar
  }

  private var wrapsLines: Bool {
    wrapsLinesBinding.wrappedValue
  }

  private var showsFindBar: Bool {
    showsFindBarBinding.wrappedValue
  }

  private var stats: (lines: Int, bytes: Int) {
    SubStoreSyntaxHighlighter.metrics(for: text)
  }

  private var byteSizeText: String {
    ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
  }

  private var subtitleText: String {
    L10n.tr("%@ · %lld 行 · %@", language.shortTitle, stats.lines, byteSizeText)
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
      if showsToolbar {
        editorToolbar
      }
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
    .onChange(of: showsFindBar) { _, shown in
      if shown {
        Task { @MainActor in
          isSearchFieldFocused = true
        }
      } else {
        showsReplaceRow = false
        isSearchFieldFocused = false
      }
    }
    .onChange(of: externalFormatTrigger) { _, token in
      guard token != nil else { return }
      performFormat()
    }
    .onChange(of: externalValidateTrigger) { _, token in
      guard token != nil else { return }
      performValidation()
    }
    .onChange(of: externalImportTrigger) { _, token in
      guard token != nil else { return }
      showsFileImporter = true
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
        Text(L10n.tr("%lld 行 · %@", stats.lines, byteSizeText))
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 8)

      if allowsLanguageSwitching {
        languageMenu
      }
      if allowsFormatting {
        formatToolbarButton
      }
      findToggleButton
      moreActionsMenu

      if !embedded {
        Button(L10n.tr("完成")) {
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
    .fixedSize(horizontal: false, vertical: true)
    .zIndex(2)
  }

  private var editorCore: some View {
    VStack(spacing: 0) {
      if isLargeFileProtected {
        largeFileCapsuleBar
      }

      if showsFindBar {
        findAndReplaceBar
          .fixedSize(horizontal: false, vertical: true)
          .transition(.identity)
          .zIndex(3)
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
      .overlay {
        Rectangle()
          .strokeBorder(SubStorePalette.codeBlockRing, lineWidth: SubStoreMetrics.Size.hairline)
          .allowsHitTesting(false)
      }
    }
    .background(SubStorePalette.codeBlock)
  }

  private var formatToolbarButton: some View {
    Button {
      performFormat()
    } label: {
      Label(L10n.tr("格式化"), systemImage: "text.alignleft")
        .font(SubStoreTypography.pill)
        .foregroundStyle(SubStorePalette.ink2)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(SubStorePalette.subtle, in: Capsule())
    }
    .buttonStyle(.plain)
    .keyboardShortcut("f", modifiers: [.shift, .option])
    .help(L10n.tr("格式化代码 (⇧⌥F)"))
    .accessibilityIdentifier("内联代码格式化")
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
    .accessibilityLabel(L10n.tr("切换代码语言"))
    .accessibilityIdentifier("切换代码语言")
  }

  private var findToggleButton: some View {
    Button {
      showsFindBarBinding.wrappedValue.toggle()
      if !showsFindBarBinding.wrappedValue {
        showsReplaceRow = false
      }
    } label: {
      HStack(spacing: 4) {
        Image(systemName: "magnifyingglass")
          .font(SubStoreTypography.icon(11.5, .medium))
        Text(L10n.tr("查找"))
          .font(SubStoreTypography.pill)
      }
      .foregroundStyle(showsFindBar ? SubStorePalette.control : SubStorePalette.ink2)
      .padding(.horizontal, 8)
      .frame(height: 24)
      .background(
        showsFindBar ? SubStorePalette.controlTint : SubStorePalette.subtle,
        in: Capsule()
      )
    }
    .buttonStyle(.plain)
    .keyboardShortcut("f", modifiers: .command)
    .help(L10n.tr("查找与替换 (⌘F)"))
    .accessibilityLabel(L10n.tr("查找与替换"))
    .accessibilityIdentifier("切换查找替换")
  }

  private var moreActionsMenu: some View {
    Menu {
      if allowsFormatting {
        Button(L10n.tr("格式化代码"), systemImage: "text.alignleft") {
          performFormat()
        }
      }
      Button(L10n.tr("语法校验"), systemImage: "checkmark.seal") {
        performValidation()
      }
      Divider()
      Button(
        wrapsLines ? L10n.tr("切换为横向滚动") : L10n.tr("切换为自动换行"),
        systemImage: wrapsLines ? "arrow.left.and.right.text.vertical" : "text.word.spacing"
      ) {
        wrapsLinesBinding.wrappedValue.toggle()
      }
      if allowsFileImport {
        Button(L10n.tr("从本地文件导入…"), systemImage: "square.and.arrow.down") {
          showsFileImporter = true
        }
      }
      Button(L10n.tr("复制全文"), systemImage: "doc.on.doc") {
        ClipboardService.copy(text)
        showBanner(L10n.tr("已复制全文"), tone: .ok)
      }
    } label: {
      Image(systemName: "ellipsis.circle")
        .foregroundStyle(SubStorePalette.ink2)
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .accessibilityLabel(L10n.tr("更多代码操作"))
    .accessibilityIdentifier("代码编辑器更多菜单")
  }

  private var largeFileCapsuleBar: some View {
    HStack(spacing: 6) {
      Image(systemName: "bolt.shield")
        .font(SubStoreTypography.icon(12, .medium))
      Text(L10n.tr("大文件保护已开启（>150KB / 4000行）：自动降级纯文本以保持流畅输入"))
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
          showsReplaceRow.toggle()
        } label: {
          Image(systemName: showsReplaceRow ? "chevron.down" : "chevron.right")
            .font(SubStoreTypography.icon(12, .semibold))
            .foregroundStyle(SubStorePalette.ink2)
            .frame(width: 24, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsReplaceRow ? L10n.tr("收起替换栏") : L10n.tr("展开替换栏"))

        TextField(L10n.tr("查找内容"), text: $searchQuery)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink)
          .textFieldStyle(.plain)
          .autocorrectionDisabled()
          .focused($isSearchFieldFocused)
          .padding(.horizontal, 9)
          .frame(height: 28)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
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
        .accessibilityLabel(L10n.tr("区分大小写"))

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
        .accessibilityLabel(L10n.tr("正则表达式查找"))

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

          TextField(L10n.tr("替换为"), text: $replaceText)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
              SubStorePalette.card,
              in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay {
              RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
            .accessibilityIdentifier("代码替换输入框")

          Button(L10n.tr("替换")) {
            replaceCurrent()
          }
          .buttonStyle(.secondary(.small))
          .disabled(matches.isEmpty)

          Button(L10n.tr("全部替换")) {
            replaceAll()
          }
          .buttonStyle(.primary(.small))
          .disabled(matches.isEmpty)
        }
        .transition(.identity)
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
    showBanner(L10n.tr("已替换 1 处匹配"), tone: .ok)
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
    showBanner(L10n.tr("已全部替换 %lld 处匹配", result.count), tone: .ok)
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
          showBanner(L10n.tr("文件不是有效的 UTF-8 文本"), tone: .bad)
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
        showBanner(L10n.tr("已导入 %@", url.lastPathComponent), tone: .ok)
      } catch {
        showBanner(L10n.tr("读取文件失败：%@", error.localizedDescription), tone: .bad)
      }
    case .failure(let error):
      showBanner(L10n.tr("导入失败：%@", error.localizedDescription), tone: .bad)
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

// MARK: - AppKit 底层配置工厂与自适应布局 ScrollView

@MainActor
enum CodeEditorTextViewFactory {
  static let defaultInitialFrame = NSRect(x: 0, y: 0, width: 640, height: 420)
  static let editorFont = SubStoreTypography.monoNSFont(13)
  static let lineSpacing: CGFloat = 3.5

  static var paragraphStyle: NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lineSpacing
    return style
  }

  /// 在指定 `NSAppearance` 绘图上下文中解析为确定的实体 sRGB `NSColor`，
  /// 避免动态色彩提供者在 `NSTextStorage` 渲染管线中失效或透明。
  static func resolveNSColor(_ color: NSColor, for appearance: NSAppearance) -> NSColor {
    var resolved = color
    appearance.performAsCurrentDrawingAppearance {
      resolved = color.usingColorSpace(.sRGB) ?? color
    }
    return resolved
  }

  /// 构建纯正 TextKit 1 显式装配的标准代码编辑 `NSTextView`：
  /// 显式构造 `NSTextStorage` → `NSLayoutManager` → `NSTextContainer` → `NSTextView(frame:textContainer:)`，
  /// 杜绝 macOS 15+ 默认 TextKit 2 在访问 `layoutManager` 时静默降级导致正文空白。
  static func makeConfiguredTextView(
    frame: NSRect = defaultInitialFrame,
    wrapsLines: Bool = true,
    appearance: NSAppearance? = nil
  ) -> NSTextView {
    let safeFrame =
      (frame.width > 1 && frame.height > 1) ? frame : defaultInitialFrame
    let containerInset = NSSize(width: 10, height: 10)
    let initialContentWidth =
      wrapsLines
      ? max(safeFrame.width - containerInset.width * 2, 100)
      : CGFloat.greatestFiniteMagnitude

    let textStorage = NSTextStorage()
    let layoutManager = NSLayoutManager()
    layoutManager.allowsNonContiguousLayout = false
    textStorage.addLayoutManager(layoutManager)
    let textContainer = NSTextContainer(
      containerSize: NSSize(width: initialContentWidth, height: .greatestFiniteMagnitude)
    )
    textContainer.widthTracksTextView = wrapsLines
    layoutManager.addTextContainer(textContainer)

    let textView = NSTextView(
      frame: NSRect(origin: .zero, size: safeFrame.size),
      textContainer: textContainer
    )
    assert(textView.textLayoutManager == nil, "代码编辑器必须使用纯正 TextKit 1 管线")
    assert(textView.layoutManager === layoutManager, "layoutManager 绑定不一致")
    assert(textView.textStorage === textStorage, "textStorage 绑定不一致")
    assert(textView.textContainer === textContainer, "textContainer 绑定不一致")

    textView.isEditable = true
    textView.isSelectable = true
    textView.isRichText = false
    textView.importsGraphics = false
    textView.allowsUndo = true
    textView.usesFindBar = true
    textView.isIncrementalSearchingEnabled = true
    textView.usesAdaptiveColorMappingForDarkAppearance = false
    textView.postsFrameChangedNotifications = true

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

    let activeAppearance =
      appearance ?? NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)
      ?? textView.effectiveAppearance
    let plainColor = resolveNSColor(SubStoreCodeColors.nsColor(.plain), for: activeAppearance)
    let insertionColor = resolveNSColor(SubStorePalette.nsControl, for: activeAppearance)
    let backgroundColor = resolveNSColor(SubStorePalette.nsCodeBlock, for: activeAppearance)

    textView.font = editorFont
    textView.textColor = plainColor
    textView.insertionPointColor = insertionColor
    textView.backgroundColor = backgroundColor
    textView.drawsBackground = true
    textView.textContainerInset = containerInset
    textView.typingAttributes = [
      .font: editorFont,
      .foregroundColor: plainColor,
      .paragraphStyle: paragraphStyle,
    ]
    return textView
  }

  /// 使用给定 `NSAppearance` 解析全部实体 sRGB 颜色并原地写入 `textStorage`、背景、光标与 `typingAttributes`。
  static func applyResolvedSyntaxHighlight(
    to textView: NSTextView,
    language: SubStoreCodeLanguage,
    appearance: NSAppearance,
    matches: [NSRange] = [],
    activeMatchIndex: Int? = nil
  ) {
    guard let textStorage = textView.textStorage else { return }

    let plainColor = resolveNSColor(SubStoreCodeColors.nsColor(.plain), for: appearance)
    let backgroundColor = resolveNSColor(SubStorePalette.nsCodeBlock, for: appearance)
    let insertionColor = resolveNSColor(SubStorePalette.nsControl, for: appearance)

    textView.drawsBackground = true
    textView.backgroundColor = backgroundColor
    textView.textColor = plainColor
    textView.insertionPointColor = insertionColor

    let currentText = textView.string
    let font = editorFont
    let paragraph = paragraphStyle
    let totalLength = textStorage.length

    var resolvedTokenColors: [SubStoreCodeColors.Token: NSColor] = [.plain: plainColor]
    func color(for token: SubStoreCodeColors.Token) -> NSColor {
      if let cached = resolvedTokenColors[token] {
        return cached
      }
      let resolved = resolveNSColor(SubStoreCodeColors.nsColor(token), for: appearance)
      resolvedTokenColors[token] = resolved
      return resolved
    }

    textStorage.beginEditing()
    let fullRange = NSRange(location: 0, length: totalLength)
    textStorage.removeAttribute(.backgroundColor, range: fullRange)
    textStorage.setAttributes(
      [
        .font: font,
        .foregroundColor: plainColor,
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
          value: color(for: span.token),
          range: span.nsRange
        )
      }
    }

    if !matches.isEmpty {
      let matchBg = resolveNSColor(SubStoreCodeColors.matchNSColor, for: appearance)
      let activeBg = resolveNSColor(SubStoreCodeColors.activeMatchNSColor, for: appearance)
      for (index, range) in matches.enumerated() {
        guard range.location >= 0, range.location + range.length <= totalLength else { continue }
        textStorage.addAttribute(
          .backgroundColor,
          value: index == activeMatchIndex ? activeBg : matchBg,
          range: range
        )
      }
    }

    textStorage.endEditing()

    textView.typingAttributes = [
      .font: font,
      .foregroundColor: plainColor,
      .paragraphStyle: paragraph,
    ]
    if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
      layoutManager.ensureLayout(for: textContainer)
    }
    textView.needsDisplay = true
  }

  /// 构建纯净无 `NSRulerView` 的 `CodeEditorScrollView` + TextKit 1 `NSTextView`（便于容器与单元测试复用）。
  static func makeEditorScrollView(
    frame: NSRect = defaultInitialFrame,
    wrapsLines: Bool = true
  ) -> (
    scrollView: CodeEditorScrollView,
    textView: NSTextView
  ) {
    let safeFrame = (frame.width > 1 && frame.height > 1) ? frame : defaultInitialFrame
    let scrollView = CodeEditorScrollView(frame: safeFrame)
    let activeAppearance = scrollView.effectiveAppearance
    let resolvedBg = resolveNSColor(SubStorePalette.nsCodeBlock, for: activeAppearance)

    scrollView.borderType = .noBorder
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = !wrapsLines
    scrollView.autohidesScrollers = true
    scrollView.automaticallyAdjustsContentInsets = false
    scrollView.contentInsets = NSEdgeInsetsZero
    scrollView.scrollerInsets = NSEdgeInsetsZero
    scrollView.hasVerticalRuler = false
    scrollView.hasHorizontalRuler = false
    scrollView.rulersVisible = false
    scrollView.drawsBackground = true
    scrollView.backgroundColor = resolvedBg
    scrollView.contentView.drawsBackground = true
    scrollView.contentView.backgroundColor = resolvedBg
    scrollView.contentView.postsBoundsChangedNotifications = true

    let textView = makeConfiguredTextView(
      frame: NSRect(origin: .zero, size: safeFrame.size),
      wrapsLines: wrapsLines,
      appearance: activeAppearance
    )
    textView.minSize = NSSize(width: max(safeFrame.width, 120), height: max(safeFrame.height, 120))
    textView.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude,
      height: CGFloat.greatestFiniteMagnitude
    )
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = !wrapsLines
    textView.autoresizingMask = wrapsLines ? [.width] : []

    scrollView.documentView = textView
    scrollView.editorTextView = textView
    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines, force: true)
    return (scrollView, textView)
  }

  /// 构建独立行号槽 + 纯净 `CodeEditorScrollView` 的原生双栏容器（彻底摆脱 `NSRulerView` 在 macOS 26 layer-backed `NSHostingView` 下的坐标错位与正文吞绘）。
  static func makeEditorContainerView(
    frame: NSRect = defaultInitialFrame,
    wrapsLines: Bool = true
  ) -> CodeEditorContainerView {
    CodeEditorContainerView(frame: frame, wrapsLines: wrapsLines)
  }
}

/// 原生双栏代码编辑器容器（左侧独立自绘行号槽 + 右侧纯净 `NSScrollView`/`NSTextView`）：
/// - 彻底避免 `NSRulerView` 在 macOS 26 SwiftUI `NSHostingView` 中破坏 `NSClipView` 坐标与图层合成导致正文全白；
/// - 监听滚动视口与外观变化，实时同步行号槽重绘与 6 色语法色板。
@MainActor
final class CodeEditorContainerView: NSView {
  let gutterView: CodeLineNumberGutterView
  let scrollView: CodeEditorScrollView
  let textView: NSTextView
  var onEffectiveAppearanceChanged: (() -> Void)?

  override var isFlipped: Bool { true }

  init(frame: NSRect = CodeEditorTextViewFactory.defaultInitialFrame, wrapsLines: Bool = true) {
    let safeFrame =
      (frame.width > 1 && frame.height > 1) ? frame : CodeEditorTextViewFactory.defaultInitialFrame
    let gutterWidth = CodeLineNumberGutterView.defaultWidth
    let scrollFrame = NSRect(
      x: gutterWidth,
      y: 0,
      width: max(120, safeFrame.width - gutterWidth),
      height: safeFrame.height
    )
    let built = CodeEditorTextViewFactory.makeEditorScrollView(
      frame: scrollFrame,
      wrapsLines: wrapsLines
    )
    self.scrollView = built.scrollView
    self.textView = built.textView
    self.gutterView = CodeLineNumberGutterView(
      scrollView: built.scrollView,
      textView: built.textView
    )
    super.init(frame: safeFrame)

    wantsLayer = true
    clipsToBounds = true
    layer?.masksToBounds = true
    gutterView.frame = NSRect(x: 0, y: 0, width: gutterWidth, height: safeFrame.height)
    addSubview(gutterView)
    addSubview(scrollView)

    scrollView.onLayoutDidSync = { [weak self] in
      self?.refreshGutter()
    }
    scrollView.onEffectiveAppearanceChanged = { [weak self] in
      self?.handleAppearanceChanged()
    }
    layoutSubviewsExplicitly(forceSync: true)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    layoutSubviewsExplicitly(forceSync: false)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    layoutSubviewsExplicitly(forceSync: false)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else { return }
    handleAppearanceChanged()
    layoutSubviewsExplicitly(forceSync: true)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    handleAppearanceChanged()
  }

  func refreshGutter() {
    let desiredWidth = gutterView.recommendedWidth()
    if abs(gutterView.frame.width - desiredWidth) > 0.5 {
      layoutSubviewsExplicitly(forceSync: false)
    }
    gutterView.needsDisplay = true
  }

  private func handleAppearanceChanged() {
    let appearance = effectiveAppearance
    let resolvedBg = CodeEditorTextViewFactory.resolveNSColor(
      SubStorePalette.nsCodeBlock,
      for: appearance
    )
    layer?.backgroundColor = resolvedBg.cgColor
    scrollView.backgroundColor = resolvedBg
    scrollView.contentView.drawsBackground = true
    scrollView.contentView.backgroundColor = resolvedBg
    onEffectiveAppearanceChanged?()
    gutterView.needsDisplay = true
    textView.needsDisplay = true
  }

  func layoutSubviewsExplicitly(forceSync: Bool) {
    let totalWidth = max(bounds.width, 180)
    let totalHeight = max(bounds.height, 120)
    let gutterWidth = gutterView.recommendedWidth()
    let editorWidth = max(120, totalWidth - gutterWidth)

    let targetGutterFrame = NSRect(x: 0, y: 0, width: gutterWidth, height: totalHeight)
    if gutterView.frame != targetGutterFrame {
      gutterView.frame = targetGutterFrame
    }

    let targetScrollFrame = NSRect(
      x: gutterWidth,
      y: 0,
      width: editorWidth,
      height: totalHeight
    )
    if scrollView.frame != targetScrollFrame {
      scrollView.frame = targetScrollFrame
    }

    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: scrollView.wrapsLines, force: forceSync)
    gutterView.needsDisplay = true
  }
}

/// 自定义代码编辑器滚动容器：
/// - 根治 SwiftUI 首次构造时 0 宽度导致 `NSTextContainer` 被锁死 1pt、正文空白不可见的布局问题；
/// - 每次 `layout()` / `setFrameSize(_:)` 均自动同步 `NSTextView` 与 `NSTextContainer` 尺寸并保持原点归零；
/// - 监听 `viewDidChangeEffectiveAppearance()` 瞬时同步浅/深主题语法色板与背景色。
@MainActor
final class CodeEditorScrollView: NSScrollView {
  weak var editorTextView: NSTextView?
  private(set) var wrapsLines: Bool = true
  var onEffectiveAppearanceChanged: (() -> Void)?
  var onLayoutDidSync: (() -> Void)?

  private var lastSyncedContentSize: NSSize = .zero
  private var lastSyncedWrapsLines: Bool?

  override func layout() {
    super.layout()
    syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else { return }
    let resolvedBg = CodeEditorTextViewFactory.resolveNSColor(
      SubStorePalette.nsCodeBlock,
      for: effectiveAppearance
    )
    backgroundColor = resolvedBg
    contentView.drawsBackground = true
    contentView.backgroundColor = resolvedBg
    onEffectiveAppearanceChanged?()
    syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines, force: true)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    let resolvedBg = CodeEditorTextViewFactory.resolveNSColor(
      SubStorePalette.nsCodeBlock,
      for: effectiveAppearance
    )
    backgroundColor = resolvedBg
    contentView.drawsBackground = true
    contentView.backgroundColor = resolvedBg
    onEffectiveAppearanceChanged?()
    editorTextView?.needsDisplay = true
  }

  /// 同步 `NSTextView` 尺寸与 `NSTextContainer` 排版宽度（自动换行 vs 横向滚动）。
  func syncTextViewLayoutIfNeeded(wrapsLines: Bool, force: Bool = false) {
    self.wrapsLines = wrapsLines
    guard let textView = editorTextView ?? (documentView as? NSTextView) else { return }

    let measuredWidth = contentSize.width > 1 ? contentSize.width : bounds.width
    let measuredHeight = contentSize.height > 1 ? contentSize.height : bounds.height
    let contentWidth = max(measuredWidth, 120)
    let contentHeight = max(measuredHeight, 120)
    let targetSize = NSSize(width: contentWidth, height: contentHeight)

    let needsUpdate =
      force
      || lastSyncedWrapsLines != wrapsLines
      || abs(lastSyncedContentSize.width - targetSize.width) > 0.5
      || abs(lastSyncedContentSize.height - targetSize.height) > 0.5
      || textView.frame.origin != .zero
      || textView.frame.size.width < 100
      || (wrapsLines && (textView.textContainer?.containerSize.width ?? 0) < 100)

    guard needsUpdate else { return }
    lastSyncedWrapsLines = wrapsLines
    lastSyncedContentSize = targetSize

    hasHorizontalScroller = !wrapsLines

    let insetWidth = textView.textContainerInset.width * 2
    let insetHeight = textView.textContainerInset.height * 2

    if wrapsLines {
      textView.isHorizontallyResizable = false
      textView.autoresizingMask = [.width]
      textView.minSize = NSSize(width: contentWidth, height: contentHeight)
      textView.maxSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)

      let containerWidth = max(contentWidth - insetWidth, 100)
      if let textContainer = textView.textContainer {
        textContainer.widthTracksTextView = true
        textContainer.containerSize = NSSize(
          width: containerWidth,
          height: CGFloat.greatestFiniteMagnitude
        )
      }

      var updatedFrame = textView.frame
      updatedFrame.origin = .zero
      updatedFrame.size.width = contentWidth
      if updatedFrame.size.height < contentHeight {
        updatedFrame.size.height = contentHeight
      }
      textView.frame = updatedFrame

      if abs(contentView.bounds.origin.x) > 0.5 {
        contentView.scroll(to: NSPoint(x: 0, y: max(0, contentView.bounds.origin.y)))
        reflectScrolledClipView(contentView)
      }
    } else {
      textView.isHorizontallyResizable = true
      textView.autoresizingMask = []
      textView.minSize = NSSize(width: contentWidth, height: contentHeight)
      textView.maxSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude,
        height: CGFloat.greatestFiniteMagnitude
      )

      if let textContainer = textView.textContainer {
        textContainer.widthTracksTextView = false
        textContainer.containerSize = NSSize(
          width: CGFloat.greatestFiniteMagnitude,
          height: CGFloat.greatestFiniteMagnitude
        )
      }

      var updatedFrame = textView.frame
      updatedFrame.origin = .zero
      if updatedFrame.size.width < contentWidth {
        updatedFrame.size.width = contentWidth
      }
      if updatedFrame.size.height < contentHeight {
        updatedFrame.size.height = contentHeight
      }
      textView.frame = updatedFrame
    }

    if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
      layoutManager.ensureLayout(for: textContainer)
      let usedHeight = layoutManager.usedRect(for: textContainer).height + insetHeight
      let targetHeight = max(contentHeight, usedHeight)
      if abs(textView.frame.size.height - targetHeight) > 0.5 {
        textView.frame.size.height = targetHeight
      }
    }

    textView.needsDisplay = true
    onLayoutDidSync?()
  }
}

// MARK: - NSViewRepresentable：CodeEditorContainerView（独立行号槽 + 纯净 NSScrollView/NSTextView）

struct MacCodeEditorRepresentable: NSViewRepresentable {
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

  func makeNSView(context: Context) -> CodeEditorContainerView {
    let container = CodeEditorTextViewFactory.makeEditorContainerView(
      frame: CodeEditorTextViewFactory.defaultInitialFrame,
      wrapsLines: wrapsLines
    )
    let scrollView = container.scrollView
    let textView = container.textView

    textView.delegate = context.coordinator
    textView.setAccessibilityIdentifier(accessibilityIdentifier)

    context.coordinator.containerView = container
    context.coordinator.scrollView = scrollView
    context.coordinator.textView = textView

    let coordinator = context.coordinator
    container.onEffectiveAppearanceChanged = { [weak coordinator] in
      coordinator?.handleEffectiveAppearanceChanged()
    }

    coordinator.applyWrapping(wrapsLines, force: true)
    coordinator.applyInitialContent(
      text: text,
      language: language,
      matches: searchMatches,
      activeIndex: activeMatchIndex
    )
    container.layoutSubviewsExplicitly(forceSync: true)
    return container
  }

  func updateNSView(_ container: CodeEditorContainerView, context: Context) {
    let coordinator = context.coordinator
    coordinator.parent = self
    let scrollView = container.scrollView
    let textView = container.textView

    textView.setAccessibilityIdentifier(accessibilityIdentifier)
    coordinator.applyWrapping(wrapsLines)
    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines)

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
      scrollView.syncTextViewLayoutIfNeeded(wrapsLines: wrapsLines, force: true)
      let nsLength = (text as NSString).length
      let clampedLocation = min(savedRange.location, nsLength)
      let clampedLength = min(savedRange.length, nsLength - clampedLocation)
      textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
      scrollView.contentView.scroll(to: savedOrigin)
      scrollView.reflectScrolledClipView(scrollView.contentView)
      coordinator.refreshGutter()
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
        coordinator.refreshGutter()
      }
    }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: MacCodeEditorRepresentable
    weak var containerView: CodeEditorContainerView?
    weak var scrollView: CodeEditorScrollView?
    weak var textView: NSTextView?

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

    func applyWrapping(_ wraps: Bool, force: Bool = false) {
      guard let scrollView else { return }
      if !force, lastWrapsLines == wraps {
        scrollView.syncTextViewLayoutIfNeeded(wrapsLines: wraps)
        return
      }
      lastWrapsLines = wraps
      scrollView.syncTextViewLayoutIfNeeded(wrapsLines: wraps, force: true)
      refreshGutter()
    }

    func handleEffectiveAppearanceChanged() {
      guard let textView else { return }
      let appearance =
        containerView?.effectiveAppearance
        ?? scrollView?.effectiveAppearance
        ?? textView.effectiveAppearance
      let resolvedBg = CodeEditorTextViewFactory.resolveNSColor(
        SubStorePalette.nsCodeBlock,
        for: appearance
      )
      scrollView?.backgroundColor = resolvedBg
      scrollView?.contentView.backgroundColor = resolvedBg
      applyHighlightImmediately(
        language: lastLanguage ?? parent.language,
        matches: lastMatches,
        activeIndex: lastActiveMatchIndex
      )
      textView.needsDisplay = true
      refreshGutter()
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
      refreshGutter()
    }

    func textDidChange(_ notification: Notification) {
      guard !isProgrammaticUpdate, let textView else { return }
      // 保护中文 / IME 组合态输入：组合态中绝不打断 markedText 或重写属性
      if textView.hasMarkedText() {
        refreshGutter()
        return
      }
      let latest = textView.string
      if lastKnownText != latest {
        lastKnownText = latest
        if parent.text != latest {
          parent.text = latest
        }
      }
      refreshGutter()
      scheduleDebouncedHighlight()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      refreshGutter()
    }

    func refreshGutter() {
      containerView?.refreshGutter()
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

      let savedRange = textView.selectedRange()
      let totalLength = textStorage.length
      let appearance =
        containerView?.effectiveAppearance
        ?? scrollView?.effectiveAppearance
        ?? textView.effectiveAppearance
      let resolvedBg = CodeEditorTextViewFactory.resolveNSColor(
        SubStorePalette.nsCodeBlock,
        for: appearance
      )
      scrollView?.backgroundColor = resolvedBg
      scrollView?.contentView.backgroundColor = resolvedBg

      // 直接原地更新 textStorage 视觉属性：完整保留 NSUndoManager 撤销栈且不跳光标
      isProgrammaticUpdate = true
      CodeEditorTextViewFactory.applyResolvedSyntaxHighlight(
        to: textView,
        language: language,
        appearance: appearance,
        matches: matches,
        activeMatchIndex: activeIndex
      )
      isProgrammaticUpdate = false

      let clampedLocation = min(savedRange.location, totalLength)
      let clampedLength = min(savedRange.length, totalLength - clampedLocation)
      textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
      refreshGutter()
    }
  }
}

// MARK: - 独立原生行号槽（无 NSRulerView，100% 兼容 macOS 15–26 SwiftUI NSHostingView）

@MainActor
final class CodeLineNumberGutterView: NSView {
  static let defaultWidth: CGFloat = 44

  private weak var scrollView: NSScrollView?
  private weak var textView: NSTextView?
  private let lineNumberFont = SubStoreTypography.monoNSFont(11)

  override var isFlipped: Bool { true }

  init(scrollView: NSScrollView, textView: NSTextView) {
    self.scrollView = scrollView
    self.textView = textView
    super.init(
      frame: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: scrollView.bounds.height))
    scrollView.contentView.postsBoundsChangedNotifications = true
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
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleViewportChange),
      name: NSText.didChangeNotification,
      object: textView
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func recommendedWidth() -> CGFloat {
    guard let text = textView?.string, !text.isEmpty else {
      return Self.defaultWidth
    }
    var lineCount = 1
    for byte in text.utf8 where byte == 0x0A {
      lineCount += 1
    }
    let digits = max(2, String(lineCount).count)
    return max(Self.defaultWidth, CGFloat(digits) * 7.5 + 22)
  }

  @objc
  private func handleViewportChange() {
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let appearance = effectiveAppearance
    CodeEditorTextViewFactory.resolveNSColor(SubStorePalette.nsCodeBlock, for: appearance).setFill()
    dirtyRect.fill()

    // 右侧 0.5pt 发丝分割线
    CodeEditorTextViewFactory.resolveNSColor(SubStorePalette.nsLine, for: appearance).setFill()
    NSRect(x: bounds.maxX - 0.5, y: dirtyRect.minY, width: 0.5, height: dirtyRect.height).fill()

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

    let lineNumberColor = CodeEditorTextViewFactory.resolveNSColor(
      SubStoreCodeColors.lineNumberNSColor,
      for: appearance
    )
    let attributes: [NSAttributedString.Key: Any] = [
      .font: lineNumberFont,
      .foregroundColor: lineNumberColor,
    ]

    if nsString.length == 0 {
      drawLineNumber(1, atY: insetTop - visibleRect.minY, attributes: attributes)
      return
    }

    let containerVisibleRect = NSRect(
      x: 0,
      y: max(0, visibleRect.minY - insetTop),
      width: max(textContainer.containerSize.width, 1),
      height: visibleRect.height + insetTop * 2
    )
    let visibleGlyphRange = layoutManager.glyphRange(
      forBoundingRect: containerVisibleRect,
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

    let maxChar = NSMaxRange(visibleCharRange)
    var charIndex = visibleCharRange.location

    while charIndex <= maxChar, charIndex < nsString.length {
      let lineRange = nsString.lineRange(for: NSRange(location: charIndex, length: 0))
      let glyphRange = layoutManager.glyphRange(
        forCharacterRange: lineRange,
        actualCharacterRange: nil
      )
      if glyphRange.location != NSNotFound, glyphRange.location < layoutManager.numberOfGlyphs {
        var lineRect = layoutManager.lineFragmentRect(
          forGlyphAt: glyphRange.location,
          effectiveRange: nil
        )
        lineRect.origin.y += insetTop - visibleRect.minY
        if lineRect.maxY >= dirtyRect.minY - 20 && lineRect.minY <= dirtyRect.maxY + 20 {
          drawLineNumber(lineNumber, atY: lineRect.minY, attributes: attributes)
        }
      }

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
    let point = NSPoint(x: bounds.width - size.width - 9, y: y + 1.5)
    label.draw(at: point, withAttributes: attributes)
  }
}
