import SwiftUI

/// 左侧边栏左下角「云端同步快捷卡」纯状态模型与时间格式化契约（便于单元测试覆盖）。
nonisolated struct SidebarCloudSyncSummary: Equatable, Sendable {
  let isConfigured: Bool
  let platformTitle: String
  let username: String
  let lastSyncText: String
  let lastSyncFullText: String?
  let isUploading: Bool
  let isDownloading: Bool

  var isBusy: Bool {
    isUploading || isDownloading
  }

  /// 基于 `RemoteSettings`、`SettingsDraft` 与写入状态推导展示摘要。
  static func make(
    settings: RemoteSettings,
    draft: SettingsDraft,
    writeState: SettingsStore.WriteState,
    now: Date = .now,
    timeZone: TimeZone = .current
  ) -> SidebarCloudSyncSummary {
    let trimmedToken = draft.gistToken.trimmingCharacters(in: .whitespacesAndNewlines)
    let isConfigured = !trimmedToken.isEmpty

    let platformTitle =
      draft.syncPlatform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "gitlab"
      ? "GitLab"
      : "GitHub Gist"

    let trimmedUser = draft.githubUser.trimmingCharacters(in: .whitespacesAndNewlines)
    let username = trimmedUser.isEmpty ? L10n.tr("已配置账号") : trimmedUser
    let lastSyncText = formatRelativeSyncDate(settings.syncDate, now: now, timeZone: timeZone)
    let lastSyncFullText = formatFullSyncDate(settings.syncDate, timeZone: timeZone)

    let isUploading: Bool
    let isDownloading: Bool
    if case .submitting(let message) = writeState {
      let lowered = message.lowercased()
      isUploading = message.contains("上传") || lowered.contains("upload")
      isDownloading = message.contains("下载") || lowered.contains("download")
    } else {
      isUploading = false
      isDownloading = false
    }

    return SidebarCloudSyncSummary(
      isConfigured: isConfigured,
      platformTitle: platformTitle,
      username: username,
      lastSyncText: lastSyncText,
      lastSyncFullText: lastSyncFullText,
      isUploading: isUploading,
      isDownloading: isDownloading
    )
  }

  /// 将上次同步时间戳格式化为友好相对文案，无记录时返回「尚未同步」。
  static func formatRelativeSyncDate(
    _ date: Date?,
    now: Date = .now,
    timeZone: TimeZone = .current
  ) -> String {
    guard let date else { return L10n.tr("尚未同步") }
    let elapsed = now.timeIntervalSince(date)
    if elapsed < 60 {
      return L10n.tr("刚刚")
    }
    if elapsed < 3600 {
      let minutes = max(1, Int(elapsed / 60))
      return L10n.tr("%lld 分钟前", minutes)
    }
    if elapsed < 86_400 {
      let hours = max(1, Int(elapsed / 3600))
      return L10n.tr("%lld 小时前", hours)
    }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let components = calendar.dateComponents([.year, .month, .day], from: date, to: now)
    if let years = components.year, years >= 1 {
      return L10n.tr("%lld 年前", years)
    }
    if let months = components.month, months >= 1 {
      return L10n.tr("%lld 个月前", months)
    }
    let days = max(1, components.day ?? Int(elapsed / 86_400))
    return L10n.tr("%lld 天前", days)
  }

  /// 将上次同步时间戳格式化为完整日期时间，供悬浮 Popover 展示。
  static func formatFullSyncDate(_ date: Date?, timeZone: TimeZone = .current) -> String? {
    guard let date else { return nil }
    let formatter = DateFormatter()
    formatter.locale = AppLocalization.currentLocale
    formatter.timeZone = timeZone
    formatter.dateFormat =
      AppLocalization.isEnglish ? "MMM d, yyyy HH:mm:ss" : "yyyy年M月d日 HH:mm:ss"
    return formatter.string(from: date)
  }
}

/// 左侧边栏左下角「云端同步快捷卡」：
/// - 10pt 连续圆角白底发丝小卡，紧贴后端状态栏上方；
/// - 已配置凭据时直接展示平台、用户名、上次同步时间与「上传 / 下载」双按钮；
/// - 未配置时提供简洁引导态，点击「去配置」直达双栏设置弹窗的「同步与备份」分区。
struct SidebarCloudSyncCard: View {
  let store: SettingsStore
  let onOpenSyncSettings: () -> Void
  let onDidDownloadSync: () -> Void

  private enum ActiveConfirm: Identifiable {
    case upload
    case download

    var id: String {
      switch self {
      case .upload: "sidebar-sync-upload"
      case .download: "sidebar-sync-download"
      }
    }
  }

  @State private var activeConfirm: ActiveConfirm?
  @State private var showsTokenStrategyDialog = false
  @State private var isHoveringSyncTime = false
  @State private var showsFullTimePopover = false
  @State private var hoverPopoverTask: Task<Void, Never>?

