import SwiftUI

/// 多后端管理视图（可嵌入独立 `Settings` 窗口或作为 `Cmd+Shift+B` 弹窗展示）：
/// - 列表管理已保存后端，支持激活切换、编辑、行内连通性测速（延迟 + 版本）、复制脱敏地址、删除二次确认；
/// - 切换后端后由 `AppState.connectionContextID` + `AppTabStores.bindContext` 自动隔离并刷新缓存，绝不串数据。
struct BackendManagementView: View {
  var presentedInSheet = false

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  @State private var editingProfile: BackendProfile?
  @State private var pendingDeletion: BackendProfile?
  @State private var showsAddBackendSheet = false
  @State private var shouldDismissOuterSheetAfterAdd = false
  @State private var probingProfileIDs = Set<UUID>()
  @State private var probeReports: [UUID: BackendProbeReport] = [:]

  var body: some View {
    Form {
      Section {
        if appState.profiles.isEmpty {
          EmptyStateCard(
            systemImage: "server.rack",
            title: L10n.tr("暂无已保存后端"),
            message: L10n.tr("添加官方或自建 Sub-Store 后端以开始管理订阅、文件与云端同步。"),
            tone: .blue,
            actionTitle: L10n.tr("添加后端"),
            actionSystemImage: "plus"
          ) {
            showsAddBackendSheet = true
          }
          .formBareRow()
        } else {
          ForEach(appState.profiles) { profile in
            backendProfileRow(profile)
          }
        }
      } header: {
        HStack {
          Text(L10n.tr("已保存的后端"))
          Spacer()
          Text(verbatim: L10n.tr("%lld 个实例", appState.profiles.count))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.faint)
            .monospacedDigit()
        }
      } footer: {
        Text(L10n.tr("后端地址与独立分享域名均安全存储在 macOS 系统钥匙串中。切换后端时会自动隔离业务缓存并重新加载。"))
      }

      Section {
        HStack(spacing: 10) {
          Button {
            showsAddBackendSheet = true
          } label: {
            Label(L10n.tr("添加新后端"), systemImage: "plus")
          }
          .buttonStyle(.primary(.regular, fill: true))

          Button {
            refreshCurrentBackendCache()
          } label: {
            Label(L10n.tr("刷新当前缓存"), systemImage: "arrow.clockwise")
          }
          .buttonStyle(.secondary(.regular, fill: true))
          .disabled(appState.currentProfile == nil)
        }
        .formBareRow(top: 4, bottom: 4)
      }
    }
    .deskForm(.compact, bottomMargin: 24)
    .sheet(item: $editingProfile) { profile in
      BackendProfileEditorSheet(profile: profile)
        .environment(appState)
        .environment(notifications)
        .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .sheet(item: $pendingDeletion) { profile in
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("删除后端"),
        subject: SubStoreConfirmSheet.Subject(
          icon: profile.usesInsecureHTTP ? "network" : "server.rack",
          name: profile.name,
          meta: AppState.redactedHostSummary(for: profile.baseURL)
        ),
        reason: L10n.tr("仅删除本机保存的连接与钥匙串凭据，不影响远端服务器数据。"),
        confirmTitle: L10n.tr("确认删除")
      ) {
        appState.removeBackend(profile, notifications: notifications)
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .sheet(
      isPresented: $showsAddBackendSheet,
      onDismiss: {
        if shouldDismissOuterSheetAfterAdd {
          shouldDismissOuterSheetAfterAdd = false
          appState.backendMenu.showsBackendManagement = false
        }
      },
      content: {
        ConnectionSetupView(mode: .addBackend) { _ in
          if presentedInSheet {
            shouldDismissOuterSheetAfterAdd = true
          }
        }
        .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 520, idealHeight: 560)
      }
    )
  }

