import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct AppStateEnvironmentRefreshTests {
  // MARK: - 1. 刷新后端缓存自动刷新环境与左下角版本号

  @Test
  func 刷新后端缓存成功后重新探测环境并更新左下角版本号() async throws {
    let suite = "EnvRefresh.CacheSuccess.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 1_000))
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false)
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    _ = try await appState.addAndConnectBackend(
      address: "https://cache-refresh.substore.local",
      name: "主力后端"
    )
    #expect(appState.backendEnvironmentSummary == "Node v2.46.1")
    #expect(appState.environment?.supportsTags == false)
    #expect(appState.lastEnvironmentRefreshedAt == Date(timeIntervalSince1970: 1_000))

    // 后端升级至 2.46.2 且开启 tags 特性；即使在 3 秒防抖内，刷新缓存仍强制探测
    clock.advance(by: 1)
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.2", tags: true))
    )

    try await appState.refreshBackendCache()

    #expect(appState.phase == .connected)
    #expect(appState.environment?.version == "2.46.2")
    #expect(appState.environment?.supportsTags == true)
    #expect(appState.backendEnvironmentSummary == "Node v2.46.2")
    #expect(appState.lastEnvironmentRefreshedAt == Date(timeIntervalSince1970: 1_001))
    #expect(
      await client.recordedPaths == ["/api/utils/env", "/api/utils/refresh", "/api/utils/env"]
    )
  }

  @Test
  func 刷新后端缓存后环境探测偶发失败时缓存刷新仍成功且保留原环境() async throws {
    let suite = "EnvRefresh.CacheEnvFail.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 2_000))
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false)
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    _ = try await appState.addAndConnectBackend(
      address: "https://cache-fail.substore.local",
      name: "主力后端"
    )
    let originalEnvironment = appState.environment

    clock.advance(by: 5)
    await client.setEnvResponse(.failure(NetworkError.timedOut))

    // refreshBackendCache 必须成功完成且保留原有 environment 与 connected 阶段
    try await appState.refreshBackendCache()

    #expect(appState.phase == .connected)
    #expect(appState.environment == originalEnvironment)
    #expect(appState.backendEnvironmentSummary == "Node v2.46.1")
    #expect(appState.lastEnvironmentRefreshedAt == Date(timeIntervalSince1970: 2_000))
  }

  // MARK: - 2. 切后端竞态隔离

  @Test
  func 切后端竞态下旧静默探测响应不污染新后端环境() async throws {
    let suite = "EnvRefresh.SwitchRace.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 3_000))
    let hostA = "backend-a.substore.local"
    let hostB = "backend-b.substore.local"
    let gateA = EnvProbeGate()
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.45.0", tags: false),
      hostResponses: [
        hostA: .success(Self.envJSON(backend: "Node", version: "2.45.0", tags: false)),
        hostB: .success(Self.envJSON(backend: "Deno", version: "2.46.5", tags: true)),
      ]
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let profileA = BackendProfile(
      id: UUID(),
      name: "后端 A",
      baseURL: try #require(URL(string: "https://\(hostA)")),
      createdAt: .now
    )
    let profileB = BackendProfile(
      id: UUID(),
      name: "后端 B",
      baseURL: try #require(URL(string: "https://\(hostB)")),
      createdAt: .now
    )
    try profileStore.save(profileA, makeCurrent: true)
    try profileStore.save(profileB, makeCurrent: false)

    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    await appState.bootstrap()
    #expect(appState.currentProfile?.id == profileA.id)
    #expect(appState.backendEnvironmentSummary == "Node v2.45.0")

    // 推进时钟后对后端 A 发起静默探测并在网络层挂起，返回不同的旧版本
    clock.advance(by: 10)
    await client.setHostResponse(
      hostA,
      response: .success(Self.envJSON(backend: "Node", version: "2.45.9", tags: false))
    )
    await client.setGate(gateA, forHost: hostA)

    let staleRefreshTask = Task {
      await appState.refreshEnvironmentSilently()
    }
    await gateA.waitUntilEntered()

    // 竞态期间用户切换至后端 B
    appState.switchBackend(to: profileB)
    for _ in 0..<100 {
      if appState.currentProfile?.id == profileB.id && !appState.isSwitchingBackend {
        break
      }
      await Task.yield()
    }
    #expect(appState.currentProfile?.id == profileB.id)
    #expect(appState.backendEnvironmentSummary == "Deno v2.46.5")

    // 放行后端 A 的迟到响应，验证绝不污染后端 B 的 environment
    await gateA.release()
    let staleResult = await staleRefreshTask.value
    #expect(staleResult == nil)
    #expect(appState.currentProfile?.id == profileB.id)
    #expect(appState.environment?.backend == "Deno")
    #expect(appState.environment?.version == "2.46.5")
    #expect(appState.backendEnvironmentSummary == "Deno v2.46.5")
  }

  // MARK: - 3. 生命周期触发、冷启动短防抖与并发去重

  @Test
  func 生命周期唤醒切回前台与重新打开窗口触发逻辑及冷启动短防抖() async throws {
    let suite = "EnvRefresh.Lifecycle.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 10_000))
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false)
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let profile = BackendProfile(
      id: UUID(),
      name: "本地后端",
      baseURL: try #require(URL(string: "https://lifecycle.substore.local")),
      createdAt: .now
    )
    try profileStore.save(profile, makeCurrent: true)

    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    // 1. 冷启动 bootstrap 完成
    await appState.bootstrap()
    #expect(appState.phase == .connected)
    #expect(appState.backendEnvironmentSummary == "Node v2.46.1")
    #expect(await client.envProbeCount == 1)

    // 2. 冷启动紧接的首次激活、窗口初次挂载以及 3 秒内的快速切出切回均应跳过，不重复双发
    clock.advance(by: 1)
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.2", tags: true))
    )
    #expect(await appState.handleApplicationDidBecomeActive() == nil)
    #expect(await appState.handleMainWindowOpened() == nil)
    appState.handleApplicationDidResignActive()
    #expect(await appState.handleApplicationDidBecomeActive() == nil)
    #expect(await client.envProbeCount == 1)
    #expect(appState.backendEnvironmentSummary == "Node v2.46.1")

    // 3. 切离前台超过 3 秒后切回 -> 立即刷新后端版本
    clock.advance(by: 3)
    appState.handleApplicationDidResignActive()
    let activatedEnv = await appState.handleApplicationDidBecomeActive()
    #expect(activatedEnv?.version == "2.46.2")
    #expect(appState.backendEnvironmentSummary == "Node v2.46.2")
    #expect(await client.envProbeCount == 2)

    // 4. 系统休眠唤醒 -> 即使距上次刷新不足 3 秒也强制刷新
    clock.advance(by: 1)
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.3", tags: true))
    )
    let wakeEnv = await appState.handleSystemDidWake()
    #expect(wakeEnv?.version == "2.46.3")
    #expect(appState.backendEnvironmentSummary == "Node v2.46.3")
    #expect(await client.envProbeCount == 3)

    // 5. 主窗口从关闭状态重新打开（超过 3 秒防抖）-> 立即刷新
    clock.advance(by: 4)
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.4", tags: true))
    )
    let reopenedEnv = await appState.handleMainWindowOpened()
    #expect(reopenedEnv?.version == "2.46.4")
    #expect(appState.backendEnvironmentSummary == "Node v2.46.4")
    #expect(await client.envProbeCount == 4)

    // 6. 未记录切离前台，但距上次刷新超过 5 分钟（300 秒）后再次激活 -> 触发刷新
    clock.advance(by: 301)
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.5", tags: true))
    )
    let staleActivatedEnv = await appState.handleApplicationDidBecomeActive()
    #expect(staleActivatedEnv?.version == "2.46.5")
    #expect(appState.backendEnvironmentSummary == "Node v2.46.5")
    #expect(await client.envProbeCount == 5)
  }

  @Test
  func 并发静默探测去重仅发出一次网络请求() async throws {
    let suite = "EnvRefresh.Dedup.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 20_000))
    let host = "dedup.substore.local"
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false)
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    _ = try await appState.addAndConnectBackend(
      address: "https://\(host)",
      name: "去重后端"
    )
    #expect(await client.envProbeCount == 1)

    clock.advance(by: 10)
    let gate = EnvProbeGate()
    await client.setEnvResponse(
      .success(Self.envJSON(backend: "Node", version: "2.46.9", tags: true))
    )
    await client.setGate(gate, forHost: host)

    let task1 = Task { await appState.refreshEnvironmentSilently() }
    let task2 = Task { await appState.refreshEnvironmentSilently() }
    let task3 = Task { await appState.refreshEnvironmentSilently(force: true) }

    await gate.waitUntilEntered()
    await Task.yield()
    #expect(await client.envProbeCount == 2)

    await gate.release()
    let results = await [task1.value, task2.value, task3.value]
    #expect(results.allSatisfy { $0?.version == "2.46.9" })
    #expect(await client.envProbeCount == 2)
    #expect(appState.backendEnvironmentSummary == "Node v2.46.9")
  }

  // MARK: - 4. 测试连接同步当前后端环境

  @Test
  func 测试连接当前后端成功时同步更新环境_测试非当前后端不污染() async throws {
    let suite = "EnvRefresh.TestBackend.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let clock = ManualTestClock(Date(timeIntervalSince1970: 30_000))
    let hostA = "active.substore.local"
    let hostB = "other.substore.local"
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false),
      hostResponses: [
        hostA: .success(Self.envJSON(backend: "Node", version: "2.46.1", tags: false)),
        hostB: .success(Self.envJSON(backend: "Deno", version: "2.99.0", tags: true)),
      ]
    )
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: EnvRefreshMemorySecureStore()
    )
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero,
      nowProvider: { clock.now }
    )

    let activeProfile = try await appState.addAndConnectBackend(
      address: "https://\(hostA)",
      name: "当前后端"
    )
    let otherProfile = BackendProfile(
      id: UUID(),
      name: "备用后端",
      baseURL: try #require(URL(string: "https://\(hostB)")),
      createdAt: .now
    )

    // 测试非当前后端 -> 不覆盖当前后端环境
    let otherResult = await appState.testBackend(otherProfile)
    if case .succeeded(let env) = otherResult {
      #expect(env.version == "2.99.0")
    } else {
      Issue.record("预期备用后端探测成功")
    }
    #expect(appState.backendEnvironmentSummary == "Node v2.46.1")

    // 测试当前后端 -> 同步更新当前后端环境与刷新时间戳
    clock.advance(by: 5)
    await client.setHostResponse(
      hostA,
      response: .success(Self.envJSON(backend: "Node", version: "2.46.8", tags: true))
    )
    let activeResult = await appState.testBackend(activeProfile)
    if case .succeeded(let env) = activeResult {
      #expect(env.version == "2.46.8")
    } else {
      Issue.record("预期当前后端探测成功")
    }
    #expect(appState.environment?.version == "2.46.8")
    #expect(appState.backendEnvironmentSummary == "Node v2.46.8")
    #expect(appState.lastEnvironmentRefreshedAt == Date(timeIntervalSince1970: 30_005))
  }

  // MARK: - 5. SettingsStore.refreshCache() 返回值与标签能力热更新

  @Test
  func settingsStoreRefreshCache正确返回成功与失败布尔值() async throws {
    let baseURL = try #require(URL(string: "https://settings-cache.substore.local"))

    // 未连接时返回 false
    let unboundStore = SettingsStore()
    let unboundResult = await unboundStore.refreshCache()
    #expect(!unboundResult)
    if case .failed = unboundStore.writeState {
      // expected
    } else {
      Issue.record("未连接后端时 refreshCache 应进入失败态")
    }

    // 成功时返回 true
    let client = ScriptedEnvRefreshAPIClient(
      initialEnvJSON: Self.envJSON(backend: "Node", version: "2.46.1", tags: false)
    )
    let store = SettingsStore()
    store.bindContext(
      "ctx-cache-bool",
      client: client,
      baseURL: baseURL,
      profileID: UUID(),
      secureStore: EnvRefreshMemorySecureStore()
    )
    let succeeded = await store.refreshCache()
    #expect(succeeded)
    #expect(store.writeState == .succeeded(L10n.tr("Artifact Store 已刷新，资源缓存已清理")))

    // 失败时返回 false
    await client.setRefreshError(NetworkError.timedOut)
    let failed = await store.refreshCache()
    #expect(!failed)
    if case .failed = store.writeState {
      // expected
    } else {
      Issue.record("刷新失败时 refreshCache 应进入失败态")
    }
  }

  @Test
  func tagManagerController感知supportsTags热升级并拉取权威标签摘要() async throws {
    let baseURL = try #require(URL(string: "https://tag-upgrade.substore.local"))
    let profile = BackendProfile(
      id: UUID(),
      name: "升级后端",
      baseURL: baseURL,
      createdAt: .now
    )
    let client = TagUpgradeMockAPIClient()
    let tabStores = AppTabStores()
    tabStores.bindContext("ctx-tag-upgrade", client: client, profile: profile)
    let syncBus = ResourceSyncBus()

    let controller = TagManagerController(
      client: client,
      baseURL: baseURL,
      supportsTagsAPI: false,
      includeShares: false,
      tabStores: tabStores,
      syncBus: syncBus,
      previewDebounceDuration: .zero
    )
    await controller.loadInitialData()
    #expect(!controller.supportsTagsAPI)
    #expect(await client.tagSummaryRequests == 0)

    await controller.updateCapabilities(supportsTagsAPI: true, includeShares: true)
    #expect(controller.supportsTagsAPI)
    #expect(controller.includeShares)
    #expect(await client.tagSummaryRequests == 1)
    #expect(tabStores.settings.tagOrder == ["VIP", "HK"])
    #expect(tabStores.settings.customTags == ["CustomTag"])
  }

  private static func envJSON(backend: String, version: String, tags: Bool) -> String {
    #"{"status":"success","data":{"backend":"\#(backend)","version":"\#(version)","feature":{"share":true,"archive":true,"tags":\#(tags ? "true" : "false")}}}"#
  }
}

