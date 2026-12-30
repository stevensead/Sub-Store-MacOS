import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 3.5 全局标签管理设置页（当前后端作用域）

struct MacTagsSettingsPane: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores
  @Environment(ResourceSyncBus.self) private var syncBus

  let store: SettingsStore
  let scopedProfile: BackendProfile?
  let searchResult: MacSettingsSearchResult

  @State private var showsTagManager = false

  private var isActiveBackend: Bool {
    guard let scopedProfile else { return false }
    return scopedProfile.id == appState.currentProfile?.id
  }

  private var supportsTagsAPI: Bool {
    appState.environment?.supportsTags ?? false
  }

  private var includeShares: Bool {
    (appState.environment?.supportsShare ?? false) || !tabStores.shares.shares.isEmpty
  }

  private var summaries: [TagSummaryItem] {
    tabStores.buildGlobalTagSummaries(includeShares: includeShares)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.tags.title,
        subtitle: MacSettingsSection.tags.subtitle
      )

      MacSettingsBackendLoadBanner(store: store, scopedProfile: scopedProfile)

      if let scopedProfile, !isActiveBackend {
        SubStoreBanner(tone: .warn, systemImage: "arrow.left.arrow.right") {
          HStack(spacing: 10) {
            Text(
              L10n.tr(
                "全局标签管理作用于当前活跃后端，请先切换至「%@」或切回当前后端后再操作。",
                scopedProfile.name
              )
            )
            Spacer(minLength: 4)
            Button(L10n.tr("切换至此后端")) {
              appState.switchBackend(to: scopedProfile, notifications: notifications)
            }
            .buttonStyle(.secondary(.small))
            .fixedSize()
          }
        }
      }

      MacSettingsGroup(
        L10n.tr("全局标签中心"),
        footnote: L10n.tr("支持跨模块计数统计、新建标签、独立多选合并、重命名与删除，并同步所有工作区与未关闭编辑器草稿。")
      ) {
        MacSettingsRow(
          id: "tags.manage",
          title: L10n.tr("打开全局标签管理器"),
          description: L10n.tr(
            "当前已统计 %lld 个标签（含 %lld 个自定义标签）", summaries.count, store.customTags.count),
          highlighted: searchResult.matchesItem("tags.manage")
        ) {
          Button {
            showsTagManager = true
          } label: {
            Label(L10n.tr("管理标签…"), systemImage: "slider.horizontal.3")
          }
          .buttonStyle(.primary(.small))
          .disabled(!isActiveBackend || scopedProfile == nil)
          .accessibilityIdentifier("打开全局标签管理器按钮")
        }

        MacSettingsRow(
          title: L10n.tr("后端标签接口模式"),
          description: supportsTagsAPI
            ? L10n.tr("当前后端支持 /api/tags 原子变更、影响预览与乐观并发校验")
            : L10n.tr("当前后端版本较旧，将自动使用兼容模式逐条更新资源并持久化排序")
        ) {
          StatusPill(
            supportsTagsAPI ? L10n.tr("原子接口") : L10n.tr("兼容模式"),
            tone: supportsTagsAPI ? .ok : .warn
          )
        }
      }

      MacSettingsGroup(
        L10n.tr("全局排序"),
        footnote: L10n.tr("全局标签顺序保存在后端设置中，订阅、文件、同步产物、分享与归档列表统一遵循该顺序。")
      ) {
        MacSettingsRow(
          id: "tags.order",
          title: L10n.tr("全局标签显示顺序"),
          description: store.tagOrder.isEmpty
            ? L10n.tr("当前使用默认首次出现顺序，可在标签管理器中拖拽自定义")
            : L10n.tr("已自定义 %lld 个标签的全局顺序", store.tagOrder.count),
          highlighted: searchResult.matchesItem("tags.order")
        ) {
          Button(L10n.tr("调整排序…")) {
            showsTagManager = true
          }
          .buttonStyle(.secondary(.small))
          .disabled(!isActiveBackend || scopedProfile == nil)
        }

        if !store.tagOrder.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
              ForEach(store.tagOrder.prefix(16), id: \.self) { tag in
                KindTag(verbatim: tag)
              }
              if store.tagOrder.count > 16 {
                KindTag(verbatim: "+\(store.tagOrder.count - 16)")
              }
            }
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .task(id: "\(appState.connectionContextID.uuidString)-\(supportsTagsAPI)-\(includeShares)") {
      guard isActiveBackend else { return }
      await tabStores.ensureLoadedForTagManagement(includeShares: includeShares)
      if supportsTagsAPI, let baseURL = appState.currentProfile?.baseURL {
        let expectedProfileID = appState.currentProfile?.id
        if let summary = try? await TagService(client: appState.apiClient).getSummary(
          baseURL: baseURL
        ),
          appState.currentProfile?.id == expectedProfileID
        {
          tabStores.settings.setTagOrderLocal(summary.tagOrder)
          tabStores.settings.setCustomTagsLocal(summary.customTags)
        }
      }
    }
    .sheet(isPresented: $showsTagManager) {
      TagManagerSheet()
        .environment(appState)
        .environment(preferences)
        .environment(notifications)
        .environment(tabStores)
        .environment(syncBus)
    }
  }
}

