import AppKit
import SwiftUI

/// 原生桌面软件更新详情弹窗：
/// - 展示应用图标、版本对比标签、发布日期与可滚动 Markdown 更新日志；
/// - 完整支持一键下载安装包、实时下载进度/大小、SHA-256 校验、自动重启替换及沙盒/权限取消降级操作。
struct AppUpdateSheetView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores
  @Environment(AppUpdateService.self) private var updateService

  @State private var showsGitHubTokenSheet = false

  private var displayRelease: AppReleaseInfo? {
    updateService.availableRelease ?? updateService.latestRelease
  }

  private var hasNewVersion: Bool {
    updateService.availableRelease != nil
  }

  private var isCheckFailed: Bool {
    if case .failed = updateService.checkState {
      return true
    }
    return false
  }

  var body: some View {
    VStack(spacing: 0) {
      headerSection

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 14) {
          checkFailureSection
          installStatusSection
          releaseNotesSection
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(SubStorePalette.desk)

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      footerActionBar
    }
    .frame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 480)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidApp, cornerRadius: 14)
    .tint(SubStorePalette.control)
    .accessibilityIdentifier("软件更新详情弹窗")
    .sheet(isPresented: $showsGitHubTokenSheet) {
      AppGitHubTokenSettingsSheet(
        onDidUpdateTokenConfiguration: {
          Task { await updateService.checkForUpdates(manual: true) }
        }
      )
      .environment(appState)
      .environment(preferences)
      .environment(coordinator)
      .environment(notifications)
      .environment(tabStores)
      .environment(updateService)
      .environment(\.locale, preferences.effectiveLocale)
    }
  }

  // MARK: - 顶部版本对比头

  private var headerSection: some View {
    HStack(spacing: 14) {
      SubStoreBrandIconView(
        size: 52,
        cornerRadius: 12,
        respectsBrandFollowSetting: true,
        showsBorder: true
      )

      VStack(alignment: .leading, spacing: 5) {
        Text(verbatim: headerTitle)
          .font(SubStoreTypography.scaled(16, .semibold, relativeTo: .headline))
          .foregroundStyle(SubStorePalette.ink)

        HStack(spacing: 6) {
          if let release = updateService.availableRelease {
            KindTag(verbatim: "v\(updateService.currentVersion)")
            Image(systemName: "arrow.right")
              .font(SubStoreTypography.icon(10, .semibold))
              .foregroundStyle(SubStorePalette.faint)
            StatusPill("v\(release.version)", tone: .blue)
          } else if isCheckFailed {
            KindTag(verbatim: "v\(updateService.currentVersion)")
            if updateService.lastFailureDetail?.isRateLimited == true {
              StatusPill(L10n.tr("访问受限"), tone: .warn)
            } else if updateService.lastFailureDetail?.isInvalidToken == true {
              StatusPill(L10n.tr("令牌无效"), tone: .bad)
            } else {
              StatusPill(L10n.tr("检查失败"), tone: .bad)
            }
          } else {
            StatusPill("v\(updateService.currentVersion)", tone: .ok)
          }

          if let publishedAt = displayRelease?.publishedAt {
            Text(
              verbatim: L10n.tr(
                "发布于 %@",
                publishedAt.formatted(date: .abbreviated, time: .omitted)
              )
            )
            .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
            .foregroundStyle(SubStorePalette.ink3)
          }
        }
      }

      Spacer(minLength: 8)

      MacChromeIconButton(
        systemImage: "xmark",
        help: L10n.tr("关闭"),
        accessibilityLabel: L10n.tr("关闭更新弹窗")
      ) {
        dismiss()
      }
      .disabled(updateService.installState.isBusy)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
    .background(SubStorePalette.card)
  }

  private var headerTitle: String {
    if let release = updateService.availableRelease {
      return L10n.tr("发现新版本 v%@", release.version)
    }
    if isCheckFailed {
      if updateService.lastFailureDetail?.isRateLimited == true {
        return L10n.tr("GitHub API 访问频率受限")
      }
      if updateService.lastFailureDetail?.isInvalidToken == true {
        return L10n.tr("GitHub 令牌无效或已过期")
      }
      return L10n.tr("检查更新失败")
    }
    if let release = updateService.latestRelease {
      return L10n.tr("当前已是最新版本 · v%@", release.version)
    }
    return "Sub-Store v\(updateService.currentVersion)"
  }

  // MARK: - 检查更新失败 / 限流提示横幅

  @ViewBuilder
  private var checkFailureSection: some View {
    if case .failed(let fallbackMessage) = updateService.checkState {
      let detail = updateService.lastFailureDetail
      let isRateLimited = detail?.isRateLimited == true
      let isInvalidToken = detail?.isInvalidToken == true
      let bannerTone: SubStoreTone = isRateLimited ? .warn : .bad
      let bannerIcon =
        isRateLimited
        ? "hourglass.bottomhalf.filled"
        : (isInvalidToken ? "key.slash.fill" : "exclamationmark.triangle.fill")
      let headline =
        isRateLimited
        ? L10n.tr("GitHub API 访问频率受限")
        : (isInvalidToken ? L10n.tr("GitHub 令牌无效或已过期") : L10n.tr("检查更新失败"))
      let bodyText =
        detail?.detailedMessage(tokenSource: updateService.githubTokenSource) ?? fallbackMessage

      VStack(alignment: .leading, spacing: 10) {
        SubStoreBanner(tone: bannerTone, systemImage: bannerIcon) {
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: headline)
              .font(SubStoreTypography.scaled(13, .semibold, relativeTo: .subheadline))
            Text(verbatim: bodyText)
              .font(SubStoreTypography.scaled(12.5, .regular, relativeTo: .footnote))
              .lineSpacing(2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .accessibilityIdentifier("更新检查失败横幅")

        HStack(spacing: 8) {
          if isRateLimited || isInvalidToken {
            Button {
              showsGitHubTokenSheet = true
            } label: {
              Label(L10n.tr("配置 GitHub 令牌"), systemImage: "key.horizontal")
            }
            .buttonStyle(.primary(.small))
            .accessibilityIdentifier("失败横幅配置GitHub令牌按钮")
          }

          Button {
            Task { await updateService.checkForUpdates(manual: true) }
          } label: {
            Label(L10n.tr("重试检查"), systemImage: "arrow.clockwise")
          }
          .buttonStyle(.secondary(.small))
          .disabled(updateService.isChecking)

          if isRateLimited {
            Button {
              openURL(AppUpdateService.releasesPageURL)
            } label: {
              Label(L10n.tr("前往 GitHub Releases"), systemImage: "arrow.up.right")
            }
            .buttonStyle(.secondary(.small))
          }

          Spacer(minLength: 0)
        }
      }
    }
  }

  // MARK: - 下载与安装进度区

  @ViewBuilder
  private var installStatusSection: some View {
    switch updateService.installState {
    case .idle:
      EmptyView()

    case .downloading(let progress, let received, let total):
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(L10n.tr("正在下载安装包…"))
            .font(SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink)
          Spacer()
          Text(verbatim: formattedDownloadProgress(received: received, total: total))
            .font(SubStoreTypography.scaled(12, .regular, relativeTo: .caption))
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
        }

        ProgressView(value: progress, total: 1)
          .progressViewStyle(.linear)

        HStack {
          if let assetName = displayRelease?.assetName {
            Text(verbatim: assetName)
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
              .truncationMode(.middle)
          }
          Spacer()
          Button(L10n.tr("取消下载")) {
            updateService.cancelInstall()
          }
          .buttonStyle(.quiet(.small))
        }
      }
      .subStoreCard(padding: 14, radius: SubStoreMetrics.Radius.card)

    case .verifying:
      installStepCard(
        title: L10n.tr("正在校验安装包 SHA-256 签名…"),
        detail: L10n.tr("确保文件完整未被篡改")
      )

    case .extracting:
      installStepCard(
        title: L10n.tr("正在挂载并提取新版本应用…"),
        detail: L10n.tr("请稍候，马上准备好重启替换")
      )

    case .installing:
      installStepCard(
        title: L10n.tr("正在准备替换并重启 Sub-Store…"),
        detail: L10n.tr("应用即将自动关闭并启动新版本")
      )

    case .readyForManualInstall(let fileURL, let message):
      VStack(alignment: .leading, spacing: 10) {
        SubStoreBanner(tone: .blue, systemImage: "arrow.down.circle.fill") {
          Text(verbatim: message)
        }

        HStack(spacing: 8) {
          Button {
            updateService.openDownloadedFile(fileURL)
          } label: {
            Label(L10n.tr("打开安装包"), systemImage: "arrow.up.forward.app")
          }
          .buttonStyle(.primary(.small))

          Button {
            updateService.revealDownloadedFile(fileURL)
          } label: {
            Label(L10n.tr("在 Finder 中显示"), systemImage: "folder")
          }
          .buttonStyle(.secondary(.small))

          Spacer()
        }
      }

    case .failed(let message):
      SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
        Text(verbatim: message)
      }
    }
  }

  private func installStepCard(title: String, detail: String) -> some View {
    HStack(spacing: 10) {
      ProgressView()
        .controlSize(.small)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline))
          .foregroundStyle(SubStorePalette.ink)
        Text(verbatim: detail)
          .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.ink3)
      }
      Spacer(minLength: 0)
    }
    .subStoreCard(padding: 14, radius: SubStoreMetrics.Radius.card)
  }

  // MARK: - 更新说明（Markdown 原生基础排版）

  private var releaseNotesSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(L10n.tr("更新说明"))
          .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
          .foregroundStyle(SubStorePalette.ink3)

        Spacer()

        if let size = displayRelease?.assetSize, size > 0 {
          Text(
            verbatim: ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
          )
          .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.faint)
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        if let release = displayRelease, !release.releaseNotes.isEmpty {
          ReleaseNotesMarkdownView(markdown: release.releaseNotes)
        } else if updateService.isChecking {
          MacCardRowsSkeleton(rowCount: 4, accessibilityLabelText: L10n.tr("正在加载更新日志"))
        } else {
          Text(L10n.tr("当前版本暂无附带文字更新说明，可前往 GitHub Releases 查看完整提交记录与校验文件。"))
            .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .subStoreCard(padding: 14, radius: SubStoreMetrics.Radius.card)
    }
  }

  // MARK: - 底部操作区

  private var footerActionBar: some View {
    HStack(spacing: 10) {
      Button {
        openURL(displayRelease?.htmlURL ?? AppUpdateService.releasesPageURL)
      } label: {
        Label(L10n.tr("前往 GitHub 查看"), systemImage: "arrow.up.right")
      }
      .buttonStyle(.secondary(.small))

      Spacer()

      Button(hasNewVersion ? L10n.tr("稍后") : L10n.tr("关闭")) {
        if updateService.installState.isBusy {
          updateService.cancelInstall()
        }
        dismiss()
      }
      .buttonStyle(.quiet(.small))
      .keyboardShortcut(.cancelAction)

      if let release = updateService.availableRelease {
        if release.downloadURL != nil {
          Button {
            updateService.downloadAndInstall(release)
          } label: {
            Label(L10n.tr("下载并重启安装"), systemImage: "arrow.down.circle")
          }
          .buttonStyle(.primary(.small))
          .disabled(updateService.installState.isBusy)
          .accessibilityIdentifier("下载并重启安装按钮")
        } else {
          Button {
            openURL(release.htmlURL)
          } label: {
            Label(L10n.tr("前往下载页"), systemImage: "safari")
          }
          .buttonStyle(.primary(.small))
        }
      } else {
        Button {
          Task { await updateService.checkForUpdates(manual: true) }
        } label: {
          if updateService.isChecking {
            HStack(spacing: 5) {
              ProgressView()
                .controlSize(.small)
                .scaleEffect(0.75)
              Text(L10n.tr("检查中…"))
            }
          } else {
            Label(L10n.tr("重新检查"), systemImage: "arrow.clockwise")
          }
        }
        .buttonStyle(.primary(.small))
        .disabled(updateService.isChecking)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  private func formattedDownloadProgress(received: Int64, total: Int64) -> String {
    let receivedText = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
    if total > 0 {
      let totalText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
      let percent = Int((Double(received) / Double(total) * 100).rounded())
      return "\(receivedText) / \(totalText) (\(percent)%)"
    }
    return receivedText
  }
}

// MARK: - 零依赖 Markdown 更新日志排版器

private struct ReleaseNotesMarkdownView: View {
  let markdown: String

  private struct LineBlock: Identifiable {
    enum Kind {
      case heading(Int, String)
      case bullet(String)
      case paragraph(String)
    }
    let id: Int
    let kind: Kind
  }

  private var blocks: [LineBlock] {
    let rawLines = markdown.components(separatedBy: .newlines)
    var result: [LineBlock] = []
    for (index, raw) in rawLines.enumerated() {
      let trimmed = raw.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty { continue }
      if trimmed.hasPrefix("### ") {
        result.append(LineBlock(id: index, kind: .heading(3, String(trimmed.dropFirst(4)))))
      } else if trimmed.hasPrefix("## ") {
        result.append(LineBlock(id: index, kind: .heading(2, String(trimmed.dropFirst(3)))))
      } else if trimmed.hasPrefix("# ") {
        result.append(LineBlock(id: index, kind: .heading(1, String(trimmed.dropFirst(2)))))
      } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
        result.append(LineBlock(id: index, kind: .bullet(String(trimmed.dropFirst(2)))))
      } else {
        result.append(LineBlock(id: index, kind: .paragraph(trimmed)))
      }
    }
    return result
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      ForEach(blocks) { block in
        switch block.kind {
        case .heading(let level, let text):
          Text(inlineAttributed(text))
            .font(
              SubStoreTypography.scaled(
                level == 1 ? 15 : (level == 2 ? 14 : 13.5),
                .semibold,
                relativeTo: .headline
              )
            )
            .foregroundStyle(SubStorePalette.ink)
            .padding(.top, block.id == 0 ? 0 : 4)

        case .bullet(let text):
          HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(verbatim: "•")
              .font(SubStoreTypography.scaled(13, .semibold, relativeTo: .subheadline))
              .foregroundStyle(SubStorePalette.ink3)
            Text(inlineAttributed(text))
              .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
              .foregroundStyle(SubStorePalette.ink2)
              .lineSpacing(2)
              .fixedSize(horizontal: false, vertical: true)
          }

        case .paragraph(let text):
          Text(inlineAttributed(text))
            .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .textSelection(.enabled)
  }

  private func inlineAttributed(_ text: String) -> AttributedString {
    if let parsed = try? AttributedString(
      markdown: text,
      options: AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace
      )
    ) {
      return parsed
    }
    return AttributedString(text)
  }
}
