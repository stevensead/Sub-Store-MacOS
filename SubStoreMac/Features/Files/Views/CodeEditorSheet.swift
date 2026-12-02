import SwiftUI

/// macOS 宽屏桌面代码编辑器 Sheet（支持绑定草稿与直连保存双模式）：
/// - 嵌入 AppKit `SubStoreCodeEditorView`（同步行号标尺、语法高亮、`Cmd+F` 查找替换栏、撤销栈）；
/// - 顶部独立桌面工具栏：语言切换（YAML / JSON / JavaScript / Plain）、一键格式化（`SubStoreCodeFormatter`）、复制全文、取消与保存应用（`Cmd+S`）。
struct CodeEditorSheet: View {
  @Environment(\.dismiss) private var dismiss

  let title: String
  @Binding private var externalLanguage: EditorLanguage
  @Binding private var externalContent: String
  private let onCommitAsync: (@MainActor (String, EditorLanguage) async -> Bool)?

  @State private var draftContent: String
  @State private var baselineContent: String
  @State private var resolvedLanguage: SubStoreCodeLanguage
  @State private var baselineLanguage: SubStoreCodeLanguage
  @State private var statusBanner: (text: String, tone: SubStoreTone)?
  @State private var isSaving = false
  @State private var showsDiscardConfirmation = false

  /// 绑定草稿模式（供 `FileEditorView` 内嵌呼出，点击「保存应用」回写绑定值）。
  init(
    title: String,
    language: Binding<EditorLanguage>,
    content: Binding<String>
  ) {
    self.title = title
    _externalLanguage = language
    _externalContent = content
    self.onCommitAsync = nil
    let initialLang = SubStoreCodeLanguage(
      editorLanguage: language.wrappedValue,
      content: content.wrappedValue,
      filenameHint: title
    )
    _draftContent = State(initialValue: content.wrappedValue)
    _baselineContent = State(initialValue: content.wrappedValue)
    _resolvedLanguage = State(initialValue: initialLang)
    _baselineLanguage = State(initialValue: initialLang)
  }

  /// 直连文件保存模式（供 `FileListView` 右键「代码编辑…」直接编辑并保存至后端）。
  init(
    title: String,
    initialLanguage: EditorLanguage,
    initialContent: String,
    onSave: @MainActor @escaping (String, EditorLanguage) async -> Bool
  ) {
    self.title = title
    _externalLanguage = .constant(initialLanguage)
    _externalContent = .constant(initialContent)
    self.onCommitAsync = onSave
    let initialLang = SubStoreCodeLanguage(
      editorLanguage: initialLanguage,
      content: initialContent,
      filenameHint: title
    )
    _draftContent = State(initialValue: initialContent)
    _baselineContent = State(initialValue: initialContent)
    _resolvedLanguage = State(initialValue: initialLang)
    _baselineLanguage = State(initialValue: initialLang)
  }

  private var hasUnsavedChanges: Bool {
    draftContent != baselineContent || resolvedLanguage != baselineLanguage
  }

  private var metricsText: String {
    let stats = SubStoreSyntaxHighlighter.metrics(for: draftContent)
    let bytes = ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
    return "\(resolvedLanguage.title) · \(stats.lines) 行 · \(bytes)"
  }

  private static let toolbarLanguages: [SubStoreCodeLanguage] = [
    .yaml, .json, .javascript, .plainText,
  ]

  var body: some View {
    VStack(spacing: 0) {
      topToolbar

      Divider()
        .overlay(SubStorePalette.line)

      if let statusBanner {
        SubStoreBanner(
          tone: statusBanner.tone,
          systemImage: statusBanner.tone == .bad
            ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
        ) {
          HStack {
            Text(verbatim: statusBanner.text)
            Spacer()
            Button {
              self.statusBanner = nil
            } label: {
              Image(systemName: "xmark")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(SubStorePalette.desk)
      }

      SubStoreCodeEditorView(
        title: title,
        text: $draftContent,
        language: $resolvedLanguage,
        embedded: true,
        allowsLanguageSwitching: true,
        allowsFileImport: true,
        allowsFormatting: true,
        editorAccessibilityIdentifier: "全屏代码编辑器"
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 920, idealWidth: 980, minHeight: 680, idealHeight: 720)
    .background(SubStorePalette.desk)
    .tint(SubStorePalette.control)
    .interactiveDismissDisabled(hasUnsavedChanges || isSaving)
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: "放弃未保存的代码修改",
        headingIcon: "exclamationmark.triangle.fill",
        reason: "代码内容已有修改尚未应用，放弃后将丢失这些改动。",
        confirmTitle: "放弃更改",
        cancelTitle: "继续编辑"
      ) {
        dismiss()
      }
    }
  }

  private var topToolbar: some View {
    HStack(spacing: 10) {
      SubStoreTile(
        systemImage: "chevron.left.forwardslash.chevron.right",
        tone: .blue,
        size: .small
      )

      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          if hasUnsavedChanges {
            StatusPill("已修改", tone: .attention)
          }
        }
        Text(verbatim: metricsText)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 10)

      Picker("语言", selection: $resolvedLanguage) {
        ForEach(Self.toolbarLanguages) { lang in
          Text(verbatim: lang.shortTitle).tag(lang)
        }
        if resolvedLanguage == .typescript {
          Text("TS").tag(SubStoreCodeLanguage.typescript)
        }
      }
      .pickerStyle(.segmented)
      .frame(width: 240)
      .accessibilityIdentifier("代码编辑器语言分段")

      Button {
        formatContent()
      } label: {
        Label("格式化", systemImage: "text.alignleft")
      }
      .buttonStyle(.secondary(.small))
      .help("使用 SubStoreCodeFormatter 一键格式化代码")
      .accessibilityIdentifier("代码一键格式化")

      Button {
        ClipboardService.copy(draftContent)
        statusBanner = ("已复制代码全文", .ok)
      } label: {
        Label("复制", systemImage: "doc.on.doc")
      }
      .buttonStyle(.quiet(.small))
      .accessibilityIdentifier("代码复制全文")

      Divider()
        .frame(height: 18)

      Button("取消") {
        requestDismiss()
      }
      .buttonStyle(.secondary(.small))
      .keyboardShortcut(.cancelAction)
      .disabled(isSaving)

      Button {
        commitAndDismiss()
      } label: {
        if isSaving {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("保存应用", systemImage: "checkmark")
        }
      }
      .buttonStyle(.primary(.small))
      .keyboardShortcut("s", modifiers: .command)
      .disabled(isSaving)
      .accessibilityIdentifier("保存代码编辑器")
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(SubStorePalette.card)
  }

  private func formatContent() {
    do {
      let result = try SubStoreCodeFormatter.format(draftContent, language: resolvedLanguage)
      draftContent = result.formatted
      statusBanner = (result.message, .ok)
    } catch {
      statusBanner = (error.localizedDescription, .bad)
    }
  }

  private func requestDismiss() {
    if hasUnsavedChanges {
      showsDiscardConfirmation = true
    } else {
      dismiss()
    }
  }

  private func commitAndDismiss() {
    if let onCommitAsync {
      isSaving = true
      Task {
        let ok = await onCommitAsync(draftContent, resolvedLanguage.editorLanguage)
        isSaving = false
        if ok {
          dismiss()
        } else {
          statusBanner = ("保存失败，请检查后端连接或文件状态", .bad)
        }
      }
    } else {
      externalContent = draftContent
      externalLanguage = resolvedLanguage.editorLanguage
      dismiss()
    }
  }
}