// MARK: - 4. 同步与备份设置页（当前后端作用域）

struct MacSyncBackupSettingsPane: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let store: SettingsStore
  let scopedProfile: BackendProfile?
  let searchResult: MacSettingsSearchResult
  var incomingBackupURL: URL?
  var onConsumeIncomingBackup: (() -> Void)?

  private enum SyncPlatformOption: String, CaseIterable, Identifiable {
    case github
    case gitlab

    var id: Self { self }

    var title: String {
      switch self {
      case .github: "GitHub Gist"
      case .gitlab: "GitLab Snippet"
      }
    }
  }

  private enum ConfirmSheet: Identifiable {
    case uploadGist
    case downloadGist
    case restoreLocal(LocalBackupCandidate)

    var id: String {
      switch self {
      case .uploadGist: "upload-gist"
      case .downloadGist: "download-gist"
      case .restoreLocal(let candidate): "restore-local-\(candidate.id.uuidString)"
      }
    }
  }

  private struct LocalBackupCandidate: Identifiable {
    let id = UUID()
    let filename: String
    let byteCount: Int
    let data: Data
  }

  @State private var draft = SettingsDraft()
  @State private var showsAgeKeyHelper = false
  @State private var confirmSheet: ConfirmSheet?
  @State private var showsTokenStrategyDialog = false
  @State private var localBackupError: String?

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  private var isLoadingSettings: Bool {
    scopedProfile != nil && (store.loadState == .idle || store.loadState == .loading)
  }

  private var syncPlatformBinding: Binding<SyncPlatformOption> {
    Binding(
      get: { draft.syncPlatform.lowercased() == "gitlab" ? .gitlab : .github },
      set: { draft.syncPlatform = $0.rawValue }
    )
  }

  private var lastSyncSummary: String {
    if let syncDate = store.settings.syncDate {
      return L10n.tr("上次云端同步：%@", syncDate.formatted(date: .abbreviated, time: .shortened))
    }
    return L10n.tr("尚未记录云端同步时间")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.syncBackup.title,
        subtitle: MacSettingsSection.syncBackup.subtitle
      )

      ZStack(alignment: .topLeading) {
        if isLoadingSettings {
          MacSettingsSkeletonView(
            groupRowCounts: [1, 1, 4, 3],
            showsFooter: true,
            accessibilityLabelText: L10n.tr("正在加载同步与备份配置")
          )
          .transition(.opacity)
        } else {
          VStack(alignment: .leading, spacing: 20) {
            MacSettingsBackendLoadBanner(store: store, scopedProfile: scopedProfile)

            MacSettingsGroup(
              L10n.tr("本地全量备份"),
              footnote: L10n.tr("导出包含所选后端全部订阅、文件、产物、分享、归档与设置的完整 JSON 快照。")
            ) {
              MacSettingsRow(
                id: "sync.localBackup",
                title: L10n.tr("原生 JSON 快照备份与恢复"),
                description: L10n.tr("使用系统保存/打开面板导出本地文件，或从本地 JSON / Base64 备份恢复"),
                highlighted: searchResult.matchesItem("sync.localBackup")
              ) {
                HStack(spacing: 8) {
                  Button {
                    Task { await exportLocalBackup() }
                  } label: {
                    Label(L10n.tr("导出备份"), systemImage: "square.and.arrow.up")
                  }
                  .buttonStyle(.secondary(.small))
                  .disabled(isSubmitting || scopedProfile == nil)
                  .accessibilityIdentifier("导出本地全量备份")

                  Button {
                    openLocalBackupPanel()
                  } label: {
                    Label(L10n.tr("从文件恢复"), systemImage: "square.and.arrow.down")
                  }
                  .buttonStyle(.secondary(.small))
                  .disabled(isSubmitting || scopedProfile == nil)
                  .accessibilityIdentifier("恢复本地全量备份")
                }
              }
            }

            MacSettingsGroup(
              L10n.tr("云端同步操作"),
              footnote: L10n.tr("执行上传或下载前，请先填写并保存下方同步凭据配置。")
            ) {
              MacSettingsRow(
                id: "sync.gistActions",
                title: L10n.tr("GitHub Gist / GitLab Snippet 同步"),
                description: lastSyncSummary,
                highlighted: searchResult.matchesItem("sync.gistActions")
              ) {
                HStack(spacing: 6) {
                  Button {
                    confirmSheet = .uploadGist
                  } label: {
                    Label(L10n.tr("上传备份"), systemImage: "icloud.and.arrow.up")
                  }
                  .buttonStyle(.primary(.small))
                  .disabled(isSubmitting || draft.gistToken.isEmpty)
                  .accessibilityIdentifier("上传Gist备份")

                  Button {
                    if draft.gistDownloadTokenStrategy == .ask {
                      showsTokenStrategyDialog = true
                    } else {
                      confirmSheet = .downloadGist
                    }
                  } label: {
                    Label(L10n.tr("下载恢复"), systemImage: "icloud.and.arrow.down")
                  }
                  .buttonStyle(.secondary(.small))
                  .disabled(isSubmitting || draft.gistToken.isEmpty)
                  .accessibilityIdentifier("下载Gist备份")
                }
              }
            }

            MacSettingsGroup(L10n.tr("同步账号与凭据")) {
              MacSettingsRow(
                id: "sync.credentials",
                title: L10n.tr("同步平台"),
                description: L10n.tr("选择云端配置存储服务商"),
                highlighted: searchResult.matchesItem("sync.credentials")
              ) {
                SubStoreMenuSelect(
                  selection: syncPlatformBinding,
                  options: SyncPlatformOption.allCases,
                  minWidth: 168,
                  label: \.title
                )
              }

              MacSettingsRow(
                title: L10n.tr("GitHub / GitLab 用户名"),
                description: L10n.tr("用于定位云端 Gist / Snippet 归属账号")
              ) {
                MacSettingsInputField(
                  placeholder: L10n.tr("例如 sub-store-user"),
                  text: $draft.githubUser,
                  width: 220
                )
              }

              MacSettingsRow(
                title: "Gist / Snippet Token",
                description: L10n.tr("需具备 Gist / Snippet 读写权限，同步保存至系统钥匙串")
              ) {
                MacSettingsInputField(
                  placeholder: "ghp_… / glpat-…",
                  text: $draft.gistToken,
                  isSecure: true,
                  isMonospaced: true,
                  width: 220
                )
                .accessibilityIdentifier("Gist Token")
              }

              MacSettingsRow(
                title: L10n.tr("上传编码方式"),
                description: L10n.tr("支持明文、Base64 或 age 端到端加密上传")
              ) {
                SubStoreMenuSelect(
                  selection: $draft.gistUpload,
                  options: GistUploadMode.allCases,
                  minWidth: 168,
                  label: \.title
                )
              }

              MacSettingsRow(
                title: L10n.tr("下载 Token 策略"),
                description: L10n.tr("从云端恢复备份时如何处理本地与远端 Token")
              ) {
                SubStoreMenuSelect(
                  selection: $draft.gistDownloadTokenStrategy,
                  options: GistDownloadTokenStrategy.allCases,
                  minWidth: 168,
                  label: \.title
                )
              }

              if draft.gistUpload == .age {
                MacSettingsRow(
                  title: L10n.tr("age 解密私钥"),
                  description: L10n.tr("私钥仅同步至后端设置与本机钥匙串，不写入日志")
                ) {
                  HStack(spacing: 6) {
                    MacSettingsInputField(
                      placeholder: "AGE-SECRET-KEY-…",
                      text: $draft.ageSecretKey,
                      isSecure: true,
                      isMonospaced: true,
                      width: 196
                    )
                    Button(L10n.tr("密钥助手")) {
                      showsAgeKeyHelper = true
                    }
                    .buttonStyle(.secondary(.small))
                    .accessibilityIdentifier("打开 age 密钥助手")
                  }
                }
              }
            }

            MacSettingsGroup(L10n.tr("API 与加速代理")) {
              MacSettingsRow(
                id: "sync.apiProxy",
                title: "GitHub API URL",
                description: L10n.tr("默认 https://api.github.com，可替换为自建反代地址"),
                highlighted: searchResult.matchesItem("sync.apiProxy")
              ) {
                MacSettingsInputField(
                  placeholder: "https://api.github.com",
                  text: $draft.githubApiURL,
                  isMonospaced: true,
                  width: 230
                )
              }

              MacSettingsRow(
                title: L10n.tr("API 超时（毫秒）"),
                description: L10n.tr("云端同步接口请求超时上限")
              ) {
                MacSettingsInputField(
                  placeholder: "15000",
                  text: $draft.githubAPITimeout,
                  alignment: .trailing,
                  width: 120
                )
              }

              MacSettingsRow(
                title: L10n.tr("Artifact 同步批次"),
                description: L10n.tr("单次批量上传同步产物的并发批大小")
              ) {
                MacSettingsInputField(
                  placeholder: "5",
                  text: $draft.artifactSyncBatchSize,
                  alignment: .trailing,
                  width: 120
                )
              }

              MacSettingsRow(
                title: L10n.tr("GitHub Proxy（可选）"),
                description: L10n.tr("用于加速访问 GitHub 原始资源的镜像前缀")
              ) {
                MacSettingsInputField(
                  placeholder: "https://mirror.example.com",
                  text: $draft.githubProxy,
                  isMonospaced: true,
                  width: 230
                )
              }

              MacSettingsRow(
                title: L10n.tr("Proxy 匹配正则（可选）"),
                description: L10n.tr("仅对匹配该正则的地址启用加速代理")
              ) {
                MacSettingsInputField(
                  placeholder: #"raw\.githubusercontent\.com"#,
                  text: $draft.githubProxyRegex,
                  isMonospaced: true,
                  width: 230
                )
              }
            }

            MacSettingsActionFooter(
              statusText: draft.isGitHubValid
                ? L10n.tr("凭据与网络参数校验通过")
                : L10n.tr("请检查超时、批次、API URL 或 age 私钥"),
              isWarning: !draft.isGitHubValid,
              buttonTitle: L10n.tr("保存同步配置"),
              isSubmitting: isSubmitting,
              isDisabled: !draft.isGitHubValid || scopedProfile == nil,
              accessibilityIdentifier: "保存 GitHub 配置"
            ) {
              Task { _ = await store.saveGitHub(draft) }
            }
          }
          .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .sheet(isPresented: $showsAgeKeyHelper) {
      AgeKeyHelperSheet(value: $draft.ageSecretKey, mode: .secretKey)
        .environment(appState)
        .environment(notifications)
        .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .sheet(item: $confirmSheet) { sheet in
      Group {
        switch sheet {
        case .uploadGist:
          SubStoreConfirmSheet.attentionConfirm(
            title: L10n.tr("上传备份至云端"),
            headingIcon: "icloud.and.arrow.up.fill",
            subject: SubStoreConfirmSheet.Subject(
              icon: "icloud.and.arrow.up",
              name: "\(syncPlatformBinding.wrappedValue.title) · \(draft.gistUpload.title)",
              meta: draft.githubUser.isEmpty ? L10n.tr("当前已配置账号") : draft.githubUser
            ),
            reason: L10n.tr("将使用当前所选后端数据覆盖云端备份快照，请确认已保存最新的 Token 与编码设置。"),
            confirmTitle: L10n.tr("确认上传"),
            confirmIcon: "icloud.and.arrow.up"
          ) {
            Task { await store.syncGist(action: .upload) }
          }
        case .downloadGist:
          SubStoreConfirmSheet.destructive(
            title: L10n.tr("从云端下载并覆盖恢复"),
            headingIcon: "icloud.and.arrow.down.fill",
            subject: SubStoreConfirmSheet.Subject(
              icon: "icloud.and.arrow.down",
              name: L10n.tr("%@ 云端快照", syncPlatformBinding.wrappedValue.title),
              meta: L10n.tr("策略：%@", draft.gistDownloadTokenStrategy.title)
            ),
            reason: L10n.tr("将从云端拉取备份并覆盖所选后端的全部资源与配置，建议先导出本地备份。"),
            confirmTitle: L10n.tr("确认下载恢复"),
            confirmIcon: "icloud.and.arrow.down"
          ) {
            Task { await performDownloadGist(strategy: draft.gistDownloadTokenStrategy) }
          }
        case .restoreLocal(let candidate):
          SubStoreConfirmSheet.destructive(
            title: L10n.tr("从本地备份恢复后端数据"),
            headingIcon: "externaldrive.badge.checkmark",
            subject: SubStoreConfirmSheet.Subject(
              icon: "doc.text",
              name: candidate.filename,
              meta: ByteCountFormatter.string(
                fromByteCount: Int64(candidate.byteCount),
                countStyle: .file
              )
            ),
            reason: L10n.tr("恢复将覆盖所选后端的全部订阅、文件、产物、分享、归档与设置，此操作无法撤销。"),
            confirmTitle: L10n.tr("确认恢复"),
            confirmIcon: "arrow.uturn.backward"
          ) {
            Task {
              if await store.restoreBackup(data: candidate.data) {
                await store.load(force: true)
                if scopedProfile?.id == appState.currentProfile?.id {
                  syncBus.notifyAllChanged()
                }
              }
            }
          }
        }
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .confirmationDialog(
      L10n.tr("选择下载备份时的 Token 合并策略"),
      isPresented: $showsTokenStrategyDialog,
      titleVisibility: .visible
    ) {
      Button(L10n.tr("保留本地 Gist Token")) {
        Task { await performDownloadGist(strategy: .keep) }
      }
      Button(L10n.tr("使用远程备份中的 Token"), role: .destructive) {
        Task { await performDownloadGist(strategy: .overwrite) }
      }
      Button(L10n.tr("取消"), role: .cancel) {}
    } message: {
      Text(L10n.tr("下载云端备份将覆盖本地资源配置，请选择如何处理本地与云端的 Gist Token。"))
    }
    .alert(
      L10n.tr("无法读取本地备份"),
      isPresented: Binding(
        get: { localBackupError != nil },
        set: { if !$0 { localBackupError = nil } }
      )
    ) {
      Button(L10n.tr("好")) { localBackupError = nil }
    } message: {
      Text(localBackupError ?? "")
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
    .onChange(of: incomingBackupURL, initial: true) { _, url in
      guard let url else { return }
      prepareLocalBackupRestore(from: url)
      onConsumeIncomingBackup?()
    }
  }

  private func performDownloadGist(strategy: GistDownloadTokenStrategy) async {
    await store.syncGist(action: .download, tokenStrategy: strategy)
    if case .succeeded = store.writeState, scopedProfile?.id == appState.currentProfile?.id {
      syncBus.notifyAllChanged()
    }
  }

  private func exportLocalBackup() async {
    guard let payload = await store.exportBackupPayload() else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = payload.filename
    panel.title = L10n.tr("导出 Sub-Store 本地全量备份")
    panel.message = L10n.tr("备份包含当前所选后端的全部订阅、文件、产物、分享、归档与设置")
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try payload.data.write(to: destination, options: .atomic)
      notifications.show(
        title: L10n.tr("已导出本地备份至 %@", destination.lastPathComponent),
        kind: .success,
        channel: "settings.backup.export"
      )
    } catch {
      localBackupError = L10n.tr("写入备份文件失败：%@", error.localizedDescription)
    }
  }

  private func openLocalBackupPanel() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json, .plainText]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.title = L10n.tr("选择 Sub-Store 备份文件")
    panel.message = L10n.tr("支持完整 JSON 或 Base64 编码的 Sub-Store 备份文件（上限 20 MB）")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    prepareLocalBackupRestore(from: url)
  }

  private func prepareLocalBackupRestore(from url: URL) {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let data = try Data(contentsOf: url)
      guard !data.isEmpty else {
        localBackupError = L10n.tr("所选备份文件为空")
        return
      }
      confirmSheet = .restoreLocal(
        LocalBackupCandidate(
          filename: url.lastPathComponent,
          byteCount: data.count,
          data: data
        )
      )
    } catch {
      localBackupError = L10n.tr("读取文件失败：%@", error.localizedDescription)
    }
  }
}

