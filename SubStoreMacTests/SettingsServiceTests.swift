import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct SettingsServiceTests {
  @Test
  func 数值字符串与数字设置可以统一映射() throws {
    let settings = try JSONDecoder().decode(
      RemoteSettings.self,
      from: Data(
        """
        {
          "defaultTimeout":15000,
          "logsMaxCount":"1000",
          "appearanceSetting":{
            "isSimpleMode":true,
            "futureField":"keep"
          }
        }
        """.utf8
      )
    )
    let draft = SettingsDraft(settings: settings)

    #expect(draft.defaultTimeout == "15000")
    #expect(draft.logsMaxCount == "1000")
    #expect(draft.isSimpleMode)
    #expect(settings.object("appearanceSetting")["futureField"] == .string("keep"))
  }

  @Test
  func 设置字段映射覆盖Web主要分组且只提交增量字段() throws {
    var draft = SettingsDraft()
    draft.gistToken = "SECRET"
    draft.ageSecretKey = "AGE-SECRET"

    #expect(
      Set(draft.githubPatch.keys)
        == [
          "syncPlatform", "githubUser", "gistToken", "gistUpload",
          "gistDownloadTokenStrategy", "age-secret-key", "githubApiUrl",
          "githubApiTimeout", "artifactSyncBatchSize", "githubProxy",
          "githubProxyRegex",
        ]
    )
    #expect(
      Set(draft.requestPatch.keys)
        == [
          "defaultProxy", "defaultUserAgent", "defaultFlowUserAgent",
          "defaultTimeout", "backendRequestConcurrency",
          "backendRequestConcurrencyWaitTime",
        ]
    )
    #expect(
      Set(draft.cachePatch.keys)
        == [
          "cacheThreshold", "resourceCacheTtl", "headersCacheTtl",
          "scriptCacheTtl", "logsMaxCount",
        ]
    )
    #expect(Set(draft.appearancePatch.keys) == ["appearanceSetting"])

    let data = try JSONEncoder().encode(SettingsPatch(values: draft.appearancePatch))
    let object = try #require(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    #expect(Set(object.keys) == ["appearanceSetting"])
  }

  @Test
  func 外观设置完整映射Web字段并兼容旧常用配置开关() throws {
    let settings = try JSONDecoder().decode(
      RemoteSettings.self,
      from: Data(
        """
        {
          "appearanceSetting":{
            "isSimpleMode":true,
            "isLeftRight":true,
            "isDefaultIcon":true,
            "isShowIcon":false,
            "iconFit":"cover",
            "isIconColor":true,
            "isSimpleReicon":false,
            "isSimpleShowRemark":true,
            "isSubItemMenuFold":false,
            "showFloatingRefreshButton":false,
            "showFloatingAddButton":false,
            "createItemPosition":"top",
            "displayPreviewInWebPage":false,
            "invalidShareFakeNode":true,
            "subProgressStyle":"background",
            "hidePublicLinkActionButton":true,
            "editorGroupingMode":"always",
            "isEditorCommon":false,
            "actionButtonsDisplayMode":"compact",
            "manualSubscriptionsDisplayMode":"expanded",
            "istabBar":true,
            "istabBar2":true,
            "istabBar3":true,
            "listPageViewMode":"dual-column",
            "listPageViewModeInWideScreenNarrowMode":"single-column",
            "useNarrowModeOnWideScreen":true
          }
        }
        """.utf8
      )
    )

    let draft = SettingsDraft(settings: settings)
    #expect(draft.isSimpleMode)
    #expect(draft.isLeftRight)
    #expect(draft.isDefaultIcon)
    #expect(!draft.isShowIcon)
    #expect(draft.iconFit == .cover)
    #expect(draft.editorGroupingMode == .always)
    #expect(draft.editorCommonDisplayMode == .hidden)
    #expect(draft.actionButtonsDisplayMode == .compact)
    #expect(draft.manualSubscriptionsDisplayMode == .expanded)
    #expect(draft.createItemPosition == .top)
    #expect(draft.listPageViewMode == .dualColumn)
    #expect(draft.listPageViewModeInWideScreenNarrowMode == .singleColumn)
    #expect(draft.useNarrowModeOnWideScreen)

    let appearance = try #require(draft.appearancePatch["appearanceSetting"])
    guard case .object(let values) = appearance else {
      Issue.record("appearanceSetting 必须编码为对象")
      return
    }
    #expect(
      Set(values.keys)
        == [
          "isSimpleMode", "isLeftRight", "isDefaultIcon", "isShowIcon",
          "iconFit", "isIconColor", "isSimpleReicon", "isSimpleShowRemark",
          "isSubItemMenuFold", "showFloatingRefreshButton",
          "showFloatingAddButton", "createItemPosition",
          "displayPreviewInWebPage", "invalidShareFakeNode",
          "subProgressStyle", "hidePublicLinkActionButton",
          "editorGroupingMode", "editorCommonDisplayMode", "isEditorCommon",
          "actionButtonsDisplayMode", "manualSubscriptionsDisplayMode",
          "istabBar", "istabBar2", "istabBar3", "listPageViewMode",
          "listPageViewModeInWideScreenNarrowMode", "useNarrowModeOnWideScreen",
        ]
    )
  }

  @Test
  func 设置读取增量更新Gist和完整备份契约完整() async throws {
    let client = SettingsContractClient(
      responses: [
        #"{"status":"success","data":{"githubUser":"test-user"}}"#,
        #"{"status":"success","data":{"defaultTimeout":"20000"}}"#,
        #"{"status":"success"}"#,
        #"{"status":"success"}"#,
        #"{"subscriptions":[]}"#,
        #"{"status":"success"}"#,
        #"{"status":"success"}"#,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com/prefix"))
    let service = SettingsService(client: client)

    _ = try await service.get(baseURL: baseURL)
    _ = try await service.update(
      ["defaultTimeout": .string("20000")],
      baseURL: baseURL
    )
    try await service.syncGist(
      action: .upload,
      encode: .age,
      baseURL: baseURL
    )
    try await service.syncGist(
      action: .download,
      keep: [
        "settings.gistDownloadTokenStrategy",
        "settings.gistToken",
      ],
      tokenStrategy: .keep,
      baseURL: baseURL
    )
    let backup = try await service.downloadStorage(baseURL: baseURL)
    try await service.restoreStorage(
      content: String(decoding: backup.data, as: UTF8.self),
      baseURL: baseURL
    )
    try await service.refresh(baseURL: baseURL)

    #expect(
      await client.paths()
        == [
          ["api", "settings"],
          ["api", "settings"],
          ["api", "utils", "backup"],
          ["api", "utils", "backup"],
          ["api", "storage"],
          ["api", "storage"],
          ["api", "utils", "refresh"],
        ]
    )
    #expect(
      await client.methods()
        == [.get, .patch, .get, .get, .get, .post, .get]
    )
    #expect(
      await client.queries()[2]
        == [
          URLQueryItem(name: "action", value: "upload"),
          URLQueryItem(name: "encode", value: "age"),
        ]
    )
    #expect(
      await client.queries()[3]
        == [
          URLQueryItem(name: "action", value: "download"),
          URLQueryItem(
            name: "keep",
            value: "settings.gistDownloadTokenStrategy,settings.gistToken"
          ),
          URLQueryItem(name: "tokenStrategy", value: "keep"),
        ]
    )
    #expect(await client.timeouts()[2] == 120)
    #expect(await client.timeouts()[4] == 120)
  }

  @Test
  func age密钥生成和公钥派生使用正确字段() async throws {
    let client = SettingsContractClient(
      responses: [
        """
        {
          "status":"success",
          "data":{
            "type":"x25519",
            "age-secret-key":"AGE-SECRET",
            "age-public-key":"age1public"
          }
        }
        """,
        #"{"status":"success","data":{"age-public-key":"age1public"}}"#,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    let service = AgeService(client: client)

    let pair = try await service.generateKeyPair(type: .x25519, baseURL: baseURL)
    let publicKey = try await service.derivePublicKey(
      secretKey: pair.secretKey,
      baseURL: baseURL
    )

    #expect(pair.publicKey == "age1public")
    #expect(publicKey.publicKey == "age1public")
    #expect(
      await client.paths()
        == [
          ["api", "utils", "age", "key-pair"],
          ["api", "utils", "age", "public-key"],
        ]
    )
    let body = try #require(await client.bodies()[1])
    let object = try #require(
      JSONSerialization.jsonObject(with: body) as? [String: String]
    )
    #expect(object["age-secret-key"] == "AGE-SECRET")
  }

  @Test @MainActor
  func 备份恢复会拒绝非法结构和超大文件() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = SettingsStore()
    store.configure(
      client: SettingsContractClient(responses: [#"{"status":"success"}"#]),
      baseURL: baseURL,
      profileID: nil
    )

    #expect(!(await store.restoreBackup(data: Data("not-json".utf8))))
    #expect(
      !(await store.restoreBackup(data: Data(repeating: 0, count: 20 * 1_024 * 1_024 + 1)))
    )
    #expect(await store.restoreBackup(data: Data(#"{"subscriptions":[]}"#.utf8)))
  }

  @Test @MainActor
  func 远端敏感设置会同步到系统钥匙串抽象并缓存同步平台() async throws {
    let suite = "SettingsServiceTests.SyncPlatform.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let profileID = UUID()
    let secureStore = SettingsInMemorySecureStore()
    let client = SettingsContractClient(
      responses: [
        """
        {
          "status":"success",
          "data":{
            "syncPlatform":"gitlab",
            "gistToken":"TOKEN",
            "age-secret-key":"AGE-SECRET"
          }
        }
        """,
        """
        {
          "status":"success",
          "data":{
            "syncPlatform":"github",
            "gistToken":"ghp_new_token",
            "age-secret-key":"AGE-SECRET"
          }
        }
        """,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = SettingsStore()
    store.configure(
      client: client,
      baseURL: baseURL,
      profileID: profileID,
      secureStore: secureStore,
      defaults: defaults
    )

    await store.load(force: true)

    #expect(secureStore.string(for: "settings.\(profileID).gist-token") == "TOKEN")
    #expect(
      secureStore.string(for: "settings.\(profileID).age-secret-key") == "AGE-SECRET"
    )
    #expect(SettingsStore.cachedSyncPlatform(for: profileID, defaults: defaults) == "gitlab")
    #expect(SettingsStore.cachedGistToken(for: profileID, secureStore: secureStore) == "TOKEN")

    var updatedDraft = store.draft
    updatedDraft.syncPlatform = "github"
    updatedDraft.gistToken = "ghp_new_token"
    #expect(await store.saveGitHub(updatedDraft))
    #expect(SettingsStore.cachedSyncPlatform(for: profileID, defaults: defaults) == "github")
    #expect(
      SettingsStore.cachedGistToken(for: profileID, secureStore: secureStore) == "ghp_new_token"
    )
  }
}

