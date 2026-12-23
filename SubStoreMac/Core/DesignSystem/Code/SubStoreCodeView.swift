import SwiftUI

/// 高性能只读代码阅读器（基于 `LazyVStack` 按行懒渲染机制）。
/// 支持动态宽度等宽行号、自动换行/横向滚动切换、搜索高亮定位与 150KB / 4000 行大文件保护。
struct SubStoreCodeView: View {
  let text: String
  let language: SubStoreCodeLanguage
  var searchQuery: String = ""
  var caseSensitive: Bool = false
  /// 1-based 高亮聚焦行（搜索跳转时滚动至该行）。
  var focusedLine: Int?
  var wrapsLines: Bool = true
  var showsLineNumbers: Bool = true
  var maxLines: Int?
  var contentAccessibilityIdentifier: String?

  @State private var viewportWidth: CGFloat = 0

  /// 横向滚动模式下中小文件使用 `VStack` 精确测量最大行宽，大文件保留 `LazyVStack` 懒渲染。
  private static let eagerHorizontalLineLimit = 500

  private var allLines: [String] {
    if text.isEmpty { return [""] }
    return text.replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)
  }

  private var visibleLines: [String] {
    guard let maxLines, maxLines > 0 else { return allLines }
    return Array(allLines.prefix(maxLines))
  }

  private var isLargeFileProtected: Bool {
    SubStoreSyntaxHighlighter.requiresLargeFileProtection(text)
  }

  /// 动态行号槽宽度（按 `digitCount * 11 * 0.65 + 14` 计算，最小 34pt）。
  private var lineNumberWidth: CGFloat {
    let digits = max(2, String(allLines.count).count)
    return max(34, CGFloat(digits) * 11 * 0.65 + 14)
  }

  var body: some View {
    let lines = visibleLines
    let protected = isLargeFileProtected

    ScrollViewReader { proxy in
      VStack(spacing: 0) {
        if protected && maxLines == nil {
          largeFileNoticeBanner
        }

        Group {
          if wrapsLines {
            ScrollView(.vertical) {
              LazyVStack(alignment: .leading, spacing: 0) {
                codeRows(lines: lines, allowHighlight: !protected)
              }
              .padding(.vertical, 8)
              .frame(maxWidth: .infinity, alignment: .leading)
              .accessibilityIdentifier(contentAccessibilityIdentifier ?? "")
            }
            .defaultScrollAnchor(.topLeading)
          } else {
            ScrollView([.vertical, .horizontal]) {
              Group {
                if lines.count <= Self.eagerHorizontalLineLimit {
                  VStack(alignment: .leading, spacing: 0) {
                    codeRows(lines: lines, allowHighlight: !protected)
                  }
                } else {
                  LazyVStack(alignment: .leading, spacing: 0) {
                    codeRows(lines: lines, allowHighlight: !protected)
                  }
                }
              }
              .padding(.vertical, 8)
              .frame(
                minWidth: viewportWidth > 0 ? viewportWidth : nil,
                alignment: .leading
              )
              .accessibilityIdentifier(contentAccessibilityIdentifier ?? "")
            }
            .defaultScrollAnchor(.topLeading)
          }
        }
        .background(SubStorePalette.codeBlock)
        .overlay {
          Rectangle()
            .strokeBorder(SubStorePalette.codeBlockRing, lineWidth: SubStoreMetrics.Size.hairline)
            .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
          proxy.size.width
        } action: { _, width in
          if width > 0, abs(viewportWidth - width) > 0.5 {
            viewportWidth = width
          }
        }
      }
      .onChange(of: focusedLine) { _, target in
        guard let target else { return }
        withAnimation(.easeOut(duration: 0.2)) {
          proxy.scrollTo(target, anchor: .center)
        }
      }
    }
  }

  private var largeFileNoticeBanner: some View {
    HStack(spacing: 6) {
      Image(systemName: "bolt.shield")
        .font(SubStoreTypography.icon(12, .medium))
      Text(L10n.tr("大文件保护模式：已切换轻量渲染以保持流畅滚动"))
        .font(SubStoreTypography.pill)
      Spacer(minLength: 0)
    }
    .foregroundStyle(SubStorePalette.warning)
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(SubStorePalette.warningTint)
  }

  @ViewBuilder
  private func codeRows(lines: [String], allowHighlight: Bool) -> some View {
    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
      codeRow(
        number: index + 1,
        line: line,
        allowHighlight: allowHighlight
      )
      .id(index + 1)
    }
  }

  private func codeRow(
    number: Int,
    line: String,
    allowHighlight: Bool
  ) -> some View {
    let isFocused = focusedLine == number
    let attributed = SubStoreSyntaxHighlighter.attributedLine(
      line,
      language: language,
      searchQuery: searchQuery,
      caseSensitive: caseSensitive,
      allowHighlighting: allowHighlight
    )

    return HStack(alignment: .firstTextBaseline, spacing: 0) {
      if showsLineNumbers {
        Text(verbatim: "\(number)")
          .font(SubStoreTypography.lineNumber)
          .monospacedDigit()
          .foregroundStyle(isFocused ? SubStorePalette.control : SubStoreCodeColors.comment)
          .fontWeight(isFocused ? .semibold : .regular)
          .frame(width: lineNumberWidth, alignment: .trailing)
          .accessibilityHidden(true)
      }

      Text(attributed)
        .font(SubStoreTypography.code)
        .textSelection(.enabled)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .fixedSize(horizontal: !wrapsLines, vertical: true)
        .frame(maxWidth: wrapsLines ? .infinity : nil, alignment: .leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 2)
    .background {
      if isFocused {
        SubStorePalette.controlTint
      }
    }
  }
}