// MARK: - 5. 请求与网络设置页（当前后端作用域）

struct MacRequestNetworkSettingsPane: View {
  let store: SettingsStore
  let scopedProfile: BackendProfile?
  let searchResult: MacSettingsSearchResult

  @State private var draft = SettingsDraft()

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  private var isLoadingSettings: Bool {
    scopedProfile != nil && (store.loadState == .idle || store.loadState == .loading)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.requestNetwork.title,
        subtitle: MacSettingsSection.requestNetwork.subtitle
      )

      ZStack(alignment: .topLeading) {
        if isLoadingSettings {
          MacSettingsSkeletonView(
            groupRowCounts: [4, 2],
            showsFooter: true,
            accessibilityLabelText: L10n.tr("正在加载请求与网络配置")
          )
          .transition(.opacity)
        } else {
          VStack(alignment: .leading, spacing: 20) {
            MacSettingsBackendLoadBanner(store: store, scopedProfile: scopedProfile)

            MacSettingsGroup(L10n.tr("默认网络参数")) {
              MacSettingsRow(
                id: "request.proxy",
                title: L10n.tr("默认代理 / 策略"),
                description: L10n.tr("后端拉取远程订阅与文件时默认使用的代理或策略名"),
                highlighted: searchResult.matchesItem("request.proxy")
              ) {
                MacSettingsInputField(
                  placeholder: L10n.tr("例如 DIRECT（可选）"),
                  text: $draft.defaultProxy,
                  width: 230
                )
              }

              MacSettingsRow(
                id: "request.userAgent",
                title: L10n.tr("默认 User-Agent"),
                description: L10n.tr("拉取外部订阅源时发送的全局默认 User-Agent"),
                highlighted: searchResult.matchesItem("request.userAgent")
              ) {
                MacSettingsInputField(
                  placeholder: L10n.tr("例如 clash.meta（可选）"),
                  text: $draft.defaultUserAgent,
                  width: 230
                )
              }

              MacSettingsRow(
                title: L10n.tr("默认流量 User-Agent"),
                description: L10n.tr("查询订阅流量响应头时专用 User-Agent（可选）"),
                highlighted: searchResult.matchesItem("request.userAgent")
              ) {
                MacSettingsInputField(
                  placeholder: L10n.tr("查询流量专用 UA（可选）"),
                  text: $draft.defaultFlowUserAgent,
                  width: 230
                )
              }

              MacSettingsRow(
                id: "request.timeout",
                title: L10n.tr("默认请求超时（毫秒）"),
                description: L10n.tr("单次外部网络请求的超时上限"),
                highlighted: searchResult.matchesItem("request.timeout")
              ) {
                MacSettingsInputField(
                  placeholder: "15000",
                  text: $draft.defaultTimeout,
                  alignment: .trailing,
                  width: 130
                )
              }
            }

            MacSettingsGroup(
              L10n.tr("后端并发控制"),
              footnote: L10n.tr("并发数必须为正整数，等待时间可设为 0 毫秒。")
            ) {
              MacSettingsRow(
                id: "request.concurrency",
                title: L10n.tr("后端最大并发数"),
                description: L10n.tr("限制后端同时拉取上游订阅的最大并发连接数"),
                highlighted: searchResult.matchesItem("request.concurrency")
              ) {
                MacSettingsInputField(
                  placeholder: "6",
                  text: $draft.backendRequestConcurrency,
                  alignment: .trailing,
                  width: 130
                )
              }

              MacSettingsRow(
                title: L10n.tr("并发等待时间（毫秒）"),
                description: L10n.tr("超出并发上限后批次间的等待间隔"),
                highlighted: searchResult.matchesItem("request.concurrency")
              ) {
                MacSettingsInputField(
                  placeholder: "0",
                  text: $draft.backendRequestConcurrencyWaitTime,
                  alignment: .trailing,
                  width: 130
                )
              }
            }

            MacSettingsActionFooter(
              statusText: draft.isRequestValid
                ? L10n.tr("网络与并发参数校验通过")
                : L10n.tr("请检查超时、并发数和等待时间数值"),
              isWarning: !draft.isRequestValid,
              buttonTitle: L10n.tr("保存请求配置"),
              isSubmitting: isSubmitting,
              isDisabled: !draft.isRequestValid || scopedProfile == nil,
              accessibilityIdentifier: "保存请求配置"
            ) {
              Task { _ = await store.saveRequest(draft) }
            }
          }
          .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }
}

// MARK: - 6. 缓存与日志设置页（当前后端作用域）

struct MacCacheLogsSettingsPane: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(ResourceSyncBus.self) private var syncBus