  private func summary(at now: Date) -> SidebarCloudSyncSummary {
    SidebarCloudSyncSummary.make(
      settings: store.settings,
      draft: store.draft,
      writeState: store.writeState,
      now: now
    )
  }

  private var summary: SidebarCloudSyncSummary {
    summary(at: .now)
  }

  private var isSubmittingAnyWrite: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.banner, style: .continuous)

    Group {
      if summary.isConfigured {
        configuredCard
      } else {
        unconfiguredCard
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 9)
    .frame(maxWidth: .infinity, alignment: .leading)
    .subStoreThemedSurface(
      in: shape,
      solidFill: SubStorePalette.solidCard,
      isMainSheet: false,
      allowsNativeGlass: true
    )
    .accessibilityIdentifier("侧边栏云端同步快捷卡")
    .sheet(item: $activeConfirm) { confirm in
      switch confirm {
      case .upload:
        SubStoreConfirmSheet.attentionConfirm(
          title: L10n.tr("上传备份至云端"),
          headingIcon: "icloud.and.arrow.up.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "icloud.and.arrow.up",
            name: "\(summary.platformTitle) · \(store.draft.gistUpload.title)",
            meta: summary.username
          ),
          reason: L10n.tr("将使用当前后端数据覆盖云端备份快照，请确认同步凭据与编码配置已保存。"),
          confirmTitle: L10n.tr("确认上传"),
          confirmIcon: "icloud.and.arrow.up"
        ) {
          Task {
            _ = await store.uploadSync()
          }
        }
      case .download:
        SubStoreConfirmSheet.destructive(
          title: L10n.tr("从云端下载并覆盖恢复"),
          headingIcon: "icloud.and.arrow.down.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "icloud.and.arrow.down",
            name: L10n.tr("%@ 云端快照", summary.platformTitle),
            meta: L10n.tr("策略：%@", store.draft.gistDownloadTokenStrategy.title)
          ),
          reason: L10n.tr("将从云端拉取备份并覆盖当前后端的全部订阅、文件、产物、分享与设置。"),
          confirmTitle: L10n.tr("确认下载恢复"),
          confirmIcon: "icloud.and.arrow.down"
        ) {
          Task {
            await performDownload(strategy: store.draft.gistDownloadTokenStrategy)
          }
        }
      }
    }
    .confirmationDialog(
      L10n.tr("选择下载备份时的 Token 合并策略"),
      isPresented: $showsTokenStrategyDialog,
      titleVisibility: .visible
    ) {
      Button(L10n.tr("保留本地 Gist Token")) {
        Task { await performDownload(strategy: .keep) }
      }
      Button(L10n.tr("使用远程备份中的 Token"), role: .destructive) {
        Task { await performDownload(strategy: .overwrite) }
      }
      Button(L10n.tr("取消"), role: .cancel) {}
    } message: {
      Text(L10n.tr("下载云端备份将覆盖本地资源配置，请选择如何处理本地与云端的 Gist Token。"))
    }
  }

  private var configuredCard: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 5) {
        Image(systemName: "icloud")
          .font(SubStoreTypography.icon(12.5, .medium))
          .foregroundStyle(SubStorePalette.control)

        Text(verbatim: summary.platformTitle)
          .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)

        Spacer(minLength: 4)

        Text(verbatim: summary.username)
          .font(SubStoreTypography.scaled(10.5, .medium, relativeTo: .caption2))
          .foregroundStyle(SubStorePalette.ink2)
          .lineLimit(1)
          .truncationMode(.tail)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
          )
          .help(summary.username)
      }

      TimelineView(.periodic(from: .now, by: 60)) { timeline in
        let currentSummary = summary(at: timeline.date)
        HStack(spacing: 4) {
          Image(systemName: "clock")
            .font(SubStoreTypography.icon(10.5, .regular))
            .foregroundStyle(
              isHoveringSyncTime && currentSummary.lastSyncFullText != nil
                ? SubStorePalette.ink2 : SubStorePalette.faint
            )

          Text(verbatim: currentSummary.lastSyncText)
            .font(SubStoreTypography.scaled(11, .regular, relativeTo: .caption2))
            .monospacedDigit()
            .foregroundStyle(
              isHoveringSyncTime && currentSummary.lastSyncFullText != nil
                ? SubStorePalette.ink2 : SubStorePalette.ink3
            )
            .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
          isHoveringSyncTime = hovering
          hoverPopoverTask?.cancel()
          guard currentSummary.lastSyncFullText != nil else {
            showsFullTimePopover = false
            return
          }
          if hovering {
            hoverPopoverTask = Task { @MainActor in
              try? await Task.sleep(for: .milliseconds(160))
              guard !Task.isCancelled, isHoveringSyncTime else { return }
              showsFullTimePopover = true
            }
          } else {
            showsFullTimePopover = false
          }
        }
        .onDisappear {
          hoverPopoverTask?.cancel()
          showsFullTimePopover = false
        }
        .popover(isPresented: $showsFullTimePopover, arrowEdge: .top) {
          if let fullTime = currentSummary.lastSyncFullText {
            VStack(alignment: .leading, spacing: 4) {
              Text(L10n.tr("上次云端同步"))
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.ink3)
              Text(verbatim: fullTime)
                .font(SubStoreTypography.facts.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink)
              Text(verbatim: "\(currentSummary.platformTitle) · \(currentSummary.username)")
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.ink3)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .fixedSize()
          }
        }
        .accessibilityLabel(
          Text(
            verbatim: currentSummary.lastSyncFullText.map {
              L10n.tr("上次同步：%@（%@）", currentSummary.lastSyncText, $0)
            } ?? L10n.tr("尚未同步")
          )
        )
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 6) {
        Button {
          activeConfirm = .upload
        } label: {
          HStack(spacing: 4) {
            if summary.isUploading {
              ProgressView()
                .controlSize(.mini)
                .frame(width: 11, height: 11)
            } else {
              Image(systemName: "icloud.and.arrow.up")
                .font(SubStoreTypography.icon(11.5, .medium))
            }
            Text(L10n.tr("上传"))
              .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
          }
          .frame(maxWidth: .infinity)
          .frame(height: 26)
        }
        .buttonStyle(SidebarSyncCardButtonStyle(isPrimary: true))
        .disabled(isSubmittingAnyWrite)
        .help(L10n.tr("将当前后端配置上传至云端备份"))
        .accessibilityIdentifier("侧边栏同步上传按钮")

        Button {
          if store.draft.gistDownloadTokenStrategy == .ask {
            showsTokenStrategyDialog = true
          } else {
            activeConfirm = .download
          }
        } label: {
          HStack(spacing: 4) {
            if summary.isDownloading {
              ProgressView()
                .controlSize(.mini)
                .frame(width: 11, height: 11)
            } else {
              Image(systemName: "icloud.and.arrow.down")
                .font(SubStoreTypography.icon(11.5, .medium))
            }
            Text(L10n.tr("下载"))
              .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
          }
          .frame(maxWidth: .infinity)
          .frame(height: 26)
        }
        .buttonStyle(SidebarSyncCardButtonStyle(isPrimary: false))
        .disabled(isSubmittingAnyWrite)
        .help(L10n.tr("从云端下载备份并覆盖当前后端"))
        .accessibilityIdentifier("侧边栏同步下载按钮")
      }
    }
  }

  private var unconfiguredCard: some View {
    HStack(spacing: 6) {
      Image(systemName: "icloud")
        .font(SubStoreTypography.icon(12.5, .regular))
        .foregroundStyle(SubStorePalette.ink3)

      Text(L10n.tr("云端同步 · 未配置"))
        .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
        .foregroundStyle(SubStorePalette.ink2)
        .lineLimit(1)
        .truncationMode(.tail)

      Spacer(minLength: 4)

      Button(L10n.tr("去配置")) {
        onOpenSyncSettings()
      }
      .font(SubStoreTypography.scaled(11, .medium, relativeTo: .caption2))
      .buttonStyle(SidebarSyncGuideButtonStyle())
      .accessibilityIdentifier("侧边栏同步去配置按钮")
    }
    .frame(minHeight: 24)
  }

  private func performDownload(strategy: GistDownloadTokenStrategy) async {
    let ok = await store.downloadSync(tokenStrategy: strategy)
    if ok {
      onDidDownloadSync()
    }
  }
}