  private func backendProfileRow(_ profile: BackendProfile) -> some View {
    let isCurrent = appState.currentProfile?.id == profile.id
    let isSwitchingTarget = appState.switchingProfileID == profile.id
    let isProbing = probingProfileIDs.contains(profile.id)
    let report = probeReports[profile.id]
    let redactedAddress = AppState.redactedHostSummary(for: profile.baseURL)

    return HStack(spacing: 12) {
      Button {
        selectBackend(profile)
      } label: {
        HStack(spacing: 12) {
          SubStoreTile(
            systemImage: profile.usesInsecureHTTP ? "network" : "server.rack",
            tone: isCurrent ? .blue : .neutral,
            size: .small
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(verbatim: profile.name)
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)

              if isSwitchingTarget {
                StatusPill(L10n.tr("切换中"), tone: .warn)
              } else if isCurrent {
                StatusPill(L10n.tr("当前"), tone: .ok)
              }

              KindTag(verbatim: profile.usesInsecureHTTP ? "HTTP" : "HTTPS")

              if let report {
                probeBadge(for: report)
              }
            }

            Text(verbatim: redactedAddress)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
              .truncationMode(.middle)
          }

          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      HStack(spacing: 6) {
        Button {
          runProbe(for: profile)
        } label: {
          if isProbing {
            ProgressView()
              .controlSize(.small)
              .frame(width: 14, height: 14)
          } else {
            Image(systemName: "bolt.horizontal.circle")
              .font(SubStoreTypography.icon(14, .medium))
          }
        }
        .buttonStyle(.quiet(.small))
        .disabled(isProbing)
        .help(L10n.tr("测试连通性"))

        Button {
          ClipboardService.copy(redactedAddress)
          notifications.show(
            title: L10n.tr("已复制脱敏地址（%@）", redactedAddress),
            kind: .success,
            channel: "backend.copy"
          )
        } label: {
          Image(systemName: "doc.on.doc")
            .font(SubStoreTypography.icon(13, .medium))
        }
        .buttonStyle(.quiet(.small))
        .help(L10n.tr("复制脱敏地址"))

        Button {
          editingProfile = profile
        } label: {
          Image(systemName: "slider.horizontal.3")
            .font(SubStoreTypography.icon(13, .medium))
        }
        .buttonStyle(.quiet(.small))
        .help(L10n.tr("编辑后端"))
        .accessibilityLabel(L10n.tr("编辑 %@", profile.name))

        Button {
          pendingDeletion = profile
        } label: {
          Image(systemName: "trash")
            .font(SubStoreTypography.icon(13, .medium))
        }
        .buttonStyle(.danger(.small))
        .help(L10n.tr("删除后端"))
      }
    }
    .padding(.vertical, 3)
    .contextMenu {
      Button(L10n.tr("切换至此后端"), systemImage: "checkmark.circle") {
        selectBackend(profile)
      }
      Button(L10n.tr("测试连通性"), systemImage: "bolt.horizontal.circle") {
        runProbe(for: profile)
      }
      Button(L10n.tr("复制脱敏地址"), systemImage: "doc.on.doc") {
        ClipboardService.copy(redactedAddress)
        notifications.show(
          title: L10n.tr("已复制脱敏地址（%@）", redactedAddress),
          kind: .success,
          channel: "backend.copy"
        )
      }
      Button(L10n.tr("编辑详情"), systemImage: "pencil") {
        editingProfile = profile
      }
      Divider()
      Button(L10n.tr("删除后端"), systemImage: "trash", role: .destructive) {
        pendingDeletion = profile
      }
    }
  }

  @ViewBuilder
  private func probeBadge(for report: BackendProbeReport) -> some View {
    switch report.result {
    case .succeeded(let env):
      let version = env.version.map { " v\($0)" } ?? ""
      StatusPill(
        Text(verbatim: "\(env.backend)\(version) · \(report.latencyMilliseconds)ms"),
        tone: report.latencyMilliseconds < 300 ? .ok : .warn
      )
    case .failed:
      StatusPill(L10n.tr("不可达"), tone: .bad)
    }
  }

  private func selectBackend(_ profile: BackendProfile) {
    let isAlreadyCurrent =
      appState.currentProfile?.id == profile.id
      && appState.phase == .connected
      && !appState.isSwitchingBackend
    if !isAlreadyCurrent {
      appState.switchBackend(to: profile, notifications: notifications)
    }
    if presentedInSheet {
      appState.backendMenu.showsBackendManagement = false
    }
  }