/// 表单内嵌的 6 行语法高亮代码预览卡（供脚本处理器、本地订阅源码等点击进入全屏编辑器）。
struct SubStoreCodePreviewCard: View {
  let content: String
  let language: SubStoreCodeLanguage
  var placeholder: String = L10n.tr("点击进入全屏代码编辑器")
  var previewLines: Int = 6
  var onOpenEditor: () -> Void

  private var stats: (lines: Int, bytes: Int) {
    SubStoreSyntaxHighlighter.metrics(for: content)
  }

  private var byteText: String {
    ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    Button(action: onOpenEditor) {
      VStack(alignment: .leading, spacing: 0) {
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          HStack(spacing: 8) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
              .font(SubStoreTypography.icon(15, .medium))
              .foregroundStyle(SubStorePalette.ink3)
            Text(verbatim: placeholder)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
            Spacer()
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 18)
          .background(SubStorePalette.codeBlock)
        } else {
          let lines = content.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(previewLines)
            .map(String.init)
          VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: "\(index + 1)")
                  .font(SubStoreTypography.lineNumber)
                  .monospacedDigit()
                  .foregroundStyle(SubStorePalette.faint)
                  .frame(width: 22, alignment: .trailing)
                  .accessibilityHidden(true)
                Text(
                  SubStoreSyntaxHighlighter.attributedLine(
                    line,
                    language: language,
                    allowHighlighting: !SubStoreSyntaxHighlighter.requiresLargeFileProtection(
                      content)
                  )
                )
                .font(SubStoreTypography.code)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }
          .padding(.horizontal, 10)
          .padding(.vertical, 10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
          .background(SubStorePalette.codeBlock)
        }

        HStack(spacing: 8) {
          KindTag(verbatim: language.shortTitle)
          Text(L10n.tr("%lld 行 · %@", stats.lines, byteText))
            .font(SubStoreTypography.facts)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
          Spacer()
          Label(L10n.tr("全屏编辑"), systemImage: "arrow.up.left.and.arrow.down.right")
            .font(SubStoreTypography.buttonSmall)
            .foregroundStyle(SubStorePalette.primaryInk)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .fixedSize(horizontal: false, vertical: true)
        .background(SubStorePalette.card)
        .overlay(alignment: .top) {
          Rectangle()
            .fill(SubStorePalette.line)
            .frame(height: SubStoreMetrics.Size.hairline)
        }
      }
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .buttonStyle(.plain)
  }
}