  let store: SettingsStore
  let scopedProfile: BackendProfile?
  let searchResult: MacSettingsSearchResult
  var onDismissModal: (() -> Void)?

  @State private var draft = SettingsDraft()
  @State private var showsClearCacheConfirm = false
  @State private var showsClearBackendDataConfirm = false

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  private var isLoadingSettings: Bool {
    scopedProfile != nil && (store.loadState == .idle || store.loadState == .loading)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.cacheLogs.title,
        subtitle: MacSettingsSection.cacheLogs.subtitle
      )

      ZStack(alignment: .topLeading) {
        if isLoadingSettings {
          MacSettingsSkeletonView(
            groupRowCounts: [4, 2, 2],
            showsFooter: true,
            accessibilityLabelText: L10n.tr("正在加载缓存与日志配置")
          )
          .transition(.opacity)
        } else {
          VStack(alignment: .leading, spacing: 20) {
            MacSettingsBackendLoadBanner(store: store, scopedProfile: scopedProfile)

            MacSettingsGroup(L10n.tr("运行时缓存参数")) {
              MacSettingsRow(
                id: "cache.ttl",
                title: L10n.tr("缓存阈值（字节）"),
                description: L10n.tr("单条缓存内容允许写入缓存的最大字节数"),
                highlighted: searchResult.matchesItem("cache.ttl")
              ) {
                MacSettingsInputField(
                  placeholder: "1048576",
                  text: $draft.cacheThreshold,
                  alignment: .trailing,
                  width: 140
                )
              }

              MacSettingsRow(
                title: L10n.tr("资源缓存 TTL（毫秒）"),
                description: L10n.tr("远程订阅与文件正文的缓存有效时长"),
                highlighted: searchResult.matchesItem("cache.ttl")
              ) {
                MacSettingsInputField(
                  placeholder: "300000",
                  text: $draft.resourceCacheTTL,
                  alignment: .trailing,
                  width: 140
                )
              }

              MacSettingsRow(
                title: L10n.tr("响应头缓存 TTL（毫秒）"),
                description: L10n.tr("订阅流量响应头信息的缓存有效时长"),
                highlighted: searchResult.matchesItem("cache.ttl")
              ) {
                MacSettingsInputField(
                  placeholder: "300000",
                  text: $draft.headersCacheTTL,
                  alignment: .trailing,
                  width: 140
                )
              }

              MacSettingsRow(
                title: L10n.tr("脚本缓存 TTL（毫秒）"),
                description: L10n.tr("远程加工脚本文件的缓存有效时长"),
                highlighted: searchResult.matchesItem("cache.ttl")
              ) {
                MacSettingsInputField(
                  placeholder: "300000",
                  text: $draft.scriptCacheTTL,
                  alignment: .trailing,
                  width: 140
                )
              }
            }

            MacSettingsGroup(
              L10n.tr("后端日志持久化"),
              footnote: L10n.tr("设置为 0 将禁用后端持久日志记录。")
            ) {
              MacSettingsRow(
                id: "cache.logs",
                title: L10n.tr("最大持久日志条数"),
                description: L10n.tr("后端保留的持久化运行日志条数上限"),
                highlighted: searchResult.matchesItem("cache.logs")
              ) {
                MacSettingsInputField(
                  placeholder: "1000",
                  text: $draft.logsMaxCount,
                  alignment: .trailing,
                  width: 140
                )
              }

              MacSettingsRow(
                title: L10n.tr("查看后端实时日志"),
                description: L10n.tr("跳转至日志工作区检索、筛选或导出 .log 文件")
              ) {
                Button(L10n.tr("打开日志工作区")) {
                  coordinator.select(.logs)
                  onDismissModal?()
                }
                .buttonStyle(.secondary(.small))
              }
            }

            MacSettingsGroup(L10n.tr("缓存与数据维护")) {
              MacSettingsRow(
                id: "cache.maintenance",
                title: L10n.tr("清理后端缓存"),
                description: L10n.tr("刷新 Artifact Store 并清空资源、响应头与脚本运行时缓存"),
                highlighted: searchResult.matchesItem("cache.maintenance")
              ) {
                Button(L10n.tr("清理缓存…"), role: .destructive) {
                  showsClearCacheConfirm = true
                }
                .buttonStyle(.danger(.small))
                .disabled(isSubmitting || scopedProfile == nil)
                .accessibilityIdentifier("清理后端缓存")
              }

              MacSettingsRow(
                title: L10n.tr("清空后端全部数据"),
                description: L10n.tr("永久清空当前所选后端的全部订阅、文件、产物、分享与归档")
              ) {
                Button(L10n.tr("清空后端数据…"), role: .destructive) {
                  showsClearBackendDataConfirm = true
                }
                .buttonStyle(.danger(.small))
                .disabled(isSubmitting || scopedProfile == nil)
              }
            }

            MacSettingsActionFooter(
              statusText: draft.isCacheValid
                ? L10n.tr("缓存与日志参数校验通过")
                : L10n.tr("TTL 必须为正数，日志上限不能为负数"),
              isWarning: !draft.isCacheValid,
              buttonTitle: L10n.tr("保存缓存配置"),
              isSubmitting: isSubmitting,
              isDisabled: !draft.isCacheValid || scopedProfile == nil,
              accessibilityIdentifier: "保存缓存配置"
            ) {
              Task { _ = await store.saveCache(draft) }
            }
          }
          .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .sheet(isPresented: $showsClearCacheConfirm) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("清理后端缓存"),
        headingIcon: "sparkles",
        subject: SubStoreConfirmSheet.Subject(
          icon: "internaldrive",
          name: scopedProfile?.name ?? L10n.tr("当前后端"),
          meta: L10n.tr("Artifact Store、资源、响应头与脚本缓存")
        ),
        reason: L10n.tr("Artifact Store 会刷新，资源、响应头和脚本缓存将被清空。"),
        confirmTitle: L10n.tr("确认清理"),
        confirmIcon: "trash"
      ) {
        Task {
          if await store.refreshCache(),
            scopedProfile == nil || scopedProfile?.id == appState.currentProfile?.id
          {
            await appState.refreshEnvironmentSilently(force: true)
          }
        }
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .sheet(isPresented: $showsClearBackendDataConfirm) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("永久清空后端全部数据"),
        headingIcon: "exclamationmark.triangle.fill",
        subject: SubStoreConfirmSheet.Subject(
          icon: "externaldrive.badge.xmark",
          name: scopedProfile?.name ?? L10n.tr("当前后端全部数据"),
          meta: L10n.tr("订阅、文件、Artifact、分享、归档与设置")
        ),
        reason: L10n.tr("所选后端的全部资源与设置都将被清空且无法撤销。建议先在「同步与备份」导出完整本地备份。"),
        confirmTitle: L10n.tr("清空全部数据")
      ) {
        Task {
          if await store.clearBackendData(),
            scopedProfile?.id == appState.currentProfile?.id
          {
            syncBus.notifyAllChanged()
          }
        }
      }
      .environment(\.locale, preferences?.effectiveLocale ?? AppLocalization.currentLocale)
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }
}