  private func runProbe(for profile: BackendProfile) {
    guard !probingProfileIDs.contains(profile.id) else { return }
    probingProfileIDs.insert(profile.id)
    Task { @MainActor in
      let report = await appState.testBackendDetailed(profile)
      probingProfileIDs.remove(profile.id)
      probeReports[profile.id] = report
      switch report.result {
      case .succeeded(let env):
        let version = env.version.map { " v\($0)" } ?? ""
        notifications.show(
          title: L10n.tr(
            "%@ 连接正常（%@%@，%lld ms）",
            profile.name,
            env.backend,
            version,
            report.latencyMilliseconds
          ),
          kind: .success,
          channel: "backend.probe"
        )
      case .failed(let message):
        notifications.show(
          title: L10n.tr("%@ 连接失败：%@", profile.name, message),
          kind: .error,
          channel: "backend.probe"
        )
      }
    }
  }

  private func refreshCurrentBackendCache() {
    notifications.show(
      title: L10n.tr("正在刷新后端缓存…"),
      kind: .progress,
      channel: "backend.cache"
    )
    Task { @MainActor in
      do {
        try await appState.refreshBackendCache()
        syncBus.notifyAllChanged()
        notifications.show(
          title: L10n.tr("后端缓存已刷新"),
          kind: .success,
          channel: "backend.cache"
        )
      } catch {
        notifications.show(
          title: L10n.tr("刷新缓存失败：%@", error.localizedDescription),
          kind: .error,
          channel: "backend.cache"
        )
      }
    }
  }
}

// MARK: - 编辑后端弹窗

