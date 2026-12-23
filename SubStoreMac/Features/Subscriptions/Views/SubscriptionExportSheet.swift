import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 订阅导出面板输入载体。
struct SubscriptionExportTargetItem: Identifiable, Equatable, Sendable {
  let kind: SubscriptionResourceKind
  let name: String
  let displayTitle: String
  let subtitle: String
  let iconURL: String?
  let isIconColor: Bool
  let iconFit: ImageFitMode
  let fallbackSystemImage: String

  var id: String { "\(kind.rawValue):\(name)" }
}

/// 14 客户端官方彩色导出宽屏 Sheet（桌面双栏布局）：
/// - 顶部：资源摘要 + 4 个持久化导出参数开关（`noCache` / `includeUnsupportedProxy` / `prettyYaml` / `noFlow`）
/// - 左栏：全部 14 种官方彩色客户端目标（复用 `ExportTargetIconView` + `ClientIcons`）
/// - 右栏：实时订阅链接复制、高清二维码（支持保存 PNG 与复制图片）、拉取并查看语法高亮导出原文（`SubStoreCodeView`）。
struct SubscriptionExportSheet: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  let item: SubscriptionExportTargetItem
  let store: SubscriptionsStore

  @State private var selectedTarget: ExportTarget = .universal
  @State private var rawPreview: RawOutputPreview?
  @State private var loadingPreviewTarget: ExportTarget?

  private var downloadOptions: SubscriptionDownloadOptions {
    preferences.subscriptionDownloadOptions
  }

  private var selectedURL: URL? {
    store.downloadURL(
      kind: item.kind,
      name: item.name,
      target: selectedTarget,
      options: downloadOptions,
      silentError: true
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      optionBar

      Divider()
        .overlay(SubStorePalette.line)

      HStack(spacing: 0) {
        targetsListColumn
          .frame(width: 310)

        Divider()
          .overlay(SubStorePalette.line)

        targetInspectorColumn
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .frame(minWidth: 700, idealWidth: 760, minHeight: 560, idealHeight: 620)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 16)
    }
    .sheet(item: $rawPreview) { preview in
      ExportRawOutputSheet(preview: preview)
        .environment(notifications)
    }
  }

  // MARK: - 顶部头部与 4 枚导出参数开关

  private var headerBar: some View {
    HStack(spacing: 12) {
      ResourceIconView(
        urlString: item.iconURL,
        name: item.displayTitle,
        isIconColor: item.isIconColor,
        iconFit: item.iconFit,
        fallbackSystemImage: item.fallbackSystemImage,
        size: 38,
        cornerRadius: 10
      )

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: item.displayTitle)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: item.subtitle)
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }

      Spacer(minLength: 8)

      KindTag(L10n.tr("14 客户端目标"))

      Button(L10n.tr("完成")) {
        dismiss()
      }
      .buttonStyle(.secondary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 13)
    .background(SubStorePalette.card)
  }

  private var optionBar: some View {
    HStack(spacing: 8) {
      Text(L10n.tr("导出参数"))
        .font(SubStoreTypography.section)
        .foregroundStyle(SubStorePalette.ink3)

      SubStoreFilterChip(
        L10n.tr("关闭缓存 (noCache)"),
        selected: preferences.exportNoCache,
        desk: true
      ) {
        preferences.exportNoCache.toggle()
      }
      .accessibilityIdentifier("导出参数-关闭缓存")

      SubStoreFilterChip(
        L10n.tr("含不支持协议"),
        selected: preferences.exportIncludeUnsupportedProxy,
        desk: true
      ) {
        preferences.exportIncludeUnsupportedProxy.toggle()
      }
      .accessibilityIdentifier("导出参数-含不支持协议")

      SubStoreFilterChip(
        L10n.tr("格式化 YAML"),
        selected: preferences.exportPrettyYaml,
        desk: true
      ) {
        preferences.exportPrettyYaml.toggle()
      }
      .accessibilityIdentifier("导出参数-格式化YAML")

      SubStoreFilterChip(
        L10n.tr("隐藏流量"),
        selected: preferences.exportNoFlow,
        desk: true
      ) {
        preferences.exportNoFlow.toggle()
      }
      .accessibilityIdentifier("导出参数-隐藏流量")

      Spacer(minLength: 0)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 9)
    .background(SubStorePalette.desk)
  }

  // MARK: - 左栏：14 客户端彩色目标列表

  private var targetsListColumn: some View {
    ScrollView {
      LazyVStack(spacing: 4) {
        ForEach(ExportTarget.allCases) { target in
          targetRow(target)
        }
      }
      .padding(10)
    }
    .background(SubStorePalette.app)
  }

  private func targetRow(_ target: ExportTarget) -> some View {
    let isSelected = selectedTarget == target

    return HStack(spacing: 10) {
      Button {
        selectedTarget = target
      } label: {
        HStack(spacing: 10) {
          ExportTargetIconView(target: target, size: 30, padding: 3)

          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: target.displayName)
              .font(SubStoreTypography.facts.weight(isSelected ? .semibold : .medium))
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)
            Text(verbatim: target.subtitle)
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
          }

          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("导出目标-\(target.displayName)")

      Button {
        selectedTarget = target
        copyTargetURL(target)
      } label: {
        Image(systemName: "doc.on.doc")
          .font(SubStoreTypography.icon(12, .medium))
          .foregroundStyle(SubStorePalette.ink2)
          .frame(width: 26, height: 26)
          .background(SubStorePalette.subtle, in: Circle())
      }
      .buttonStyle(.plain)
      .help(L10n.tr("复制 %@ 订阅链接", target.displayName))
      .accessibilityIdentifier("复制链接-\(target.displayName)")
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 7)
    .background {
      let shape = RoundedRectangle(
        cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
      if isSelected {
        shape
          .fill(SubStorePalette.controlTint)
          .overlay {
            shape.strokeBorder(
              SubStorePalette.control.opacity(0.35), lineWidth: SubStoreMetrics.Size.hairline)
          }
      } else {
        Color.clear
      }
    }
  }

  // MARK: - 右栏：实时链接、二维码与原文查看

  private var targetInspectorColumn: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 12) {
          ExportTargetIconView(target: selectedTarget, size: 40, padding: 5)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: selectedTarget.displayName)
              .font(SubStoreTypography.navTitle)
              .foregroundStyle(SubStorePalette.ink)
            Text(verbatim: selectedTarget.subtitle)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
          }
          Spacer()
          if let queryValue = selectedTarget.targetQueryValue {
            KindTag(verbatim: "target=\(queryValue)")
          } else {
            KindTag(L10n.tr("自动 UA 匹配"))
          }
        }

        if let selectedURL {
          urlActionCard(selectedURL)
          qrCodeCard(selectedURL)
        } else {
          EmptyStateCard(
            systemImage: "exclamationmark.triangle",
            title: L10n.tr("无法生成订阅链接"),
            message: L10n.tr("尚未连接到可用的后端地址。")
          )
        }
      }
      .padding(18)
    }
    .background(SubStorePalette.desk)
  }

  private func urlActionCard(_ url: URL) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.tr("订阅导出链接"))
        .font(SubStoreTypography.section)
        .foregroundStyle(SubStorePalette.ink3)

      Text(verbatim: url.absoluteString)
        .font(SubStoreTypography.code)
        .foregroundStyle(SubStorePalette.ink)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(
          SubStorePalette.codeBlock,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
            .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
        }
        .accessibilityIdentifier("当前导出链接")

      HStack(spacing: 8) {
        Button {
          copyTargetURL(selectedTarget)
        } label: {
          Label(L10n.tr("复制链接"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.primary(.regular, fill: true))

        Button {
          Task { await openRawPreview(for: selectedTarget) }
        } label: {
          if loadingPreviewTarget == selectedTarget {
            HStack(spacing: 6) {
              ProgressView()
                .controlSize(.small)
              Text(L10n.tr("拉取中…"))
            }
          } else {
            Label(L10n.tr("查看导出原文"), systemImage: "doc.text.magnifyingglass")
          }
        }
        .buttonStyle(.secondary(.regular, fill: true))
        .disabled(loadingPreviewTarget != nil)
        .accessibilityIdentifier("查看导出原文")

        if selectedTarget.supportsAppImport {
          Button {
            openInClientApp(selectedTarget)
          } label: {
            Label(L10n.tr("客户端导入"), systemImage: "arrow.up.forward.app")
          }
          .buttonStyle(.quiet(.regular))
          .accessibilityIdentifier("一键导入客户端")
        }
      }
    }
    .subStoreCard(padding: 14)
  }

  private func qrCodeCard(_ url: URL) -> some View {
    VStack(spacing: 12) {
      HStack {
        Text(L10n.tr("扫码导入二维码"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Text(verbatim: selectedTarget.displayName)
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.faint)
      }

      QRCodeImage(
        value: url.absoluteString,
        maximumDimension: 188,
        accessibilityLabel: L10n.tr("%@ %@ 订阅二维码", item.displayTitle, selectedTarget.displayName)
      )
      .accessibilityIdentifier("导出二维码图片")

      HStack(spacing: 8) {
        Button {
          copyQRCodeImage(for: url)
        } label: {
          Label(L10n.tr("复制二维码图片"), systemImage: "photo.on.rectangle")
        }
        .buttonStyle(.secondary(.small, fill: true))

        Button {
          saveQRCodePNG(for: url)
        } label: {
          Label(L10n.tr("保存为 PNG…"), systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.quiet(.small, fill: true))
      }
    }
    .frame(maxWidth: .infinity)
    .subStoreCard(padding: 14)
  }

  // MARK: - 动作实现

  private func copyTargetURL(_ target: ExportTarget) {
    guard
      let url = store.downloadURL(
        kind: item.kind,
        name: item.name,
        target: target,
        options: downloadOptions,
        silentError: true
      )
    else {
      notifications.show(
        title: L10n.tr("尚未连接后端，无法生成链接"), kind: .error, channel: "subscriptions.export")
      return
    }
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: L10n.tr("已复制 %@ 订阅链接", target.displayName),
      kind: .success,
      channel: "subscriptions.export"
    )
  }

  private func openInClientApp(_ target: ExportTarget) {
    guard
      let downloadURL = store.downloadURL(
        kind: item.kind,
        name: item.name,
        target: target,
        options: downloadOptions,
        silentError: true
      ),
      let appURL = SubscriptionDownloadURLBuilder.importAppURL(
        for: target,
        downloadURL: downloadURL,
        displayName: item.displayTitle
      )
    else {
      notifications.show(
        title: L10n.tr("无法生成客户端导入链接"), kind: .error, channel: "subscriptions.export")
      return
    }

    openURL(appURL) { accepted in
      if !accepted {
        ClipboardService.copy(downloadURL.absoluteString)
        notifications.show(
          title: L10n.tr("未检测到 %@，已自动复制订阅链接", target.displayName),
          kind: .warning,
          channel: "subscriptions.export"
        )
      }
    }
  }

  private func openRawPreview(for target: ExportTarget) async {
    loadingPreviewTarget = target
    defer { loadingPreviewTarget = nil }
    do {
      let content = try await store.fetchDownloadPreview(
        kind: item.kind,
        name: item.name,
        target: target,
        options: downloadOptions
      )
      rawPreview = RawOutputPreview(
        title: "\(item.displayTitle) · \(target.displayName)",
        content: content
      )
    } catch is CancellationError {
      return
    } catch {
      notifications.show(
        title: L10n.tr("拉取原文失败：%@", error.localizedDescription),
        kind: .error,
        channel: "subscriptions.export"
      )
    }
  }

  private func copyQRCodeImage(for url: URL) {
    guard let cgImage = QRCodeImage.makeCGImage(for: url.absoluteString) else {
      notifications.show(title: L10n.tr("二维码生成失败"), kind: .error, channel: "subscriptions.export")
      return
    }
    let nsImage = NSImage(
      cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.writeObjects([nsImage])
    notifications.show(
      title: L10n.tr("已复制二维码图片到剪贴板"), kind: .success, channel: "subscriptions.export")
  }

  private func saveQRCodePNG(for url: URL) {
    guard
      let cgImage = QRCodeImage.makeCGImage(for: url.absoluteString),
      let pngData = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    else {
      notifications.show(
        title: L10n.tr("生成二维码 PNG 失败"), kind: .error, channel: "subscriptions.export")
      return
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "\(item.name)-\(selectedTarget.displayName)-qrcode.png"
    panel.allowedContentTypes = [.png]
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try pngData.write(to: destination, options: .atomic)
      notifications.show(
        title: L10n.tr("二维码已保存至 %@", destination.lastPathComponent),
        kind: .success,
        channel: "subscriptions.export"
      )
    } catch {
      notifications.show(
        title: L10n.tr("保存二维码失败：%@", error.localizedDescription),
        kind: .error,
        channel: "subscriptions.export"
      )
    }
  }
}

// MARK: - 导出原文语法高亮查看弹窗

private struct RawOutputPreview: Identifiable {
  let id = UUID()
  let title: String
  let content: String
}

private struct ExportRawOutputSheet: View {
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.dismiss) private var dismiss
  let preview: RawOutputPreview

  @State private var searchText = ""
  @State private var wrapsLines = true

  private var detectedLanguage: SubStoreCodeLanguage {
    SubStoreCodeLanguage.detect(content: preview.content, filenameHint: preview.title)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: preview.title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          let metrics = SubStoreSyntaxHighlighter.metrics(for: preview.content)
          Text(L10n.tr("%@ · %lld 行", detectedLanguage.shortTitle, metrics.lines))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        }

        Spacer()

        SubStoreSearchField(L10n.tr("搜索导出原文"), text: $searchText, desk: true)
          .frame(width: 220)

        Button {
          wrapsLines.toggle()
        } label: {
          Image(systemName: wrapsLines ? "text.word.spacing" : "arrow.left.and.right.text.vertical")
            .font(SubStoreTypography.icon(13.5, .medium))
        }
        .buttonStyle(.quiet(.small))
        .help(wrapsLines ? L10n.tr("切换为横向滚动") : L10n.tr("切换为自动换行"))

        Button {
          ClipboardService.copy(preview.content)
          notifications.show(
            title: L10n.tr("已复制导出原文"), kind: .success, channel: "subscriptions.export")
        } label: {
          Label(L10n.tr("复制全文"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.primary(.small))

        Button(L10n.tr("关闭")) {
          dismiss()
        }
        .buttonStyle(.secondary(.small))
        .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      SubStoreCodeView(
        text: preview.content,
        language: detectedLanguage,
        searchQuery: searchText,
        wrapsLines: wrapsLines
      )
    }
    .frame(minWidth: 700, idealWidth: 780, minHeight: 520, idealHeight: 580)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.codeBlock)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 14)
    }
  }
}
