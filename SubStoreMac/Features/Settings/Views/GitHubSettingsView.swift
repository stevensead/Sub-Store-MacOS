import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// macOS 同步与备份完整设置页：
/// - 支持 GitHub / GitLab Gist 同步凭据配置（用户名、Token、编码方式、age 私钥与助手、API URL/超时/批次/Proxy）；
/// - 支持一键上传 Gist 备份与从 Gist 下载恢复（带二次确认及 Token 策略选择，恢复后经 `ResourceSyncBus` 全量刷新）；
/// - 支持基于原生 `NSSavePanel` / `NSOpenPanel` 的本地全量 JSON 备份导出与恢复。
struct GitHubSettingsView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let store: SettingsStore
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

  private var syncPlatformBinding: Binding<SyncPlatformOption> {
    Binding(
      get: {
        draft.syncPlatform.lowercased() == "gitlab" ? .gitlab : .github
      },
      set: { option in
        draft.syncPlatform = option.rawValue
      }
    )
  }

  var body: some View {
    ZStack {
      if store.loadState == .loading {
        ScrollView(.vertical) {
          MacSettingsSkeletonView(
            groupRowCounts: [2, 2, 4],
            showsFooter: false,
            accessibilityLabelText: "正在加载同步与备份配置"
          )
          .padding(20)
        }
        .scrollDisabled(true)
        .background(SubStorePalette.desk)
        .transition(.opacity)
      } else {
        Form {
          // 1. 原生 macOS 本地全量备份与恢复
          Section {
            HStack(spacing: 12) {
              SubStoreTile(
                systemImage: "externaldrive.badge.checkmark", tone: .violet, size: .regular)
              VStack(alignment: .leading, spacing: 3) {
                Text("本地全量备份与恢复")
                  .font(SubStoreTypography.rowTitle)
                  .foregroundStyle(SubStorePalette.ink)
                Text("使用原生保存/打开面板导出或恢复包含订阅、文件、产物、分享、归档与设置的完整 JSON 快照。")
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink2)
              }
              Spacer(minLength: 8)
            }
            .padding(.vertical, 4)

            HStack(spacing: 10) {
              Button {
                Task { await exportLocalBackup() }
              } label: {
                Label("导出本地备份 JSON…", systemImage: "square.and.arrow.up")
              }
              .buttonStyle(.secondary(.regular))
              .disabled(isSubmitting)
              .accessibilityIdentifier("导出本地全量备份")

              Button {
                openLocalBackupPanel()
              } label: {
                Label("从本地文件恢复…", systemImage: "square.and.arrow.down")
              }
              .buttonStyle(.secondary(.regular))
              .disabled(isSubmitting)
              .accessibilityIdentifier("恢复本地全量备份")

              Spacer()
            }
          } header: {
            Text("原生本地备份")
          }

          // 2. 云端一键上传 / 下载恢复
          Section {
            HStack(spacing: 12) {
              SubStoreTile(systemImage: "icloud.and.arrow.up", tone: .blue, size: .regular)
              VStack(alignment: .leading, spacing: 3) {
                Text("云端 Gist / Snippet 同步")
                  .font(SubStoreTypography.rowTitle)
                  .foregroundStyle(SubStorePalette.ink)
                Text(verbatim: lastSyncSummary)
                  .font(SubStoreTypography.facts)
                  .monospacedDigit()
                  .foregroundStyle(SubStorePalette.ink3)
              }
              Spacer()
            }
            .padding(.vertical, 4)

            HStack(spacing: 10) {
              Button {
                confirmSheet = .uploadGist
              } label: {
                Label("上传备份至云端", systemImage: "icloud.and.arrow.up")
              }
              .buttonStyle(.primary(.regular))
              .disabled(isSubmitting || draft.gistToken.isEmpty)
              .accessibilityIdentifier("上传Gist备份")

              Button {
                if draft.gistDownloadTokenStrategy == .ask {
                  showsTokenStrategyDialog = true
                } else {
                  confirmSheet = .downloadGist
                }
              } label: {
                Label("从云端下载恢复", systemImage: "icloud.and.arrow.down")
              }
              .buttonStyle(.secondary(.regular))
              .disabled(isSubmitting || draft.gistToken.isEmpty)
              .accessibilityIdentifier("下载Gist备份")

              Spacer()
            }
          } header: {
            Text("云端同步操作")
          } footer: {
            Text("执行云端上传或下载前，请先填写并保存下方的同步凭据配置。")
          }

          // 3. 账号与 Gist 同步凭据
          Section {
            Picker("同步平台", selection: syncPlatformBinding) {
              ForEach(SyncPlatformOption.allCases) { option in
                Text(verbatim: option.title).tag(option)
              }
            }
            .pickerStyle(.segmented)

            LabeledContent("GitHub / GitLab 用户名") {
              TextField("例如 sub-store-user", text: $draft.githubUser)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent("Gist / Snippet Token") {
              SecureField("ghp_… / glpat-…", text: $draft.gistToken)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
                .accessibilityIdentifier("Gist Token")
            }

            SubStoreMenuSelectRow(
              "上传编码方式",
              selection: $draft.gistUpload,
              options: GistUploadMode.allCases,
              optionLabel: \.title
            )

            SubStoreMenuSelectRow(
              "下载 Token 策略",
              selection: $draft.gistDownloadTokenStrategy,
              options: GistDownloadTokenStrategy.allCases,
              optionLabel: \.title
            )
          } header: {
            Text("账号与凭据")
          }

          if draft.gistUpload == .age {
            Section {
              LabeledContent("age 解密私钥") {
                SecureField("AGE-SECRET-KEY-…", text: $draft.ageSecretKey)
                  .textFieldStyle(.roundedBorder)
                  .autocorrectionDisabled()
                  .font(SubStoreTypography.code)
                  .frame(maxWidth: 320)
              }

              HStack {
                Text("需要生成新密钥对或推导公钥？")
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink3)
                Spacer()
                Button {
                  showsAgeKeyHelper = true
                } label: {
                  Label("打开 age 密钥助手", systemImage: "key.horizontal")
                }
                .buttonStyle(.secondary(.small))
                .accessibilityIdentifier("打开 age 密钥助手")
              }
            } header: {
              Text("age 加密同步")
            } footer: {
              Text("私钥仅同步至后端设置和本机 macOS 钥匙串，不写入普通偏好或日志。")
            }
          }

          // 4. API 与代理参数
          Section {
            LabeledContent("GitHub API URL") {
              TextField("https://api.github.com", text: $draft.githubApiURL)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent("API 超时（毫秒）") {
              TextField("15000", text: $draft.githubAPITimeout)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 120)
            }

            LabeledContent("Artifact 同步批次") {
              TextField("5", text: $draft.artifactSyncBatchSize)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 120)
            }

            LabeledContent("GitHub Proxy（可选）") {
              TextField("https://mirror.example.com", text: $draft.githubProxy)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent("Proxy 匹配正则（可选）") {
              TextField("例如 raw\\.githubusercontent\\.com", text: $draft.githubProxyRegex)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .font(SubStoreTypography.code)
                .frame(maxWidth: 320)
            }
          } header: {
            Text("API 与加速代理")
          }
        }
        .deskForm(.compact, bottomMargin: 28)
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text(
          verbatim: draft.isGitHubValid
            ? "凭据与网络参数校验通过"
            : "请检查超时、批次、API URL 或 age 私钥"
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(draft.isGitHubValid ? SubStorePalette.ink3 : SubStorePalette.warning)

        Spacer()

        Button {
          Task { _ = await store.saveGitHub(draft) }
        } label: {
          if isSubmitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label("保存同步配置", systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(!draft.isGitHubValid || isSubmitting)
        .accessibilityIdentifier("保存 GitHub 配置")
      }
    }
    .sheet(isPresented: $showsAgeKeyHelper) {
      AgeKeyHelperSheet(value: $draft.ageSecretKey, mode: .secretKey)
        .environment(appState)
        .environment(notifications)
    }
    .sheet(item: $confirmSheet) { sheet in
      switch sheet {
      case .uploadGist:
        SubStoreConfirmSheet.attentionConfirm(
          title: "上传备份至云端",
          headingIcon: "icloud.and.arrow.up.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "icloud.and.arrow.up",
            name: "\(syncPlatformBinding.wrappedValue.title) · \(draft.gistUpload.title)",
            meta: draft.githubUser.isEmpty ? "当前已配置账号" : draft.githubUser
          ),
          reason: "将使用当前后端数据覆盖云端备份快照，请确认已保存最新的 Gist Token 与编码设置。",
          confirmTitle: "确认上传",
          confirmIcon: "icloud.and.arrow.up"
        ) {
          Task {
            await store.syncGist(action: .upload)
          }
        }
      case .downloadGist:
        SubStoreConfirmSheet.destructive(
          title: "从云端下载并覆盖恢复",
          headingIcon: "icloud.and.arrow.down.fill",
          subject: SubStoreConfirmSheet.Subject(
            icon: "icloud.and.arrow.down",
            name: "\(syncPlatformBinding.wrappedValue.title) 云端快照",
            meta: "策略：\(draft.gistDownloadTokenStrategy.title)"
          ),
          reason: "将从云端拉取备份并覆盖当前后端全部资源与配置，建议操作前先导出本地备份。",
          confirmTitle: "确认下载恢复",
          confirmIcon: "icloud.and.arrow.down"
        ) {
          Task {
            await performDownloadGist(strategy: draft.gistDownloadTokenStrategy)
          }
        }
      case .restoreLocal(let candidate):
        SubStoreConfirmSheet.destructive(
          title: "从本地备份恢复后端数据",
          headingIcon: "externaldrive.badge.checkmark",
          subject: SubStoreConfirmSheet.Subject(
            icon: "doc.text",
            name: candidate.filename,
            meta: ByteCountFormatter.string(
              fromByteCount: Int64(candidate.byteCount),
              countStyle: .file
            )
          ),
          reason: "恢复将覆盖当前后端的订阅、文件、产物、分享、归档与设置，此操作无法撤销。",
          confirmTitle: "确认恢复",
          confirmIcon: "arrow.uturn.backward"
        ) {
          Task {
            if await store.restoreBackup(data: candidate.data) {
              await store.load(force: true)
              syncBus.notifyAllChanged()
            }
          }
        }
      }
    }
    .confirmationDialog(
      "选择下载备份时的 Token 合并策略",
      isPresented: $showsTokenStrategyDialog,
      titleVisibility: .visible
    ) {
      Button("保留本地 Gist Token") {
        Task { await performDownloadGist(strategy: .keep) }
      }
      Button("使用远程备份中的 Token", role: .destructive) {
        Task { await performDownloadGist(strategy: .overwrite) }
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("下载云端备份将覆盖本地资源配置，请选择如何处理本地与云端的 Gist Token。")
    }
    .alert(
      "无法读取本地备份",
      isPresented: Binding(
        get: { localBackupError != nil },
        set: { if !$0 { localBackupError = nil } }
      )
    ) {
      Button("好") { localBackupError = nil }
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

  private var lastSyncSummary: String {
    if let syncDate = store.settings.syncDate {
      return "上次同步：\(syncDate.formatted(date: .abbreviated, time: .shortened))"
    }
    return "尚未记录云端同步时间"
  }

  private func performDownloadGist(strategy: GistDownloadTokenStrategy) async {
    await store.syncGist(action: .download, tokenStrategy: strategy)
    if case .succeeded = store.writeState {
      syncBus.notifyAllChanged()
    }
  }

  private func exportLocalBackup() async {
    guard let payload = await store.exportBackupPayload() else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = payload.filename
    panel.title = "导出 Sub-Store 本地全量备份"
    panel.message = "备份包含当前后端的全部订阅、文件、产物、分享、归档与设置"
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try payload.data.write(to: destination, options: .atomic)
      notifications.show(
        title: "已导出本地备份至 \(destination.lastPathComponent)",
        kind: .success,
        channel: "settings.backup.export"
      )
    } catch {
      localBackupError = "写入备份文件失败：\(error.localizedDescription)"
    }
  }

  private func openLocalBackupPanel() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json, .plainText]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.title = "选择 Sub-Store 备份文件"
    panel.message = "支持完整 JSON 或 Base64 编码的 Sub-Store 备份文件（上限 20 MB）"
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
        localBackupError = "所选备份文件为空"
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
      localBackupError = "读取文件失败：\(error.localizedDescription)"
    }
  }
}