struct BackendProfileEditorSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications

  let profile: BackendProfile

  @State private var name: String
  @State private var address: String
  @State private var shareBaseAddress: String
  @State private var errorMessage: String?
  @State private var probeReport: BackendProbeReport?
  @State private var isTesting = false
  @State private var showsDeleteConfirmation = false

  init(profile: BackendProfile) {
    self.profile = profile
    _name = State(initialValue: profile.name)
    _address = State(initialValue: profile.baseURL.absoluteString)
    _shareBaseAddress = State(initialValue: profile.shareBaseURL?.absoluteString ?? "")
  }

  private var magicPathPreview: MagicPathPreview? {
    try? MagicPathContract.preview(for: address)
  }

  private var magicPathValue: String {
    (try? BackendProfile.magicPath(from: address)) ?? address
  }

  private var redactedSummary: String {
    if let url = try? BackendProfile.normalizedURL(from: address) {
      return AppState.redactedHostSummary(for: url)
    }
    return AppState.redactedHostSummary(for: profile.baseURL)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(L10n.tr("编辑后端"))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Spacer()
        Button(L10n.tr("取消")) { dismiss() }
          .buttonStyle(.quiet(.small))
          .keyboardShortcut(.cancelAction)
        Button(L10n.tr("保存")) {
          saveProfile()
        }
        .buttonStyle(.primary(.small))
        .keyboardShortcut(.defaultAction)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      Form {
        Section(L10n.tr("基本配置")) {
          LabeledContent(L10n.tr("名称")) {
            TextField(L10n.tr("后端名称"), text: $name)
              .textFieldStyle(.roundedBorder)
              .frame(maxWidth: 320)
          }
          LabeledContent(L10n.tr("API 地址")) {
            TextField("https://host/magic-path", text: $address)
              .textFieldStyle(.roundedBorder)
              .autocorrectionDisabled()
              .frame(maxWidth: 320)
          }
          LabeledContent(L10n.tr("分享域名")) {
            TextField(L10n.tr("shareBaseUrl（可选）"), text: $shareBaseAddress)
              .textFieldStyle(.roundedBorder)
              .autocorrectionDisabled()
              .frame(maxWidth: 320)
          }
        }

        if let preview = magicPathPreview {
          Section(L10n.tr("Magic Path 实时解析")) {
            LabeledContent(L10n.tr("识别类型")) {
              KindTag(verbatim: preview.type.title)
            }
            LabeledContent(L10n.tr("规范化地址")) {
              Text(verbatim: preview.url.absoluteString)
                .font(SubStoreTypography.code)
                .foregroundStyle(SubStorePalette.ink2)
                .textSelection(.enabled)
            }
            LabeledContent("Magic Path") {
              HStack(spacing: 8) {
                Text(verbatim: magicPathValue)
                  .font(SubStoreTypography.code)
                  .foregroundStyle(SubStorePalette.ink2)
                  .lineLimit(1)
                  .truncationMode(.middle)
                Button(L10n.tr("复制")) {
                  ClipboardService.copy(magicPathValue)
                  notifications.show(
                    title: L10n.tr("Magic Path 已复制"), kind: .success, channel: "backend.copy")
                }
                .buttonStyle(.quiet(.small))
              }
            }
          }
        }

        Section(L10n.tr("连通性探测与脱敏信息")) {
          HStack(spacing: 10) {
            Button {
              testConnection()
            } label: {
              if isTesting {
                HStack(spacing: 6) {
                  ProgressView()
                    .controlSize(.small)
                  Text(L10n.tr("探测中…"))
                }
              } else {
                Label(L10n.tr("测试连通性"), systemImage: "bolt.horizontal.circle")
              }
            }
            .buttonStyle(.secondary(.small))
            .disabled(isTesting)

            Button {
              ClipboardService.copy(redactedSummary)
              notifications.show(
                title: L10n.tr("已复制脱敏地址"),
                kind: .success,
                channel: "backend.copy"
              )
            } label: {
              Label(L10n.tr("复制脱敏地址"), systemImage: "doc.on.doc")
            }
            .buttonStyle(.quiet(.small))

            Spacer()

            Button(L10n.tr("删除此后端"), role: .destructive) {
              showsDeleteConfirmation = true
            }
            .buttonStyle(.danger(.small))
          }

          if let probeReport {
            switch probeReport.result {
            case .succeeded(let env):
              let version = env.version.map { " v\($0)" } ?? ""
              SubStoreBanner(tone: .ok, systemImage: "checkmark.circle.fill") {
                Text(
                  verbatim: L10n.tr(
                    "连接成功：%@%@ · 延迟 %lld ms",
                    env.backend,
                    version,
                    probeReport.latencyMilliseconds
                  ))
              }
            case .failed(let message):
              SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
                Text(
                  verbatim: L10n.tr(
                    "连接失败（%lld ms）：%@",
                    probeReport.latencyMilliseconds,
                    message
                  ))
              }
            }
          }
        }

        if let errorMessage {
          Section {
            SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
              Text(verbatim: errorMessage)
            }
            .formBareRow()
          }
        }
      }
      .deskForm(.compact, bottomMargin: 20)
    }
    .frame(minWidth: 520, idealWidth: 560, minHeight: 460, idealHeight: 500)
    .background(SubStorePalette.desk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 14)
    }
    .sheet(isPresented: $showsDeleteConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("删除后端"),
        subject: SubStoreConfirmSheet.Subject(
          icon: profile.usesInsecureHTTP ? "network" : "server.rack",
          name: profile.name,
          meta: AppState.redactedHostSummary(for: profile.baseURL)
        ),
        reason: L10n.tr("仅删除本机保存的连接与钥匙串凭据，不影响远端服务器数据。"),
        confirmTitle: L10n.tr("确认删除")
      ) {
        appState.removeBackend(profile, notifications: notifications)
        dismiss()
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
  }

  private func saveProfile() {
    let resolvedAddress = magicPathPreview?.url.absoluteString ?? address
    errorMessage = appState.updateBackend(
      profile,
      name: name,
      address: resolvedAddress,
      shareBaseAddress: shareBaseAddress
    )
    if errorMessage == nil {
      notifications.show(
        title: L10n.tr("后端配置已更新"),
        kind: .success,
        channel: "backend.edit"
      )
      dismiss()
    }
  }

  private func testConnection() {
    isTesting = true
    probeReport = nil
    Task { @MainActor in
      do {
        let resolvedURL: URL
        if let preview = magicPathPreview {
          resolvedURL = preview.url
        } else {
          resolvedURL = try BackendProfile.normalizedURL(from: address)
        }
        let candidate = BackendProfile(
          id: profile.id,
          name: name,
          baseURL: resolvedURL,
          shareBaseURL: nil,
          createdAt: profile.createdAt
        )
        probeReport = await appState.testBackendDetailed(candidate)
      } catch {
        probeReport = BackendProbeReport(
          result: .failed(error.localizedDescription),
          latencyMilliseconds: 1
        )
      }
      isTesting = false
    }
  }
}
