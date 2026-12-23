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
  @State private var wrapsLines = true
  @State private var showsFindBar = false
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
    return L10n.tr("%@ · %lld 行 · %@", resolvedLanguage.title, stats.lines, bytes)
  }

  private static let toolbarLanguages: [SubStoreCodeLanguage] = [
    .yaml, .json, .ini, .javascript, .plainText,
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
        showsToolbar: false,
        allowsLanguageSwitching: true,
        allowsFileImport: true,
        allowsFormatting: true,
        externalWrapsLines: $wrapsLines,
        externalShowsFindBar: $showsFindBar,
        editorAccessibilityIdentifier: "全屏代码编辑器"
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 920, idealWidth: 980, minHeight: 680, idealHeight: 720)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .interactiveDismissDisabled(hasUnsavedChanges || isSaving)
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("放弃未保存的代码修改"),
        headingIcon: "exclamationmark.triangle.fill",
        reason: L10n.tr("代码内容已有修改尚未应用，放弃后将丢失这些改动。"),
        confirmTitle: L10n.tr("放弃更改"),
        cancelTitle: L10n.tr("继续编辑")
      ) {
        dismiss()
      }
    }
  }

  private var languageOptions: [SubStoreCodeLanguage] {
    var items = Self.toolbarLanguages
    if resolvedLanguage == .typescript && !items.contains(.typescript) {
      items.append(.typescript)
    }
    return items
  }

  private var topToolbar: some View {
    HStack(spacing: 10) {
      SubStoreTile(
        systemImage: "chevron.left.forwardslash.chevron.right",
        tone: .blue,
        size: .small
      )

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
          if hasUnsavedChanges {
            StatusPill(L10n.tr("已修改"), tone: .attention)
              .fixedSize()
          }
        }
        Text(verbatim: metricsText)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
          .truncationMode(.tail)
      }
      .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 8) {
        SubStoreMenuSelect(
          selection: $resolvedLanguage,
          options: languageOptions,
          minWidth: 108,
          label: \.title
        )
        .accessibilityLabel(L10n.tr("代码语言"))
        .accessibilityIdentifier("代码编辑器语言分段")

        Button {
          formatContent()
        } label: {
          Label(L10n.tr("格式化"), systemImage: "text.alignleft")
        }
        .buttonStyle(.secondary(.small))
        .fixedSize()
        .keyboardShortcut("f", modifiers: [.shift, .option])
        .help(L10n.tr("一键格式化代码 (⇧⌥F)"))
        .accessibilityIdentifier("代码一键格式化")

        Button {
          showsFindBar.toggle()
        } label: {
          Label(L10n.tr("查找"), systemImage: "magnifyingglass")
            .foregroundStyle(showsFindBar ? SubStorePalette.control : SubStorePalette.ink2)
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()
        .keyboardShortcut("f", modifiers: .command)
        .help(L10n.tr("查找与替换 (⌘F)"))
        .accessibilityIdentifier("切换查找替换")

        Button {
          wrapsLines.toggle()
        } label: {
          Image(
            systemName: wrapsLines ? "text.word.spacing" : "arrow.left.and.right.text.vertical"
          )
          .foregroundStyle(wrapsLines ? SubStorePalette.control : SubStorePalette.ink2)
          .frame(width: 16)
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()
        .help(
          wrapsLines
            ? L10n.tr("当前已开启自动换行，点击切换为横向滚动")
            : L10n.tr("当前为横向滚动，点击切换为自动换行")
        )
        .accessibilityLabel(wrapsLines ? L10n.tr("切换为横向滚动") : L10n.tr("切换为自动换行"))
        .accessibilityIdentifier("切换自动换行")

        Button {
          ClipboardService.copy(draftContent)
          statusBanner = (L10n.tr("已复制代码全文"), .ok)
        } label: {
          Label(L10n.tr("复制"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()
        .help(L10n.tr("复制全文到剪贴板"))
        .accessibilityIdentifier("代码复制全文")

        Divider()
          .frame(height: 18)

        Button(L10n.tr("取消")) {
          requestDismiss()
        }
        .buttonStyle(.secondary(.small))
        .fixedSize()
        .keyboardShortcut(.cancelAction)
        .disabled(isSaving)

        Button {
          commitAndDismiss()
        } label: {
          if isSaving {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存应用"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.small))
        .fixedSize()
        .keyboardShortcut("s", modifiers: .command)
        .disabled(isSaving)
        .accessibilityIdentifier("保存代码编辑器")
      }
      .fixedSize()
      .layoutPriority(1)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(SubStorePalette.card)
    .fixedSize(horizontal: false, vertical: true)
    .zIndex(2)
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
          statusBanner = (L10n.tr("保存失败，请检查后端连接或文件状态"), .bad)
        }
      }
    } else {
      externalContent = draftContent
      externalLanguage = resolvedLanguage.editorLanguage
      dismiss()
    }
  }
}
