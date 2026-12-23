import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// macOS 宽屏文件只读代码高亮预览 Sheet：
/// - 支持「处理后内容 / 原始内容」切换（对齐 `FilePreviewContract`）；
/// - 使用 `SubStoreCodeView` 语法高亮展示、搜索过滤、语言切换并持久化、自动换行/横向滚动切换；
/// - 支持复制原文、复制原始下载链接（`/api/file/:name`）、导出到本地文件及刷新重载。
struct FilePreviewView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications

  let fileName: String?
  let downloadURL: URL?
  let onRefresh: (@MainActor () async throws -> FilePreviewResult)?
  let onLanguageChange: (@MainActor (EditorLanguage) async -> Bool)?

  @State private var result: FilePreviewResult
  @State private var selectedLanguage: EditorLanguage
  @State private var side = FilePreviewSide.processed
  @State private var searchText = ""
  @State private var wrapsLines = true
  @State private var isRefreshing = false
  @State private var failureDetail: String?

  init(
    fileName: String? = nil,
    downloadURL: URL? = nil,
    result: FilePreviewResult,
    language: EditorLanguage,
    onRefresh: (@MainActor () async throws -> FilePreviewResult)? = nil,
    onLanguageChange: (@MainActor (EditorLanguage) async -> Bool)? = nil
  ) {
    self.fileName = fileName
    self.downloadURL = downloadURL
    _result = State(initialValue: result)
    _selectedLanguage = State(initialValue: language)
    self.onRefresh = onRefresh
    self.onLanguageChange = onLanguageChange
  }

  private var codeLanguage: SubStoreCodeLanguage {
    SubStoreCodeLanguage(
      editorLanguage: selectedLanguage,
      content: displayedContent,
      filenameHint: fileName
    )
  }

  private var displayedContent: String {
    FilePreviewContract.content(result, side: side)
  }

  private var filteredContent: String {
    FilePreviewContract.filteredContent(displayedContent, query: searchText)
  }

  private var metricsSummary: String {
    let stats = SubStoreSyntaxHighlighter.metrics(for: displayedContent)
    let bytes = ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
    return L10n.tr("%@ · %lld 行 · %@", codeLanguage.title, stats.lines, bytes)
  }

  var body: some View {
    VStack(spacing: 0) {
      topHeaderBar

      Divider()
        .overlay(SubStorePalette.line)

      filterControlBar

      Divider()
        .overlay(SubStorePalette.line)

      if let failureDetail {
        ScrollView {
          EmptyStateCard(
            systemImage: "exclamationmark.triangle.fill",
            title: L10n.tr("预览返回失败"),
            message: "\(failureDetail)",
            tone: .bad,
            actionTitle: onRefresh != nil ? L10n.tr("重新拉取预览") : nil,
            actionSystemImage: "arrow.clockwise"
          ) {
            Task { await refresh() }
          }
          .frame(maxWidth: 440)
          .padding(32)
          .frame(maxWidth: .infinity)
        }
        .background(SubStorePalette.desk)
      } else {
        SubStoreCodeView(
          text: filteredContent,
          language: codeLanguage,
          searchQuery: searchText,
          wrapsLines: wrapsLines,
          contentAccessibilityIdentifier: "文件预览内容"
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .frame(minWidth: 880, idealWidth: 960, minHeight: 640, idealHeight: 700)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 18)
    }
  }

  // MARK: - 顶栏与筛选控制栏

  private var topHeaderBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(systemImage: "doc.text.magnifyingglass", tone: .blue, size: .small)

      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: L10n.tr("%@ · 预览", fileName ?? L10n.tr("文件")))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: metricsSummary)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 8)

      Button {
        ClipboardService.copy(displayedContent)
        notifications.show(
          title: L10n.tr("已复制预览全文"),
          kind: .success,
          channel: "files.preview.copy"
        )
      } label: {
        Label(L10n.tr("复制原文"), systemImage: "doc.on.doc")
      }
      .buttonStyle(.secondary(.small))
      .disabled(failureDetail != nil)
      .accessibilityIdentifier("复制文件预览原文")

      if let downloadURL {
        Button {
          ClipboardService.copy(downloadURL.absoluteString)
          notifications.show(
            title: L10n.tr("已复制原始下载链接"),
            kind: .success,
            channel: "files.preview.link"
          )
        } label: {
          Label(L10n.tr("复制下载链接"), systemImage: "link")
        }
        .buttonStyle(.secondary(.small))
        .accessibilityIdentifier("复制文件原始下载链接")
      }

      Button {
        saveToDisk()
      } label: {
        Label(L10n.tr("另存为…"), systemImage: "square.and.arrow.down")
      }
      .buttonStyle(.quiet(.small))
      .disabled(failureDetail != nil)

      if onRefresh != nil {
        Button {
          Task { await refresh() }
        } label: {
          if isRefreshing {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("刷新"), systemImage: "arrow.clockwise")
          }
        }
        .buttonStyle(.quiet(.small))
        .disabled(isRefreshing)
        .keyboardShortcut("r", modifiers: .command)
        .accessibilityIdentifier("刷新文件预览")
      }

      Button(L10n.tr("完成")) {
        dismiss()
      }
      .buttonStyle(.secondary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  private var filterControlBar: some View {
    HStack(spacing: 10) {
      SubStoreSegmented(
        selection: $side,
        options: FilePreviewSide.allCases,
        small: true
      ) { item in
        Text(verbatim: item.title)
      }
      .frame(width: 240)
      .accessibilityIdentifier("文件预览侧")

      SubStoreSearchField(L10n.tr("按行过滤或高亮关键词"), text: $searchText, desk: true)
        .frame(maxWidth: 340)
        .accessibilityIdentifier("文件预览搜索")

      Spacer(minLength: 8)

      Menu {
        ForEach(EditorLanguage.allCases) { language in
          Button {
            changeLanguage(to: language)
          } label: {
            if language == selectedLanguage {
              Label(language.title, systemImage: "checkmark")
            } else {
              Text(language.title)
            }
          }
        }
      } label: {
        HStack(spacing: 5) {
          Text(
            verbatim: selectedLanguage == .auto
              ? L10n.tr("语言：自动")
              : L10n.tr("语言：%@", selectedLanguage.title)
          )
          .font(SubStoreTypography.pill)
          Image(systemName: "chevron.up.chevron.down")
            .font(SubStoreTypography.icon(10, .semibold))
        }
        .foregroundStyle(SubStorePalette.ink2)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
          SubStorePalette.subtle,
          in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .accessibilityIdentifier("文件预览语言选择")

      Button {
        wrapsLines.toggle()
      } label: {
        Label(
          wrapsLines ? L10n.tr("自动换行") : L10n.tr("横向滚动"),
          systemImage: wrapsLines ? "text.word.spacing" : "arrow.left.and.right.text.vertical"
        )
      }
      .buttonStyle(.quiet(.small))
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 9)
    .background(SubStorePalette.desk)
  }

  // MARK: - 交互逻辑

  private func changeLanguage(to language: EditorLanguage) {
    guard language != selectedLanguage else { return }
    selectedLanguage = language
    guard let onLanguageChange else { return }
    Task {
      let persisted = await onLanguageChange(language)
      notifications.show(
        title: persisted
          ? L10n.tr("已切换为 %@ 并保存偏好", language.title)
          : L10n.tr("已临时切换高亮为 %@", language.title),
        kind: persisted ? .success : .information,
        channel: "files.preview.language"
      )
    }
  }

  private func refresh() async {
    guard let onRefresh else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    do {
      result = try await onRefresh()
      failureDetail = nil
      notifications.show(
        title: L10n.tr("预览内容已刷新"),
        kind: .success,
        channel: "files.preview.refresh"
      )
    } catch NetworkError.canceled {
      return
    } catch is CancellationError {
      return
    } catch {
      failureDetail = error.localizedDescription
    }
  }

  private func saveToDisk() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = fileName ?? "preview.txt"
    panel.allowedContentTypes = [.plainText, .yaml, .json]
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try Data(displayedContent.utf8).write(to: destination, options: .atomic)
      notifications.show(
        title: L10n.tr("已保存至 %@", destination.lastPathComponent),
        kind: .success,
        channel: "files.preview.save"
      )
    } catch {
      notifications.show(
        title: L10n.tr("保存失败：%@", error.localizedDescription),
        kind: .error,
        channel: "files.preview.save"
      )
    }
  }
}