// MARK: - 远端后端作用域状态提示条

struct MacSettingsBackendLoadBanner: View {
  @Environment(AppState.self) private var appState

  let store: SettingsStore
  let scopedProfile: BackendProfile?

  var body: some View {
    if let scopedProfile {
      let isNonActive = scopedProfile.id != appState.currentProfile?.id

      switch store.loadState {
      case .idle, .loading:
        EmptyView()
      case .failed(let message):
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          HStack(spacing: 10) {
            Text(verbatim: L10n.tr("读取「%@」配置失败：%@", scopedProfile.name, message))
            Spacer(minLength: 4)
            Button(L10n.tr("重试")) {
              Task { await store.load(force: true) }
            }
            .buttonStyle(.secondary(.small))
            .fixedSize()
          }
        }
      default:
        if isNonActive {
          SubStoreBanner(tone: .blue, systemImage: "server.rack") {
            Text(
              verbatim: L10n.tr(
                "当前正在查看/编辑「%@」的远端配置，不会影响主工作区当前活跃后端。",
                scopedProfile.name
              )
            )
          }
        }
      }
    } else {
      SubStoreBanner(tone: .warn, systemImage: "server.rack") {
        Text(L10n.tr("尚未连接任何后端实例，请先在「后端管理」中添加后端。"))
      }
    }
  }
}
