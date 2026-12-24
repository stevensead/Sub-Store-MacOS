import Foundation
import Observation

@MainActor
@Observable
final class SettingsStore {
  enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case refreshing
    case failed(String)
  }

  enum WriteState: Equatable {
    case ready
    case submitting(String)
    case succeeded(String)
    case failed(String)
  }

  private(set) var loadState: LoadState = .idle
  private(set) var writeState: WriteState = .ready
  private(set) var settings = RemoteSettings()
  private(set) var draft = SettingsDraft()
  private(set) var derivedAgePublicKey = ""
  private(set) var archiveCount: Int?
  private(set) var loadedContextID: String?
  private(set) var needsReload = false
  private(set) var archiveCountNeedsReload = false

  @ObservationIgnored private var service: SettingsService?
  @ObservationIgnored private var ageService: AgeService?
  @ObservationIgnored private var archiveService: ArchiveService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var profileID: UUID?
  @ObservationIgnored private var secureStore: any SecureStoring = KeychainStore()
  @ObservationIgnored private var defaults: UserDefaults = .standard
  @ObservationIgnored private var currentContextID: String?

  nonisolated static func gistTokenVaultKey(for profileID: UUID) -> String {
    "settings.\(profileID).gist-token"
  }

  nonisolated static func ageSecretKeyVaultKey(for profileID: UUID) -> String {
    "settings.\(profileID).age-secret-key"
  }

  nonisolated static func syncPlatformDefaultsKey(for profileID: UUID) -> String {
    "settings.\(profileID).sync-platform"
  }

  nonisolated static func cachedSyncPlatform(
    for profileID: UUID,
    defaults: UserDefaults = .standard
  ) -> String? {
    let raw = defaults.string(forKey: syncPlatformDefaultsKey(for: profileID))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    return raw?.isEmpty == false ? raw : nil
  }

  nonisolated static func cachedGistToken(
    for profileID: UUID,
    secureStore: any SecureStoring
  ) -> String? {
    guard let data = try? secureStore.data(for: gistTokenVaultKey(for: profileID)),
      let token = String(data: data, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !token.isEmpty
    else {
      return nil
    }
    return token
  }

  var boundProfileID: UUID? { profileID }

  var hasLoadedRemoteSettings: Bool {
    loadState == .loaded || loadState == .refreshing
  }

  func configure(
    client: any APIClient,
    baseURL: URL?,
    profileID: UUID?,
    secureStore: (any SecureStoring)? = nil,
    defaults: UserDefaults? = nil
  ) {
    settings = RemoteSettings()
    draft = SettingsDraft()
    derivedAgePublicKey = ""
    archiveCount = nil
    loadState = .idle
    writeState = .ready
    loadedContextID = nil
    currentContextID = nil
    needsReload = false
    archiveCountNeedsReload = false
    self.baseURL = baseURL
    self.profileID = profileID
    service = SettingsService(client: client)
    ageService = AgeService(client: client)
    archiveService = ArchiveService(client: client)
    if let secureStore {
      self.secureStore = secureStore
    }
    if let defaults {
      self.defaults = defaults
    }
  }

  func bindContext(
    _ contextID: String,
    client: any APIClient,
    baseURL: URL?,
    profileID: UUID?,
    secureStore: (any SecureStoring)? = nil,
    defaults: UserDefaults? = nil
  ) {
    if currentContextID == contextID {
      self.baseURL = baseURL
      self.profileID = profileID
      service = SettingsService(client: client)
      ageService = AgeService(client: client)
      archiveService = ArchiveService(client: client)
      if let secureStore {
        self.secureStore = secureStore
      }
      if let defaults {
        self.defaults = defaults
      }
      return
    }
    configure(
      client: client,
      baseURL: baseURL,
      profileID: profileID,
      secureStore: secureStore,
      defaults: defaults
    )
    currentContextID = contextID
  }

  func markNeedsReload() {
    needsReload = true
    archiveCountNeedsReload = true
  }

  func markArchiveCountNeedsReload() {
    archiveCountNeedsReload = true
  }

  func loadIfNeeded() async {
    let hasCachedResult = loadState == .loaded
    if let currentContextID,
      loadedContextID == currentContextID,
      hasCachedResult
    {
      if needsReload {
        await load(force: true, silent: true)
      }
      if archiveCountNeedsReload || archiveCount == nil {
        await loadArchiveCount()
      }
      return
    }
    await load(force: true, silent: false)
    await loadArchiveCount()
  }

  func load(force: Bool = false, silent: Bool = false) async {
    guard force || loadState == .idle || isFailed else { return }
    let hadLoadedBefore = loadState == .loaded || loadState == .refreshing
    guard let baseURL, let service else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    loadState = (silent || hadLoadedBefore) ? .refreshing : .loading
    do {
      settings = try await service.get(baseURL: baseURL)
      draft = SettingsDraft(settings: settings)
      try persistSecrets()
      loadedContextID = currentContextID
      needsReload = false
      loadState = .loaded
    } catch is CancellationError {
      if hadLoadedBefore {
        loadState = .loaded
      }
      return
    } catch {
      if silent && hadLoadedBefore {
        loadState = .loaded
      } else {
        loadState = .failed(error.localizedDescription)
      }
    }
  }

  /// 独立拉取归档数量供设置中心工具箱徽标展示，不影响核心设置加载链路。
  func loadArchiveCount() async {
    archiveCountNeedsReload = false
    guard let baseURL, let archiveService else { return }
    archiveCount = (try? await archiveService.list(baseURL: baseURL))?.count
  }

  func saveGitHub(_ updated: SettingsDraft) async -> Bool {
    guard updated.isGitHubValid else {
      writeState = .failed(L10n.tr("GitHub／Gist 参数无效，请检查超时、批次和 age 私钥"))
      return false
    }
    return await save(updated, patch: updated.githubPatch, section: L10n.tr("GitHub／Gist"))
  }

  func saveRequest(_ updated: SettingsDraft) async -> Bool {
    guard updated.isRequestValid else {
      writeState = .failed(L10n.tr("请求配置无效：超时和并发数必须符合范围"))
      return false
    }
    return await save(updated, patch: updated.requestPatch, section: L10n.tr("请求"))
  }

  func saveCache(_ updated: SettingsDraft) async -> Bool {
    guard updated.isCacheValid else {
      writeState = .failed(L10n.tr("缓存配置无效：TTL 必须为正数，日志上限不能为负数"))
      return false
    }
    return await save(updated, patch: updated.cachePatch, section: L10n.tr("缓存与日志"))
  }

  func saveAppearance(_ updated: SettingsDraft) async -> Bool {
    await save(updated, patch: updated.appearancePatch, section: L10n.tr("前端外观"))
  }

  /// 快捷上传当前后端数据至云端（供侧边栏同步快捷卡调用）。
  @discardableResult
  func uploadSync() async -> Bool {
    await syncGist(action: .upload)
    if case .succeeded = writeState {
      return true
    }
    return false
  }

  /// 快捷从云端下载并恢复备份（供侧边栏同步快捷卡调用）。
  @discardableResult
  func downloadSync(tokenStrategy: GistDownloadTokenStrategy? = nil) async -> Bool {
    await syncGist(action: .download, tokenStrategy: tokenStrategy)
    if case .succeeded = writeState {
      return true
    }
    return false
  }

  func syncGist(
    action: GistSyncAction,
    tokenStrategy: GistDownloadTokenStrategy? = nil
  ) async {
    guard !draft.gistToken.isEmpty else {
      writeState = .failed(L10n.tr("请先配置 Gist Token"))
      return
    }
    if draft.gistUpload == .age, draft.ageSecretKey.isEmpty {
      writeState = .failed(L10n.tr("age 备份需要先配置私钥"))
      return
    }
    writeState = .submitting(
      action == .upload ? L10n.tr("正在上传 Gist 备份") : L10n.tr("正在下载 Gist 备份")
    )
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    do {
      try await service.syncGist(
        action: action,
        encode: draft.gistUpload,
        tokenStrategy: tokenStrategy,
        baseURL: baseURL
      )
      await load(force: true)
      writeState = .succeeded(
        action == .upload ? L10n.tr("Gist 备份上传成功") : L10n.tr("Gist 备份下载成功")
      )
    } catch {
      writeState = .failed(error.localizedDescription)
    }
  }

  struct BackupPayload: Equatable, Sendable {
    let filename: String
    let data: Data
  }

  /// 获取完整后端备份二进制负载（供 macOS `NSSavePanel` 原生保存对话框写入用户选定路径）。
  func exportBackupPayload() async -> BackupPayload? {
    writeState = .submitting(L10n.tr("正在导出完整备份"))
    do {
      guard let baseURL, let service else {
        throw SettingsStoreError.missingConnection
      }
      let file = try await service.downloadStorage(baseURL: baseURL)
      let filename = sanitizedFilename(
        file.suggestedFilename ?? "sub-store-backup-\(timestamp).json"
      )
      writeState = .succeeded(L10n.tr("完整备份已就绪"))
      return BackupPayload(filename: filename, data: file.data)
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  func downloadBackup() async -> URL? {
    writeState = .submitting(L10n.tr("正在导出完整备份"))
    do {
      guard let baseURL, let service else {
        throw SettingsStoreError.missingConnection
      }
      let file = try await service.downloadStorage(baseURL: baseURL)
      let filename = sanitizedFilename(
        file.suggestedFilename ?? "sub-store-backup-\(timestamp).json"
      )
      let url = FileManager.default.temporaryDirectory.appending(path: filename)
      try file.data.write(to: url, options: .atomic)
      writeState = .succeeded(L10n.tr("完整备份已导出"))
      return url
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  func restoreBackup(data: Data) async -> Bool {
    do {
      let content = try validatedBackupContent(data)
      writeState = .submitting(L10n.tr("正在恢复完整备份"))
      guard let baseURL, let service else {
        throw SettingsStoreError.missingConnection
      }
      try await service.restoreStorage(content: content, baseURL: baseURL)
      writeState = .succeeded(L10n.tr("完整备份恢复成功，请刷新各资源列表"))
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  func refreshCache() async {
    writeState = .submitting(L10n.tr("正在清理后端缓存"))
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    do {
      try await service.refresh(baseURL: baseURL)
      writeState = .succeeded(L10n.tr("Artifact Store 已刷新，资源缓存已清理"))
    } catch {
      writeState = .failed(error.localizedDescription)
    }
  }

  func clearBackendData() async -> Bool {
    writeState = .submitting(L10n.tr("正在清理后端全部数据"))
    let emptyStorage =
      #"{"settings":{"istabBar2":false,"istabBar3":false}}"#
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      try await service.restoreStorage(content: emptyStorage, baseURL: baseURL)
      settings = RemoteSettings()
      draft = SettingsDraft()
      try persistSecrets()
      writeState = .succeeded(L10n.tr("后端全部数据已清理，请重新加载各资源列表"))
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  func generateAgeKey(type: AgeKeyType) async -> String? {
    writeState = .submitting(L10n.tr("正在生成 age 密钥"))
    do {
      guard let baseURL, let ageService else {
        throw SettingsStoreError.missingConnection
      }
      let pair = try await ageService.generateKeyPair(type: type, baseURL: baseURL)
      draft.ageSecretKey = pair.secretKey
      derivedAgePublicKey = pair.publicKey
      try persistSecrets()
      writeState = .succeeded(L10n.tr("age 密钥已生成，私钥已写入系统钥匙串"))
      return pair.secretKey
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  func deriveAgePublicKey(secretKey: String) async -> String? {
    guard !secretKey.isEmpty else { return nil }
    writeState = .submitting(L10n.tr("正在派生 age 公钥"))
    do {
      guard let baseURL, let ageService else {
        throw SettingsStoreError.missingConnection
      }
      let key = try await ageService.derivePublicKey(
        secretKey: secretKey,
        baseURL: baseURL
      ).publicKey
      derivedAgePublicKey = key
      writeState = .succeeded(L10n.tr("age 公钥已派生"))
      return key
    } catch {
      writeState = .failed(error.localizedDescription)
      return nil
    }
  }

  func clearWriteState() {
    writeState = .ready
  }

  private var isFailed: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private func save(
    _ updated: SettingsDraft,
    patch: [String: JSONValue],
    section: String
  ) async -> Bool {
    writeState = .submitting(L10n.tr("正在保存%@配置", section))
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      settings = try await service.update(patch, baseURL: baseURL)
      draft = SettingsDraft(settings: settings)
      try persistSecrets()
      writeState = .succeeded(L10n.tr("%@配置已保存", section))
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  private func persistSecrets() throws {
    guard let profileID else { return }
    try persist(draft.gistToken, key: Self.gistTokenVaultKey(for: profileID))
    try persist(draft.ageSecretKey, key: Self.ageSecretKeyVaultKey(for: profileID))
    let normalizedPlatform = draft.syncPlatform
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    let resolvedPlatform = normalizedPlatform.isEmpty ? "github" : normalizedPlatform
    defaults.set(resolvedPlatform, forKey: Self.syncPlatformDefaultsKey(for: profileID))
  }

  private func persist(_ value: String, key: String) throws {
    if value.isEmpty {
      try secureStore.removeValue(for: key)
    } else {
      try secureStore.set(Data(value.utf8), for: key)
    }
  }

  private func validatedBackupContent(_ data: Data) throws -> String {
    guard data.count <= 20 * 1_024 * 1_024 else {
      throw SettingsStoreError.backupTooLarge
    }
    guard let content = String(data: data, encoding: .utf8) else {
      throw SettingsStoreError.invalidBackup
    }
    if Self.isJSONObject(data) {
      return content
    }
    guard
      let decoded = Data(base64Encoded: content),
      decoded.count <= 20 * 1_024 * 1_024,
      Self.isJSONObject(decoded)
    else {
      throw SettingsStoreError.invalidBackup
    }
    return content
  }

  private static func isJSONObject(_ data: Data) -> Bool {
    guard
      let object = try? JSONSerialization.jsonObject(with: data),
      object is [String: Any]
    else {
      return false
    }
    return true
  }

  private func sanitizedFilename(_ name: String) -> String {
    let safe = name.replacingOccurrences(
      of: #"[/\\:\u{0000}-\u{001F}]"#,
      with: "-",
      options: .regularExpression
    )
    return safe.isEmpty ? "sub-store-backup.json" : safe
  }

  private var timestamp: String {
    Date.now.formatted(
      .iso8601
        .year()
        .month()
        .day()
        .timeZone(separator: .omitted)
    )
  }
}

enum SettingsStoreError: LocalizedError {
  case missingConnection
  case invalidBackup
  case backupTooLarge

  var errorDescription: String? {
    switch self {
    case .missingConnection:
      L10n.tr("尚未连接后端")
    case .invalidBackup:
      L10n.tr("备份必须是有效的 JSON 对象或 Base64 JSON")
    case .backupTooLarge:
      L10n.tr("备份文件超过 20 MB 安全上限")
    }
  }
}
