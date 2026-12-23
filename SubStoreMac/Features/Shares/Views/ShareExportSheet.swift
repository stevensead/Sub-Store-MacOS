import SwiftUI

/// macOS 14 客户端分享导出弹窗：
/// - 优先拼接后端 `shareBaseURL`，支持含不支持协议 / 格式化 YAML / 隐藏流量导出开关；
/// - 支持 14 种代理客户端一键复制链接、直接通过 URL Scheme 导入本机客户端；
/// - 支持一键切换二维码模式（复制链接 / 复制二维码图片 / `NSSavePanel` 保存 PNG）。
struct ShareExportSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.openURL) private var openURL

  let share: ShareRecord
  let store: SharesStore
  let onEdit: () -> Void

  @State private var showsQRCode = false
  @State private var qrTarget: ExportTarget = .universal

  private var downloadOptions: SubscriptionDownloadOptions {
    preferences.subscriptionDownloadOptions
  }

  private var qrURL: URL? {
    store.exportURL(
      for: share,
      target: share.type == .file ? .universal : qrTarget,
      options: downloadOptions
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if share.type != .file {
            optionChipsRow
          }

          if showsQRCode || share.type == .file {
            qrCodeSection
          } else {
            targetsGrid
          }
        }
        .padding(20)
      }
      .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    }
    .frame(
      minWidth: 620,
      idealWidth: 680,
      minHeight: share.type == .file ? 500 : 580,
      idealHeight: share.type == .file ? 540 : 640
    )
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 16)
    }
  }

  // MARK: - 顶栏

  private var headerBar: some View {
    HStack(spacing: 12) {
      ResourceIconView(
        urlString: preferences.showResourceIcons ? share.icon : nil,
        name: share.displayTitle,
        isIconColor: share.isIconColor ?? preferences.defaultResourceIconColor,
        iconFit: share.iconFit ?? preferences.defaultResourceIconFit,
        fallbackSystemImage: share.type.systemImage,
        size: 38,
        cornerRadius: 10
      )

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: share.displayTitle)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: "\(share.type.title) · \(share.expirationSummary)")
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }

      Spacer()

      Button {
        onEdit()
      } label: {
        Label(L10n.tr("编辑"), systemImage: "pencil")
      }
      .buttonStyle(.secondary(.small))
      .accessibilityIdentifier("导出面板编辑分享")

      if share.type != .file {
        Button {
          withAnimation(.snappy(duration: 0.2)) {
            showsQRCode.toggle()
          }
        } label: {
          Label(
            showsQRCode ? L10n.tr("客户端列表") : L10n.tr("二维码"),
            systemImage: showsQRCode ? "list.bullet" : "qrcode"
          )
        }
        .buttonStyle(.secondary(.small))
        .accessibilityIdentifier("切换分享导出二维码")
      }

      Button(L10n.tr("完成")) {
        dismiss()
      }
      .buttonStyle(.primary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 14)
    .background(SubStorePalette.card)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 导出参数芯片

  private var optionChipsRow: some View {
    @Bindable var bindablePreferences = preferences
    return HStack(spacing: 8) {
      SubStoreFilterChip(
        L10n.tr("含不支持协议"),
        selected: bindablePreferences.exportIncludeUnsupportedProxy,
        desk: true
      ) {
        bindablePreferences.exportIncludeUnsupportedProxy.toggle()
      }

      SubStoreFilterChip(
        L10n.tr("格式化 YAML"),
        selected: bindablePreferences.exportPrettyYaml,
        desk: true
      ) {
        bindablePreferences.exportPrettyYaml.toggle()
      }

      SubStoreFilterChip(
        L10n.tr("隐藏流量"),
        selected: bindablePreferences.exportNoFlow,
        desk: true
      ) {
        bindablePreferences.exportNoFlow.toggle()
      }

      Spacer()
    }
  }

  // MARK: - 14 客户端双列桌面网格

  private var targetsGrid: some View {
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 270), spacing: 10)],
      spacing: 10
    ) {
      ForEach(ExportTarget.allCases) { target in
        targetCard(target)
      }
    }
  }

  private func targetCard(_ target: ExportTarget) -> some View {
    HStack(spacing: 10) {
      Button {
        copyTargetURL(target)
      } label: {
        HStack(spacing: 12) {
          ExportTargetIconView(target: target)

          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: target.displayName)
              .font(SubStoreTypography.body.weight(.medium))
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)
            Text(verbatim: target.subtitle)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
          }

          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("分享导出目标-\(target.displayName)")

      Button {
        copyTargetURL(target)
      } label: {
        Image(systemName: "doc.on.doc")
          .font(SubStoreTypography.icon(13, .medium))
          .frame(width: 28, height: 28)
      }
      .buttonStyle(.quiet(.small))
      .help(L10n.tr("复制 %@ 分享链接", target.displayName))

      if target.supportsAppImport {
        Button {
          openInClientApp(target)
        } label: {
          Image(systemName: "arrow.up.forward.app")
            .font(SubStoreTypography.icon(13, .medium))
            .foregroundStyle(SubStorePalette.primaryInk)
            .frame(width: 28, height: 28)
            .background(SubStorePalette.primaryBg, in: Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.tr("在 %@ 中打开", target.displayName))
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.option)
  }

  // MARK: - 二维码视图

  private var qrCodeSection: some View {
    VStack(spacing: 14) {
      if share.type != .file {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(ExportTarget.allCases) { target in
              SubStoreFilterChip(
                verbatim: target.displayName,
                selected: qrTarget == target,
                desk: true
              ) {
                qrTarget = target
              }
            }
          }
        }
        .scrollIndicators(.hidden)
      }

      if let qrURL {
        VStack(spacing: 14) {
          QRCodeImage(
            value: qrURL.absoluteString,
            maximumDimension: 220,
            accessibilityLabel: L10n.tr("分享二维码")
          )

          Text(verbatim: qrURL.absoluteString)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink2)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            .lineLimit(4)

          HStack(spacing: 10) {
            Button {
              copyURL(qrURL, label: share.type == .file ? L10n.tr("文件分享") : qrTarget.displayName)
            } label: {
              Label(L10n.tr("复制链接"), systemImage: "doc.on.doc")
            }
            .buttonStyle(.secondary(.regular))

            Button {
              if ShareQRCodeExporter.copyImageToPasteboard(for: qrURL.absoluteString) {
                notifications.show(
                  title: L10n.tr("二维码图片已复制"),
                  kind: .success,
                  channel: "shares.export"
                )
              }
            } label: {
              Label(L10n.tr("复制二维码图片"), systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.secondary(.regular))

            Button {
              if let savedURL = ShareQRCodeExporter.savePNGWithPanel(
                for: qrURL.absoluteString,
                suggestedName: "\(share.displayTitle)-\(qrTarget.displayName)"
              ) {
                notifications.show(
                  title: L10n.tr("已保存二维码至 %@", savedURL.lastPathComponent),
                  kind: .success,
                  channel: "shares.export"
                )
              }
            } label: {
              Label(L10n.tr("保存 PNG…"), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.primary(.regular))
          }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.card)
        .accessibilityIdentifier("分享导出二维码区域")
      } else {
        EmptyStateCard(
          systemImage: "exclamationmark.triangle",
          title: L10n.tr("无法生成分享链接"),
          message: L10n.tr("该分享缺少有效的 Token 或后端基础地址。"),
          tone: .warn
        )
      }
    }
  }

  // MARK: - 动作

  private func copyTargetURL(_ target: ExportTarget) {
    guard let url = store.exportURL(for: share, target: target, options: downloadOptions) else {
      notifications.show(title: L10n.tr("无法生成分享链接"), kind: .error, channel: "shares.export")
      return
    }
    copyURL(url, label: target.displayName)
  }

  private func copyURL(_ url: URL, label: String) {
    ClipboardService.copy(url.absoluteString)
    notifications.show(
      title: L10n.tr("已复制 %@ 分享链接", label),
      kind: .success,
      channel: "shares.export"
    )
  }

  private func openInClientApp(_ target: ExportTarget) {
    guard
      let url = store.exportURL(for: share, target: target, options: downloadOptions),
      let appURL = SubscriptionDownloadURLBuilder.importAppURL(
        for: target,
        downloadURL: url,
        displayName: share.displayTitle
      )
    else { return }
    openURL(appURL)
  }
}
