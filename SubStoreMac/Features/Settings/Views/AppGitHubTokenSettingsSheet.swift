import SwiftUI

/// GitHub API 令牌配置与配额查询弹窗：
/// - 清晰说明匿名 60 次/小时 vs 令牌 5,000 次/小时配额差异，直达 GitHub 创建页；
/// - 支持在「不使用（匿名）」「复用当前后端 GitHub Gist 令牌」「独立个人访问令牌」间切换；
/// - 支持密码显隐、剪贴板粘贴、保存并验证（加密落盘至本地保险库）、一键移除与实时配额查询。
struct AppGitHubTokenSettingsSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(AppState.self) private var appState
  @Environment(AppTabStores.self) private var tabStores
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppUpdateService.self) private var updateService

  var onOpenSyncSettings: (() -> Void)?
  var onDidUpdateTokenConfiguration: (() -> Void)?

  @State private var tokenDraft = ""
  @State private var isTokenRevealed = false
  @State private var didChangeEffectiveConfiguration = false

  private var isCheckingValidation: Bool {
    updateService.tokenValidationState == .checking
  }

  private var displayedRateLimit: (info: AppUpdateRateLimitInfo, login: String?)? {
    if case .verified(let result) = updateService.tokenValidationState {
      return (result.rateLimit, result.login)
    }
    if let cached = updateService.lastRateLimit {
      return (cached, cached.authenticatedLogin)
    }
    return nil
  }

  private var gistAvailability: AppUpdateGistTokenAvailability {
    // 观察当前后端与远端设置的内存变化，确保刚保存 Gist 配置后即时刷新状态。
    _ = appState.currentProfile?.id
    _ = tabStores.settings.loadState
    _ = tabStores.settings.writeState
    return updateService.currentGistTokenAvailability()
  }

  var body: some View {
    @Bindable var bindableUpdate = updateService

    VStack(spacing: 0) {
      headerSection

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 16) {
          overviewCard
          tokenSourceSection(selection: $bindableUpdate.githubTokenSource)
          rateLimitSection
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(SubStorePalette.desk)

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      footerBar
    }
    .frame(minWidth: 540, idealWidth: 580, minHeight: 500, idealHeight: 560)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidApp, cornerRadius: 14)
    .tint(SubStorePalette.control)
    .accessibilityIdentifier("GitHub令牌配置弹窗")
    .onChange(of: updateService.githubTokenSource) { _, _ in
      didChangeEffectiveConfiguration = true
    }
  }

  // MARK: - 顶部标题栏

  private var headerSection: some View {
    HStack(spacing: 12) {
      SubStoreTile(
        systemImage: "key.horizontal.fill",
        tone: .blue,
        size: .regular
      )

      VStack(alignment: .leading, spacing: 3) {
        Text(L10n.tr("GitHub API 令牌"))
          .font(SubStoreTypography.scaled(16, .semibold, relativeTo: .headline))
          .foregroundStyle(SubStorePalette.ink)

        Text(L10n.tr("用于解除检查更新限流，支持复用 Gist 令牌或配置独立令牌"))
          .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 8)

      MacChromeIconButton(
        systemImage: "xmark",
        help: L10n.tr("关闭"),
        accessibilityLabel: L10n.tr("关闭 GitHub 令牌配置弹窗")
      ) {
        closeSheet()
      }
      .disabled(isCheckingValidation)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 14)
    .background(SubStorePalette.card)
  }

  // MARK: - 顶部说明卡

  private var overviewCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        L10n.tr(
          "未配置令牌时，GitHub API 按当前网络 IP 每小时共享 60 次请求（代理出口或公司网络容易触发限流）；配置个人访问令牌后可提升至每小时 5,000 次独享配额，且已内置 ETag 零配额条件请求优化。"
        )
      )
      .font(SubStoreTypography.scaled(12.5, .regular, relativeTo: .footnote))
      .foregroundStyle(SubStorePalette.ink2)
      .lineSpacing(2)
      .fixedSize(horizontal: false, vertical: true)

      HStack(alignment: .center, spacing: 10) {
        Text(L10n.tr("只读公开仓库版本信息，创建令牌时无需勾选任何权限范围。"))
          .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.ink3)
          .fixedSize(horizontal: false, vertical: true)

        Spacer(minLength: 8)

        Button {
          openURL(AppUpdateService.createTokenPageURL)
        } label: {
          Label(L10n.tr("在 GitHub 上创建令牌"), systemImage: "arrow.up.right")
        }
        .buttonStyle(.secondary(.small))
        .fixedSize()
        .accessibilityIdentifier("在GitHub上创建令牌按钮")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .subStoreCard(padding: 14, radius: SubStoreMetrics.Radius.card)
  }

  // MARK: - 令牌来源选择与明细

  private func tokenSourceSection(
    selection: Binding<AppUpdateGitHubTokenSource>
  ) -> some View {
    MacSettingsGroup(L10n.tr("令牌来源")) {
      VStack(alignment: .leading, spacing: 12) {
        SubStoreSegmented(
          selection: selection,
          options: AppUpdateGitHubTokenSource.allCases,
          small: true
        ) { option in
          Text(verbatim: option.title)
        }
        .accessibilityIdentifier("GitHub令牌来源分段选择")

        switch selection.wrappedValue {
        case .none:
          anonymousSourceDetail

        case .reuseGistToken:
          reuseGistSourceDetail

        case .custom:
          customTokenSourceDetail
        }
      }
      .padding(14)
    }
  }

  private var anonymousSourceDetail: some View {
    SubStoreBanner(tone: .neutral, systemImage: "globe") {
      Text(
        L10n.tr("当前以匿名方式检查更新（同网络 IP 每小时共享 60 次配额）。如遇限流，可随时切换为复用 Gist 令牌或独立个人访问令牌。")
      )
    }
  }

  @ViewBuilder
  private var reuseGistSourceDetail: some View {
    switch gistAvailability {
    case .available(_, let profileName):
      SubStoreBanner(tone: .ok, systemImage: "checkmark.circle.fill") {
        if let profileName, !profileName.isEmpty {
          Text(
            verbatim: L10n.tr(
              "已就绪 · 将安全复用后端「%@」的 GitHub Gist 令牌（从本机加密保险库读取）。",
              profileName
            )
          )
        } else {
          Text(L10n.tr("已就绪 · 将安全复用当前后端的 GitHub Gist 令牌（从本机加密保险库读取）。"))
        }
      }

    case .unsupportedPlatform(_, let profileName):
      VStack(alignment: .leading, spacing: 10) {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          if let profileName, !profileName.isEmpty {
            Text(
              verbatim: L10n.tr(
                "后端「%@」当前使用 GitLab 同步，无法复用为 GitHub 令牌。系统已自动拦截，绝不会将 GitLab 令牌发送至 GitHub。",
                profileName
              )
            )
          } else {
            Text(L10n.tr("当前后端使用 GitLab 同步，无法复用为 GitHub 令牌。系统已自动拦截，绝不会将 GitLab 令牌发送至 GitHub。"))
          }
        }

        HStack(spacing: 8) {
          Button(L10n.tr("改用独立个人令牌")) {
            updateService.githubTokenSource = .custom
          }
          .buttonStyle(.secondary(.small))

          Spacer()
        }
      }

    case .missingToken(let profileName):
      VStack(alignment: .leading, spacing: 10) {
        SubStoreBanner(tone: .warn, systemImage: "info.circle.fill") {
          if let profileName, !profileName.isEmpty {
            Text(
              verbatim: L10n.tr(
                "后端「%@」尚未配置 GitHub Gist 令牌，请前往「同步与备份」填写，或改用独立个人访问令牌。",
                profileName
              )
            )
          } else {
            Text(L10n.tr("当前后端尚未配置 GitHub Gist 令牌，请前往「同步与备份」填写，或改用独立个人访问令牌。"))
          }
        }

        HStack(spacing: 8) {
          Button {
            openSyncBackupSection()
          } label: {
            Label(L10n.tr("前往同步与备份"), systemImage: "icloud.and.arrow.up")
          }
          .buttonStyle(.secondary(.small))

          Button(L10n.tr("改用独立个人令牌")) {
            updateService.githubTokenSource = .custom
          }
          .buttonStyle(.quiet(.small))

          Spacer()
        }
      }

    case .noActiveBackend:
      VStack(alignment: .leading, spacing: 10) {
        SubStoreBanner(tone: .neutral, systemImage: "server.rack") {
          Text(L10n.tr("当前尚未连接后端，无法读取后端的 GitHub Gist 令牌，建议改用独立个人访问令牌。"))
        }

        HStack(spacing: 8) {
          Button(L10n.tr("改用独立个人令牌")) {
            updateService.githubTokenSource = .custom
          }
          .buttonStyle(.secondary(.small))

          Spacer()
        }
      }
    }
  }

  private var customTokenSourceDetail: some View {
    VStack(alignment: .leading, spacing: 10) {
      if updateService.hasCustomGitHubToken {
        HStack(spacing: 8) {
          if let login = updateService.customTokenLogin, !login.isEmpty {
            StatusPill(
              L10n.tr("已保存 · @%@", login),
              tone: .ok,
              systemImage: "checkmark.shield.fill"
            )
          } else {
            StatusPill(
              L10n.tr("已加密保存至本机保险库"),
              tone: .ok,
              systemImage: "checkmark.shield.fill"
            )
          }

          Spacer(minLength: 8)

          Button(role: .destructive) {
            removeCustomToken()
          } label: {
            Label(L10n.tr("移除"), systemImage: "trash")
          }
          .buttonStyle(.danger(.small))
          .disabled(isCheckingValidation)
          .accessibilityIdentifier("移除独立GitHub令牌按钮")
        }
      }

      HStack(spacing: 6) {
        tokenInputField

        MacChromeIconButton(
          systemImage: isTokenRevealed ? "eye.slash" : "eye",
          help: isTokenRevealed ? L10n.tr("隐藏令牌") : L10n.tr("显示令牌"),
          accessibilityLabel: isTokenRevealed ? L10n.tr("隐藏令牌") : L10n.tr("显示令牌")
        ) {
          isTokenRevealed.toggle()
        }

        MacChromeIconButton(
          systemImage: "doc.on.clipboard",
          help: L10n.tr("从剪贴板粘贴"),
          accessibilityLabel: L10n.tr("从剪贴板粘贴令牌")
        ) {
          pasteTokenFromClipboard()
        }
      }

      HStack(spacing: 8) {
        Button {
          Task { await saveAndVerifyCustomToken() }
        } label: {
          if isCheckingValidation {
            HStack(spacing: 5) {
              ProgressView()
                .controlSize(.small)
                .scaleEffect(0.75)
              Text(L10n.tr("验证中…"))
            }
          } else {
            Label(L10n.tr("保存并验证"), systemImage: "checkmark.shield")
          }
        }
        .buttonStyle(.primary(.small))
        .disabled(
          isCheckingValidation
            || tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        .accessibilityIdentifier("保存并验证GitHub令牌按钮")

        Spacer(minLength: 8)
      }

      Text(
        L10n.tr(
          "支持 Classic PAT（ghp_）与 Fine-grained PAT（github_pat_）。令牌经 AES-GCM 256 加密保存在本机保险库，严禁写入明文偏好、日志或诊断报告。"
        )
      )
      .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
      .foregroundStyle(SubStorePalette.ink3)
      .lineSpacing(2)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var tokenInputField: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    return Group {
      if isTokenRevealed {
        TextField(L10n.tr("粘贴 GitHub 个人访问令牌（ghp_… / github_pat_…）"), text: $tokenDraft)
      } else {
        SecureField(L10n.tr("粘贴 GitHub 个人访问令牌（ghp_… / github_pat_…）"), text: $tokenDraft)
      }
    }
    .textFieldStyle(.plain)
    .autocorrectionDisabled()
    .font(SubStoreTypography.mono(12.5, relativeTo: .subheadline))
    .foregroundStyle(SubStorePalette.ink)
    .padding(.horizontal, 10)
    .frame(maxWidth: .infinity, minHeight: SubStoreMetrics.Size.menuSelectHeight)
    .background(SubStorePalette.app, in: shape)
    .overlay {
      shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
    }
    .accessibilityIdentifier("独立GitHub令牌输入框")
  }

  // MARK: - 实时配额状态卡

  private var rateLimitSection: some View {
    MacSettingsGroup(L10n.tr("API 配额状态")) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 2) {
            Text(L10n.tr("实时配额查询"))
              .font(SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline))
              .foregroundStyle(SubStorePalette.ink)
            Text(L10n.tr("调用 GitHub /rate_limit 接口验证当前身份与配额余量，不消耗核心配额"))
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .foregroundStyle(SubStorePalette.ink3)
          }

          Spacer(minLength: 8)

          Button {
            Task { _ = await updateService.fetchCurrentRateLimit() }
          } label: {
            if isCheckingValidation {
              HStack(spacing: 5) {
                ProgressView()
                  .controlSize(.small)
                  .scaleEffect(0.75)
                Text(L10n.tr("查询中…"))
              }
            } else {
              Label(L10n.tr("查看当前配额"), systemImage: "gauge.with.dots.needle.50percent")
            }
          }
          .buttonStyle(.secondary(.small))
          .disabled(isCheckingValidation)
          .fixedSize()
          .accessibilityIdentifier("查看当前GitHub配额按钮")
        }

        if case .failed(let message) = updateService.tokenValidationState {
          SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
            Text(verbatim: message)
          }
        }

        if let snapshot = displayedRateLimit {
          rateLimitDetailCard(info: snapshot.info, login: snapshot.login)
        } else if !isCheckingValidation {
          Text(L10n.tr("点击「查看当前配额」查看当前验证身份、本小时剩余额度与重置时间。"))
            .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink3)
        }
      }
      .padding(14)
    }
  }

  private func rateLimitDetailCard(
    info: AppUpdateRateLimitInfo,
    login: String?
  ) -> some View {
    let ratio =
      info.limit > 0
      ? min(max(Double(info.remaining) / Double(info.limit), 0), 1)
      : 0
    let quotaTone: SubStoreTone =
      if info.remaining == 0 {
        .bad
      } else if ratio < 0.15 {
        .warn
      } else {
        .ok
      }

    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if let login, !login.isEmpty {
          StatusPill(
            L10n.tr("已登录为 @%@", login),
            tone: .ok,
            systemImage: "person.crop.circle.badge.checkmark"
          )
        } else if info.usedToken {
          StatusPill(
            L10n.tr("令牌有效"),
            tone: .ok,
            systemImage: "checkmark.seal.fill"
          )
        } else {
          StatusPill(
            L10n.tr("匿名访问"),
            tone: .neutral,
            systemImage: "globe"
          )
        }

        Spacer(minLength: 8)

        StatusPill(
          L10n.tr("剩余 %lld / %lld", info.remaining, info.limit),
          tone: quotaTone
        )
      }

      ProgressView(value: ratio, total: 1)
        .progressViewStyle(.linear)

      HStack(spacing: 12) {
        if let resetAt = info.resetAt {
          Text(
            verbatim: L10n.tr(
              "配额重置时间：%@",
              AppUpdateService.formattedResetTime(resetAt)
            )
          )
          .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink2)
        }

        Spacer(minLength: 8)

        if info.usedToken && (login == nil || login?.isEmpty == true) {
          Text(L10n.tr("细粒度令牌无用户信息权限，不影响更新检查"))
            .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
            .foregroundStyle(SubStorePalette.ink3)
        }
      }
    }
    .padding(12)
    .background(
      SubStorePalette.app,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
        .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 底部操作条

  private var footerBar: some View {
    HStack(spacing: 10) {
      Text(verbatim: updateService.tokenStatusSummary)
        .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
        .foregroundStyle(SubStorePalette.ink3)
        .lineLimit(1)
        .truncationMode(.tail)

      Spacer(minLength: 8)

      Button(L10n.tr("完成")) {
        closeSheet()
      }
      .buttonStyle(.primary(.small))
      .keyboardShortcut(.cancelAction)
      .disabled(isCheckingValidation)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 交互操作

  private func saveAndVerifyCustomToken() async {
    let result = await updateService.saveAndVerifyCustomToken(tokenDraft)
    if case .verified(let verified) = result {
      tokenDraft = ""
      isTokenRevealed = false
      didChangeEffectiveConfiguration = true
      let toastTitle: String
      if let login = verified.login, !login.isEmpty {
        toastTitle = L10n.tr("已保存并验证 GitHub 令牌（@%@）", login)
      } else {
        toastTitle = L10n.tr("已保存并验证独立 GitHub 令牌")
      }
      notifications.show(
        title: toastTitle,
        kind: .success,
        channel: "update.githubToken"
      )
    }
  }

  private func removeCustomToken() {
    if updateService.removeCustomGitHubToken() {
      tokenDraft = ""
      didChangeEffectiveConfiguration = true
      notifications.show(
        title: L10n.tr("已移除独立 GitHub 令牌"),
        kind: .success,
        channel: "update.githubToken"
      )
    }
  }

  private func pasteTokenFromClipboard() {
    guard
      let content = ClipboardService.currentString()?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !content.isEmpty
    else {
      notifications.show(
        title: L10n.tr("剪贴板中没有可用的文本"),
        kind: .information,
        channel: "update.githubToken"
      )
      return
    }
    tokenDraft = content
  }

  private func openSyncBackupSection() {
    dismiss()
    if let onOpenSyncSettings {
      onOpenSyncSettings()
    } else {
      updateService.showsUpdateSheet = false
      coordinator.openSettings(sectionID: MacSettingsSection.syncBackup.rawValue)
    }
  }

  private func closeSheet() {
    let shouldNotify = didChangeEffectiveConfiguration
    dismiss()
    if shouldNotify {
      onDidUpdateTokenConfiguration?()
    }
  }
}
