import AppKit
import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct MacPhase4FullParityTests {
  // MARK: - 1. 云端同步产物（Artifact）全流程：CRUD / 排序 / 单项与全量同步 / 归档撤销

  @Test
  func artifactStoreSupportsCreateSyncAllArchiveAndUndoRestore() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let client = Phase4ParityMockAPIClient()
    let store = ArtifactsStore()
    store.bindContext("ctx-1", client: client, baseURL: baseURL)

    await store.loadIfNeeded()
    #expect(store.artifacts.count == 2)
    #expect(store.tags == ["主力", "备用"])

    // 新建 Artifact 并校验编码与持久化
    var draft = ArtifactDraft()
    draft.name = "mac-clash-artifact"
    draft.displayName = "Mac Clash 同步"
    draft.type = .subscription
    draft.source = "hk-sub"
    draft.platform = .clashMeta
    draft.sync = true
    draft.cron = "0 */6 * * *"
    draft.tags = "主力, 桌面"
    #expect(draft.isValid)
    #expect(await store.save(draft))
    #expect(store.artifacts.contains { $0.name == "mac-clash-artifact" })

    // 单项同步与全量同步
    await store.syncOne(name: "mac-clash-artifact")
    if case .finished(let summary) = store.syncState {
      #expect(summary.outcome == .succeeded)
      #expect(summary.total == 1)
    } else {
      Issue.record("单项同步应进入 finished 状态")
    }

    await store.syncAll()
    if case .finished(let summary) = store.syncState {
      #expect(summary.outcome == .succeeded)
      #expect(summary.total >= 2)
    } else {
      Issue.record("全量同步应进入 finished 状态")
    }

    // 归档删除并撤销恢复
    let undoToken = try #require(await store.delete(name: "mac-clash-artifact", mode: .archive))
    #expect(undoToken.archiveID != nil)
    #expect(!store.artifacts.contains { $0.name == "mac-clash-artifact" })

    let restored = await store.restoreArchived(undoToken)
    #expect(restored)
    #expect(store.artifacts.contains { $0.name == "mac-clash-artifact" })
  }

  // MARK: - 2. 公开分享（Share）全流程：分组 / 失效策略 / 14 客户端导出 / 二维码 PNG / 原资源定位

  @Test
  func sharesStoreSupportsExpirationPoliciesExportTargetsAndPNGGeneration() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let shareBase = try #require(URL(string: "https://share.example.com"))
    let client = Phase4ParityMockAPIClient()
    let store = SharesStore()
    store.bindContext("ctx-share", client: client, baseURL: baseURL, shareBaseURL: shareBase)
    await store.loadIfNeeded()

    #expect(store.shares.count == 2)
    #expect(store.expiredCount == 1)

    // 创建按次数失效分享
    var draft = try store.draft(for: .createSource(type: .file, name: "mihomo.yaml"))
    draft.displayName = "桌面配置文件分享"
    draft.expirationMode = .count
    draft.count = "5"
    draft.usedCount = "0"
    draft.token = "mac-phase4-token"
    #expect(draft.isValid)
    #expect(!store.isTokenDuplicate(draft))

    let createdURL = try #require(await store.save(draft))
    #expect(createdURL.absoluteString.hasPrefix("https://share.example.com/share/file/mihomo.yaml"))
    #expect(createdURL.absoluteString.contains("token=mac-phase4-token"))

    // 校验订阅类型 14 客户端分享链接生成
    let subShare = try #require(store.shares.first { $0.type == .subscription })
    let clashURL = try #require(
      store.exportURL(
        for: subShare,
        target: .clashMeta,
        options: SubscriptionDownloadOptions(includeUnsupportedProxy: true, prettyYaml: true)
      )
    )
    #expect(clashURL.host == "share.example.com")
    #expect(clashURL.absoluteString.contains("target=ClashMeta"))
    #expect(clashURL.absoluteString.contains("includeUnsupportedProxy=1"))
    #expect(clashURL.absoluteString.contains("prettyYaml=1"))

    // 校验高清二维码 PNG 导出字节以 PNG 魔数开头
    let pngData = try #require(ShareQRCodeExporter.makePNGData(for: clashURL.absoluteString))
    let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
    #expect(Array(pngData.prefix(4)) == pngMagic)

    // 校验定位原资源通过 NavigationCoordinator 切到对应分区
    let coordinator = NavigationCoordinator()
    coordinator.select(.shares)
    coordinator.open(.file("mihomo.yaml"))
    #expect(coordinator.selectedSection == .files)
    #expect(coordinator.target == .file("mihomo.yaml"))
  }

  // MARK: - 3. 归档回收站（Archive）：详情快照 / 恢复联动 ResourceSyncBus / 彻底删除

  @Test
  func archivesStoreFormatsSnapshotRestoresWithSyncBusAndDeletesPermanently() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let client = Phase4ParityMockAPIClient()
    let store = ArchivesStore()
    store.configure(client: client, baseURL: baseURL)
    await store.load(force: true)

    #expect(store.entries.count == 2)
    let fileArchive = try #require(store.entries.first { $0.itemType == .file })
    let detail = try await store.detail(for: fileArchive)
    let json = ArchivesStore.formattedSnapshotJSON(for: detail)
    #expect(json.contains("\"name\""))
    #expect(json.contains("archived-config.yaml"))

    let syncBus = ResourceSyncBus()
    #expect(await store.restore(fileArchive))
    ArchivesStore.notifySyncBus(syncBus, for: fileArchive.itemType)
    #expect(syncBus.filesRevision == 1)
    #expect(store.entries.count == 1)

    let remaining = try #require(store.entries.first)
    #expect(await store.delete(remaining))
    #expect(store.entries.isEmpty)
    #expect(store.loadState == .empty)
  }

  // MARK: - 4. 实时后端日志（Logs）：搜索过滤 / 标签提取 / 文本导出格式 / 清空

  @Test
  func logsStoreFiltersByLevelExtractsTagsExportsTextAndClears() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let client = Phase4ParityMockAPIClient()
    let store = LogsStore()
    store.configure(client: client, baseURL: baseURL)
    await store.load()

    #expect(store.logs.count == 2)
    #expect(store.visibleLogs.count == 2)

    store.levelFilter = .error
    #expect(store.visibleLogs.count == 1)
    #expect(store.visibleLogs.first?.level == .error)

    let tags = LogsStore.extractTags(from: store.visibleLogs[0].message)
    #expect(tags.contains("Artifact"))

    let exported = LogsTextExporter.exportText(for: store.visibleLogs)
    #expect(exported.contains("[ERROR]"))
    #expect(exported.contains("[Artifact] 同步超时"))

    #expect(await store.clear())
    #expect(store.logs.isEmpty)
    #expect(store.loadState == .empty)
  }

  // MARK: - 5. Age 密钥工具（AgeKeys）：生成密钥对与私钥推导公钥

  @Test
  func ageKeyHelperStoreGeneratesAndDerivesKeys() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let client = Phase4ParityMockAPIClient()
    let store = AgeKeyHelperStore(service: AgeService(client: client))
    store.configure(baseURL: baseURL, initialValue: "", mode: .publicKey)

    await store.generate()
    #expect(store.secretKey.hasPrefix("AGE-SECRET-KEY-1"))
    #expect(store.publicKey.hasPrefix("age1"))
    #expect(store.appliedValue(for: .publicKey) == store.publicKey)

    store.publicKey = ""
    await store.derive()
    #expect(store.publicKey == "age1derivedpublickeyfortest")
    #expect(store.errorMessage == nil)
  }

  // MARK: - 6. 在线图标仓库（IconLibrary）：内置集切换 / 自定义图标集 / Proxy 改写

  @Test
  func iconLibraryStoreLoadsFiltersAndPersistsCustomCollection() async throws {
    let suiteName = "substore.mac.phase4.icons.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let loader = Phase4MockIconCollectionLoader()
    let store = IconLibraryStore(defaults: defaults, loader: loader)
    let client = Phase4ParityMockAPIClient()
    store.configure(client: client, baseURL: URL(string: "https://backend.example.com"))

    await store.loadInitial()
    #expect(store.loadState == .loaded)
    #expect(store.proxyIsActive)

    store.searchText = "Hong"
    #expect(store.filteredIcons.count == 1)
    #expect(store.filteredIcons.first?.name == "HongKong")

    store.searchText = ""
    store.customCollectionURL = "https://icons.example.com/custom.json"
    await store.loadCustomCollection()
    #expect(store.options.first?.url == "https://icons.example.com/custom.json")
  }

  // MARK: - 7. 设置中心、Gist 同步与原生本地备份恢复契约

  @Test
  func settingsStoreSavesSectionsSyncsGistAndRoundTripsLocalBackupPayload() async throws {
    let baseURL = try #require(URL(string: "https://backend.example.com"))
    let client = Phase4ParityMockAPIClient()
    let keychain = Phase4InMemorySecureStore()
    let store = SettingsStore()
    store.bindContext(
      "ctx-settings",
      client: client,
      baseURL: baseURL,
      profileID: UUID(),
      secureStore: keychain
    )

    await store.loadIfNeeded()
    #expect(store.loadState == .loaded)
    #expect(store.draft.githubUser == "alice")

    // 保存请求与缓存设置
    var updated = store.draft
    updated.defaultUserAgent = "SubStoreMac/1.0"
    updated.defaultTimeout = "20000"
    updated.resourceCacheTTL = "600000"
    #expect(await store.saveRequest(updated))
    #expect(await store.saveCache(updated))

    // Gist 上传与下载
    await store.syncGist(action: .upload)
    #expect(store.writeState == .succeeded(L10n.tr("Gist 备份上传成功")))

    await store.syncGist(action: .download, tokenStrategy: .keep)
    #expect(store.writeState == .succeeded(L10n.tr("Gist 备份下载成功")))

    // 本地全量备份导出负载（供 NSSavePanel 写出）与恢复校验
    let payload = try #require(await store.exportBackupPayload())
    #expect(payload.filename.hasSuffix(".json"))
    #expect(String(data: payload.data, encoding: .utf8)?.contains("subs") == true)

    let restored = await store.restoreBackup(data: payload.data)
    #expect(restored)

    let invalidRestored = await store.restoreBackup(data: Data("not-valid-json".utf8))
    #expect(!invalidRestored)

    // 清理缓存
    let refreshed = await store.refreshCache()
    #expect(refreshed)
    #expect(store.writeState == .succeeded(L10n.tr("Artifact Store 已刷新，资源缓存已清理")))
  }

  // MARK: - 8. 全部 8 个侧边栏分区与快捷键路由完备性

  @Test
  func allEightSidebarSectionsAndBackupDeepLinkRouteProperly() {
    #expect(AppSection.sidebarSections.count == 8)
    #expect(
      AppSection.sidebarSections == [
        .subscriptions, .files, .artifacts, .shares,
        .archives, .logs, .ageKeys, .iconLibrary,
      ]
    )

    let coordinator = NavigationCoordinator()
    for section in AppSection.sidebarSections {
      coordinator.select(section)
      #expect(coordinator.selectedSection == section)
      #expect(coordinator.isActive(section: section))
    }

    let backupURL = URL(fileURLWithPath: "/tmp/sub-store-backup.json")
    coordinator.open(.importedFile(backupURL, .backup))
    #expect(coordinator.settingsRequestCount == 1)
  }
}