private struct SidebarSyncCardButtonStyle: ButtonStyle {
  let isPrimary: Bool
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    configuration.label
      .foregroundStyle(isPrimary ? SubStorePalette.primaryInk : SubStorePalette.ink)
      .background {
        if isPrimary {
          shape
            .fill(SubStorePalette.primaryBg)
            .overlay {
              shape.strokeBorder(
                SubStorePalette.primaryBorder,
                lineWidth: SubStoreMetrics.Size.hairline
              )
            }
        } else {
          shape
            .fill(configuration.isPressed ? SubStorePalette.hover : SubStorePalette.card)
            .overlay {
              shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
        }
      }
      .contentShape(shape)
      .opacity(configuration.isPressed ? 0.78 : (isEnabled ? 1 : 0.45))
  }
}

private struct SidebarSyncGuideButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    configuration.label
      .foregroundStyle(SubStorePalette.primaryInk)
      .padding(.horizontal, 8)
      .frame(height: 22)
      .background(SubStorePalette.primaryBg, in: shape)
      .overlay {
        shape.strokeBorder(
          SubStorePalette.primaryBorder,
          lineWidth: SubStoreMetrics.Size.hairline
        )
      }
      .contentShape(shape)
      .opacity(configuration.isPressed ? 0.78 : 1)
  }
}