// MARK: - 测试辅助桩

private final class ManualTestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var current: Date

  init(_ initial: Date) {
    self.current = initial
  }

  var now: Date {
    lock.withLock { current }
  }

  func advance(by seconds: TimeInterval) {
    lock.withLock {
      current = current.addingTimeInterval(seconds)
    }
  }
}

private actor EnvProbeGate {
  private var entered = false
  private var released = false
  private var enterWaiter: CheckedContinuation<Void, Never>?
  private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

  func enterAndWait() async {
    entered = true
    enterWaiter?.resume()
    enterWaiter = nil
    if released { return }
    await withCheckedContinuation { continuation in
      releaseWaiters.append(continuation)
    }
  }

  func waitUntilEntered() async {
    if entered { return }
    await withCheckedContinuation { continuation in
      enterWaiter = continuation
    }
  }

  func release() {
    released = true
    let waiters = releaseWaiters
    releaseWaiters.removeAll()
    for waiter in waiters {
      waiter.resume()
    }
  }
}

private actor ScriptedEnvRefreshAPIClient: APIClient {
  private var defaultEnvResponse: Result<String, Error>
  private var hostEnvResponses: [String: Result<String, Error>]
  private var hostGates: [String: EnvProbeGate] = [:]
  private var refreshError: Error?
  private(set) var envProbeCount = 0
  private(set) var recordedPaths: [String] = []

  init(
    initialEnvJSON: String,
    hostResponses: [String: Result<String, Error>] = [:]
  ) {
    self.defaultEnvResponse = .success(initialEnvJSON)
    self.hostEnvResponses = hostResponses
  }

  func setEnvResponse(_ response: Result<String, Error>) {
    defaultEnvResponse = response
  }

  func setHostResponse(_ host: String, response: Result<String, Error>) {
    hostEnvResponses[host] = response
  }

  func setGate(_ gate: EnvProbeGate?, forHost host: String) {
    hostGates[host] = gate
  }

  func setRefreshError(_ error: Error?) {
    refreshError = error
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let path = "/" + endpoint.pathSegments.joined(separator: "/")
    recordedPaths.append(path)
    let http = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!

    switch path {
    case "/api/utils/env":
      envProbeCount += 1
      let host = baseURL.host ?? ""
      let gate = hostGates[host]
      let selected = hostEnvResponses[host] ?? defaultEnvResponse
      if let gate {
        await gate.enterAndWait()
      }
      let json = try selected.get()
      return try endpoint.decode(Data(json.utf8), http)

    case "/api/utils/refresh":
      if let refreshError {
        throw refreshError
      }
      let json = #"{"status":"success"}"#
      return try endpoint.decode(Data(json.utf8), http)

    default:
      throw NetworkError.invalidResponse
    }
  }
}

private actor TagUpgradeMockAPIClient: APIClient {
  private(set) var tagSummaryRequests = 0

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let path = "/" + endpoint.pathSegments.joined(separator: "/")
    let http = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    let json: String
    switch path {
    case "/api/tags":
      tagSummaryRequests += 1
      json =
        #"{"status":"success","data":{"tags":[],"tagOrder":["VIP","HK"],"customTags":["CustomTag"]}}"#
    case "/api/settings":
      json = #"{"status":"success","data":{}}"#
    case "/api/subs", "/api/collections", "/api/files", "/api/artifacts", "/api/tokens",
      "/api/archives":
      json = #"{"status":"success","data":[]}"#
    default:
      json = #"{"status":"success","data":[]}"#
    }
    return try endpoint.decode(Data(json.utf8), http)
  }
}

private final class EnvRefreshMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [String: Data] = [:]

  func set(_ data: Data, for key: String) throws {
    lock.withLock { storage[key] = data }
  }

  func data(for key: String) throws -> Data? {
    lock.withLock { storage[key] }
  }

  func removeValue(for key: String) throws {
    lock.withLock { _ = storage.removeValue(forKey: key) }
  }
}