private actor SettingsContractClient: APIClient {
  private var responseData: [Data]
  private var recordedPaths: [[String]] = []
  private var recordedMethods: [HTTPMethod] = []
  private var recordedQueries: [[URLQueryItem]] = []
  private var recordedBodies: [Data?] = []
  private var recordedTimeouts: [TimeInterval] = []

  init(responses: [String]) {
    responseData = responses.map { Data($0.utf8) }
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    recordedPaths.append(endpoint.pathSegments)
    recordedMethods.append(endpoint.method)
    recordedQueries.append(endpoint.queryItems)
    recordedBodies.append(endpoint.body)
    recordedTimeouts.append(endpoint.timeout)
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(responseData.removeFirst(), response)
  }

  func paths() -> [[String]] { recordedPaths }
  func methods() -> [HTTPMethod] { recordedMethods }
  func queries() -> [[URLQueryItem]] { recordedQueries }
  func bodies() -> [Data?] { recordedBodies }
  func timeouts() -> [TimeInterval] { recordedTimeouts }
}

private final class SettingsInMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  func set(_ data: Data, for key: String) {
    lock.withLock { values[key] = data }
  }

  func data(for key: String) -> Data? {
    lock.withLock { values[key] }
  }

  func removeValue(for key: String) {
    _ = lock.withLock { values.removeValue(forKey: key) }
  }

  func string(for key: String) -> String? {
    lock.withLock {
      values[key].flatMap { String(data: $0, encoding: .utf8) }
    }
  }
}