// MARK: - Phase 4 专用内存级 Mock

private actor Phase4ParityMockAPIClient: APIClient {
  private var artifacts: [Artifact] = [
    Artifact(
      name: "stash-main",
      displayName: "Stash 主同步",
      type: .subscription,
      source: "hk-sub",
      platform: .stash,
      tag: ["主力"],
      sync: true,
      upload: true,
      url: "https://gist.githubusercontent.com/alice/123/raw/stash-main"
    ),
    Artifact(
      name: "loon-bak",
      displayName: "Loon 备用",
      type: .file,
      source: "mihomo.yaml",
      platform: .loon,
      tag: ["备用"],
      sync: false,
      upload: true
    ),
  ]
  private var shares: [ShareRecord] = [
    ShareRecord(
      type: .subscription,
      name: "hk-sub",
      displayName: "香港主力分享",
      token: "tok-valid-001",
      mode: .forever
    ),
    ShareRecord(
      type: .collection,
      name: "daily-col",
      displayName: "已过期组合分享",
      token: "tok-expired-002",
      mode: .count,
      count: 2,
      usedCount: 2
    ),
  ]
  private var archives: [ArchiveEntry] = [
    ArchiveEntry(
      id: "arch-file-1",
      archivedAt: 1_735_000_000_000,
      itemType: .file,
      shareType: nil,
      name: "archived-config.yaml",
      displayName: "已归档配置",
      remark: "备份快照",
      tag: ["桌面"],
      snapshot: .object([
        "name": .string("archived-config.yaml"),
        "type": .string("mihomoConfig"),
      ])
    ),
    ArchiveEntry(
      id: "arch-sub-2",
      archivedAt: 1_735_000_100_000,
      itemType: .subscription,
      shareType: nil,
      name: "old-sub",
      displayName: "旧订阅",
      remark: nil,
      tag: nil,
      snapshot: .object(["name": .string("old-sub")])
    ),
  ]
  private var logs: [BackendLog] = [
    BackendLog(
      id: "log-1",
      time: 1_735_000_000_000,
      level: .info,
      message: "[Sub-Store] 后端启动完成"
    ),
    BackendLog(
      id: "log-2",
      time: 1_735_000_005_000,
      level: .error,
      message: "[Artifact] 同步超时，请检查代理"
    ),
  ]
  private var settingsValues: [String: JSONValue] = [
    "syncPlatform": .string("github"),
    "githubUser": .string("alice"),
    "gistToken": .string("ghp_test_token"),
    "gistUpload": .string("base64"),
    "githubProxy": .string("https://mirror.example.com"),
    "githubProxyRegex": .string("raw\\.githubusercontent\\.com"),
  ]

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let headers: [String: String]? =
      endpoint.pathSegments == ["api", "storage"] && endpoint.method == .get
      ? [
        "Content-Type": "application/json",
        "Content-Disposition": #"attachment; filename="sub-store-mac-backup.json""#,
      ]
      : nil
    let httpResponse = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: headers
    )!

    switch (endpoint.method, endpoint.pathSegments) {
    // Artifacts
    case (.get, ["api", "artifacts"]):
      return try decodeEnvelope(artifacts, endpoint: endpoint, response: httpResponse)
    case (.post, ["api", "artifacts"]):
      let body = decodeBodyObject(endpoint.body)
      let name = body["name"]?.stringValue ?? "new-artifact"
      let created = Artifact(
        name: name,
        displayName: body["displayName"]?.stringValue,
        type: .subscription,
        source: body["source"]?.stringValue,
        platform: .clashMeta,
        tag: ["主力"],
        sync: body["sync"]?.boolValue ?? true,
        cron: body["cron"]?.stringValue,
        upload: true,
        url: "https://gist.githubusercontent.com/alice/raw/\(name)"
      )
      artifacts.append(created)
      return try decodeEnvelope(created, endpoint: endpoint, response: httpResponse)
    case (.get, let segments)
    where segments.count == 3 && segments[0] == "api" && segments[1] == "artifact":
      let name = segments[2]
      let found = artifacts.first { $0.name == name } ?? Artifact(name: name)
      return try decodeEnvelope(found, endpoint: endpoint, response: httpResponse)
    case (.delete, let segments)
    where segments.count == 3 && segments[0] == "api" && segments[1] == "artifact":
      let name = segments[2]
      let removed = artifacts.first { $0.name == name } ?? Artifact(name: name)
      artifacts.removeAll { $0.name == name }
      let archive = ArchiveEntry(
        id: "arch-art-\(name)",
        archivedAt: Int64(Date.now.timeIntervalSince1970 * 1_000),
        itemType: .artifact,
        shareType: nil,
        name: name,
        displayName: removed.displayTitle,
        remark: nil,
        tag: removed.tag,
        snapshot: .object(["name": .string(name)])
      )
      archives.insert(archive, at: 0)
      let result = ArtifactDeletionResult(
        artifact: removed,
        remote: ArtifactRemoteDeletion(
          attempted: false,
          status: .notAttempted,
          placeholderFilename: nil,
          message: nil
        )
      )
      return try decodeEnvelope(result, endpoint: endpoint, response: httpResponse)
    case (.get, let segments)
    where segments.count == 4 && segments[0] == "api" && segments[1] == "sync"
      && segments[2] == "artifact":
      let name = segments[3]
      let found = artifacts.first { $0.name == name } ?? Artifact(name: name)
      return try decodeEnvelope(found, endpoint: endpoint, response: httpResponse)
    case (.get, ["api", "sync", "artifacts"]):
      return try endpoint.decode(Data(#"{"status":"success"}"#.utf8), httpResponse)

    // Shares
    case (.get, ["api", "tokens"]):
      return try decodeEnvelope(shares, endpoint: endpoint, response: httpResponse)
    case (.post, ["api", "token"]):
      let body = decodeBodyObject(endpoint.body)
      let payload = body["payload"]?.objectValue ?? [:]
      let token = payload["token"]?.stringValue ?? "generated-token"
      let type = ShareResourceType(rawValue: payload["type"]?.stringValue ?? "sub")
      let name = payload["name"]?.stringValue ?? "unknown"
      shares.append(
        ShareRecord(
          type: type,
          name: name,
          displayName: payload["displayName"]?.stringValue,
          token: token,
          mode: .count,
          count: 5,
          usedCount: 0
        )
      )
      return try decodeEnvelope(
        ShareCreationResult(token: token),
        endpoint: endpoint,
        response: httpResponse
      )

    // Archives
    case (.get, ["api", "archives"]):
      return try decodeEnvelope(archives, endpoint: endpoint, response: httpResponse)
    case (.get, let segments)
    where segments.count == 3 && segments[0] == "api" && segments[1] == "archives":
      let id = segments[2]
      let entry = archives.first { $0.id == id } ?? archives[0]
      return try decodeEnvelope(entry, endpoint: endpoint, response: httpResponse)
    case (.post, let segments)
    where segments.count == 4 && segments[0] == "api" && segments[1] == "archives"
      && segments[3] == "restore":
      let id = segments[2]
      if let index = archives.firstIndex(where: { $0.id == id }) {
        let entry = archives.remove(at: index)
        if entry.itemType == .artifact, let name = entry.name {
          artifacts.append(Artifact(name: name, displayName: entry.displayName, sync: true))
        }
        return try decodeEnvelope(entry, endpoint: endpoint, response: httpResponse)
      }
      return try endpoint.decode(Data(#"{"status":"success"}"#.utf8), httpResponse)
    case (.delete, let segments)
    where segments.count == 3 && segments[0] == "api" && segments[1] == "archives":
      let id = segments[2]
      let entry = archives.first { $0.id == id } ?? archives[0]
      archives.removeAll { $0.id == id }
      return try decodeEnvelope(entry, endpoint: endpoint, response: httpResponse)

    // Logs
    case (.get, ["api", "logs"]):
      let page = BackendLogPage(logs: logs, total: logs.count, maxCount: 1000)
      return try decodeEnvelope(page, endpoint: endpoint, response: httpResponse)
    case (.delete, ["api", "logs"]):
      logs.removeAll()
      return try endpoint.decode(Data(#"{"status":"success"}"#.utf8), httpResponse)

    // Age
    case (.post, ["api", "utils", "age", "key-pair"]):
      let pair = AgeKeyPair(
        type: AgeKeyType.x25519.rawValue,
        secretKey: "AGE-SECRET-KEY-1TESTSECRETKEYVALUE",
        publicKey: "age1generatedpublickeyfortest"
      )
      return try decodeEnvelope(pair, endpoint: endpoint, response: httpResponse)
    case (.post, ["api", "utils", "age", "public-key"]):
      let key = AgePublicKey(publicKey: "age1derivedpublickeyfortest")
      return try decodeEnvelope(key, endpoint: endpoint, response: httpResponse)

    // Settings & Storage Backup
    case (.get, ["api", "settings"]):
      return try decodeEnvelope(
        RemoteSettings(values: settingsValues),
        endpoint: endpoint,
        response: httpResponse
      )
    case (.patch, ["api", "settings"]):
      let patch = decodeBodyObject(endpoint.body)
      for (key, value) in patch {
        settingsValues[key] = value
      }
      return try decodeEnvelope(
        RemoteSettings(values: settingsValues),
        endpoint: endpoint,
        response: httpResponse
      )
    case (.get, ["api", "storage"]):
      let backupJSON = #"{"subs":[],"collections":[],"files":[],"settings":{"githubUser":"alice"}}"#
      return try endpoint.decode(Data(backupJSON.utf8), httpResponse)
    case (.post, ["api", "storage"]),
      (.get, ["api", "utils", "backup"]),
      (.get, ["api", "utils", "refresh"]):
      return try endpoint.decode(Data(#"{"status":"success"}"#.utf8), httpResponse)

    // Subscriptions / Collections / Files summaries
    case (.get, ["api", "subs"]):
      return try decodeEnvelope([Subscription](), endpoint: endpoint, response: httpResponse)
    case (.get, ["api", "collections"]):
      return try decodeEnvelope([Collection](), endpoint: endpoint, response: httpResponse)
    case (.get, ["api", "files"]):
      return try decodeEnvelope([FileDefinition](), endpoint: endpoint, response: httpResponse)

    default:
      return try endpoint.decode(Data(#"{"status":"success","data":[]}"#.utf8), httpResponse)
    }
  }

  private func decodeBodyObject(_ body: Data?) -> [String: JSONValue] {
    guard let body else { return [:] }
    return (try? JSONDecoder().decode([String: JSONValue].self, from: body)) ?? [:]
  }

  private func decodeEnvelope<T: Encodable, Response: Sendable>(
    _ payload: T,
    endpoint: Endpoint<Response>,
    response: HTTPURLResponse
  ) throws -> Response {
    let data = try JSONEncoder().encode(Phase4ParityEnvelope(status: "success", data: payload))
    return try endpoint.decode(data, response)
  }
}

private struct Phase4ParityEnvelope<T: Encodable>: Encodable {
  let status: String
  let data: T
}

private struct Phase4MockIconCollectionLoader: IconCollectionLoading {
  func load(from url: URL, timeout: TimeInterval) async throws -> IconLibraryCollection {
    IconLibraryCollection(
      name: url.lastPathComponent == "custom.json" ? "Custom Icons" : "QureColor",
      description: "测试图标集",
      icons: [
        IconLibraryItem(
          name: "HongKong",
          url: "https://raw.githubusercontent.com/Koolson/Qure/master/IconSet/Color/Hong_Kong.png",
          systemImage: nil
        ),
        IconLibraryItem(
          name: "Japan",
          url: "https://raw.githubusercontent.com/Koolson/Qure/master/IconSet/Color/Japan.png",
          systemImage: nil
        ),
      ]
    )
  }
}

private final class Phase4InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [String: Data] = [:]

  func set(_ data: Data, for key: String) throws {
    lock.lock()
    defer { lock.unlock() }
    storage[key] = data
  }

  func data(for key: String) throws -> Data? {
    lock.lock()
    defer { lock.unlock() }
    return storage[key]
  }

  func removeValue(for key: String) throws {
    lock.lock()
    defer { lock.unlock() }
    storage.removeValue(forKey: key)
  }
}
