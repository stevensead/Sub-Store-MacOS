import AppKit
import CoreGraphics
import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct DeviceFeedbackRegressionTests {
  // MARK: - 任务 3：全局 Tab 缓存策略、切换后端清空、标脏静默刷新与流量 TTL 保护

  @Test
  @MainActor
  func 相同Context重复调用loadIfNeeded不重复发网络请求且切换Context会清空重拉() async throws {
    let client = CountingCacheAPIClient()
    let baseURLA = try #require(URL(string: "https://backend-a.example.com"))
    let baseURLB = try #require(URL(string: "https://backend-b.example.com"))

    let clock = MutableClock(now: Date(timeIntervalSince1970: 1_750_000_000))
    let store = SubscriptionsStore(nowProvider: { clock.now })

    // 1. 首次绑定上下文 A 并加载
    store.bindContext("ctx-A", client: client, baseURL: baseURLA)
    await store.loadIfNeeded()

    let initialSubRequests = await client.count(forPath: "api/subs")
    let initialColRequests = await client.count(forPath: "api/collections")
    #expect(initialSubRequests == 1)
    #expect(initialColRequests == 1)
    #expect(store.loadedContextID == "ctx-A")
    #expect(store.subscriptions.map(\.name) == ["Sub-ctx-A"])

    // 等待首屏流量懒加载写入缓存
    try await waitUntil {
      if case .available = store.flowStates["Sub-ctx-A"] { return true }
      return false
    }
    let initialFlowRequests = await client.count(forPathPrefix: "api/sub/flow/")
    #expect(initialFlowRequests == 1)
    #expect(store.isFlowCacheValid(for: "Sub-ctx-A"))

    // 2. 模拟切 Tab 回来：同 context 再次 bindContext + loadIfNeeded 必须 0 网络请求秒开
    store.bindContext("ctx-A", client: client, baseURL: baseURLA)
    await store.loadIfNeeded()
    store.requestFlowIfNeeded(for: "Sub-ctx-A")

    #expect(await client.count(forPath: "api/subs") == 1)
    #expect(await client.count(forPath: "api/collections") == 1)
    #expect(await client.count(forPathPrefix: "api/sub/flow/") == 1)

    // 3. 收到 ResourceSyncBus 外部变更标脏后，下次 loadIfNeeded 触发静默刷新且保留未过期流量缓存
    store.markNeedsReload()
    #expect(store.needsReload)
    await store.loadIfNeeded()

    #expect(await client.count(forPath: "api/subs") == 2)
    #expect(store.needsReload == false)
    #expect(store.loadState == .loaded)
    // 未过期（TTL 10 分钟内）的流量缓存绝对不能被清空或重新请求
    if case .available = store.flowStates["Sub-ctx-A"] {
      // ok
    } else {
      Issue.record("静默刷新期间不应清空未过期的流量缓存")
    }
    #expect(await client.count(forPathPrefix: "api/sub/flow/") == 1)

    // 4. 超过 10 分钟 TTL 后，再次请求会触发重新拉取
    clock.now = clock.now.addingTimeInterval(SubscriptionsStore.flowCacheTTL + 5)
    #expect(!store.isFlowCacheValid(for: "Sub-ctx-A"))
    store.requestFlowIfNeeded(for: "Sub-ctx-A")
    try await waitUntil {
      await client.count(forPathPrefix: "api/sub/flow/") == 2
    }

    // 5. 切换至后端上下文 B：必须先清空旧后端缓存与流量，再拉取新后端
    store.bindContext("ctx-B", client: client, baseURL: baseURLB)
    #expect(store.subscriptions.isEmpty)
    #expect(store.flowStates.isEmpty)
    #expect(store.loadedContextID == nil)

    await store.loadIfNeeded()
    #expect(store.loadedContextID == "ctx-B")
    #expect(store.subscriptions.map(\.name) == ["Sub-ctx-B"])
    #expect(await client.count(forPath: "api/subs") == 3)
  }

  @Test
  @MainActor
  func appTabStores响应ResourceSyncBus按依赖精准标脏() async throws {
    let tabStores = AppTabStores()
    let bus = ResourceSyncBus()

    // 订阅模块自身修改：不应自我标脏，仅标脏下游依赖（文件、分享、同步、设置归档数）
    bus.notifySubscriptionsChanged(source: .subscriptions)
    tabStores.handleSubscriptionsChanged(source: bus.lastSubscriptionsSource)
    #expect(!tabStores.subscriptions.needsReload)
    #expect(tabStores.files.needsReload)
    #expect(tabStores.shares.needsReload)
    #expect(tabStores.artifacts.needsReload)
    #expect(tabStores.settings.archiveCountNeedsReload)

    // 外部（如归档恢复 / Gist 恢复）通知所有资源变更：所有 Store 均标脏
    bus.notifyAllChanged()
    tabStores.handleSubscriptionsChanged(source: bus.lastSubscriptionsSource)
    #expect(tabStores.subscriptions.needsReload)
  }

  @Test
  @MainActor
  func filesStore与SharesStore与ArtifactsStore支持同Context零重拉与标脏静默刷新() async throws {
    let client = CountingCacheAPIClient()
    let baseURL = try #require(URL(string: "https://backend-a.example.com"))

    let filesStore = FilesStore()
    filesStore.bindContext("ctx-1", client: client, baseURL: baseURL)
    await filesStore.loadIfNeeded()
    await filesStore.loadIfNeeded()
    #expect(await client.count(forPath: "api/files") == 1)

    filesStore.markNeedsReload()
    await filesStore.loadIfNeeded()
    #expect(await client.count(forPath: "api/files") == 2)

    let sharesStore = SharesStore()
    sharesStore.bindContext("ctx-1", client: client, baseURL: baseURL)
    await sharesStore.loadIfNeeded()
    await sharesStore.loadIfNeeded()
    #expect(await client.count(forPath: "api/tokens") == 1)

    let artifactsStore = ArtifactsStore()
    artifactsStore.bindContext("ctx-1", client: client, baseURL: baseURL)
    await artifactsStore.loadIfNeeded()
    await artifactsStore.loadIfNeeded()
    #expect(await client.count(forPath: "api/artifacts") == 1)
  }

  // MARK: - 任务 4：14 官方客户端图标资源与 QRCodeImage 12x 尺寸及黑白像素验证

  @Test
  @MainActor
  func 全部14个ExportTarget客户端图标资源均可从主Bundle正确加载() {
    let names = ExportTarget.allCases.map(\.assetName)
    #expect(Set(names).count == 14)

    for target in ExportTarget.allCases {
      #expect(!target.assetName.isEmpty)
      let image =
        NSImage(named: NSImage.Name(target.assetName))
        ?? Bundle.main.image(forResource: NSImage.Name(target.assetName))
      #expect(image != nil, "缺少客户端图标资源：\(target.assetName)")
      if target == .uri || target == .json {
        #expect(target.usesTemplateIcon)
      } else {
        #expect(!target.usesTemplateIcon)
      }
    }
  }

  @Test
  @MainActor
  func qrCodeImage输出尺寸严格为原始矩阵12倍且包含完整黑白双色模块() throws {
    let payload = "https://sub.example.com/magic/download/MySub?target=Stash&prettyYaml=1"
    let rawExtent = try #require(QRCodeImage.matrixExtent(for: payload))
    let cgImage = try #require(QRCodeImage.makeCGImage(for: payload, scale: 12))

    #expect(cgImage.width == Int(rawExtent.width * 12))
    #expect(cgImage.height == Int(rawExtent.height * 12))
    #expect(cgImage.width >= 200)
    #expect(cgImage.height >= 200)

    // 采样整张灰度位图，确认既有纯黑 QR 模块，也有纯白背景像素（防止局部裁切全黑/全白回归）
    let width = cgImage.width
    let height = cgImage.height
    var pixels = [UInt8](repeating: 128, count: width * height)
    let colorSpace = CGColorSpaceCreateDeviceGray()
    let context = try #require(
      CGContext(
        data: &pixels,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.none.rawValue
      )
    )
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    let darkCount = pixels.count { $0 < 32 }
    let lightCount = pixels.count { $0 > 224 }
    #expect(darkCount > width * height / 10)
    #expect(lightCount > width * height / 10)
  }

  // MARK: - 任务 6：卡片进度背景设置项与远程联动

  @Test
  @MainActor
  func appPreferences未手动覆写时跟随远端background样式自动开启卡片进度背景() throws {
    let suiteName = "org.substore.tests.prefs.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let preferences = AppPreferences(defaults: defaults)
    #expect(AppPreferences.QuotaDisplayMode.allCases.contains(.progressBackground))

    var remoteDraft = SettingsDraft()
    remoteDraft.subProgressStyle = .background
    preferences.applyRemoteAppearance(remoteDraft)
    #expect(preferences.quotaDisplayMode == .progressBackground)

    // 一旦用户在本机显式切换过模式，再次同步远端不应强行覆盖用户选择
    preferences.quotaDisplayMode = .ringAndText
    preferences.applyRemoteAppearance(remoteDraft)
    #expect(preferences.quotaDisplayMode == .ringAndText)
  }

  // MARK: - 任务 7：秒/毫秒自适应时间戳与 1024 进率流量格式化

  @Test
  func 秒级与毫秒级过期时间戳均正确解析不再回退至1970年() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

    // 10 位 Unix 秒级时间戳：1_909_386_300 -> 2030-07-04
    let secondsFlow = SubscriptionFlow(
      planName: "KR",
      appURL: nil,
      remainingDays: nil,
      expires: 1_909_386_300,
      total: 53_687_091_200,
      usage: .init(upload: 0, download: 0)
    )
    let secondsDate = try #require(secondsFlow.expiresDate)
    #expect(calendar.component(.year, from: secondsDate) == 2030)
    #expect(calendar.component(.month, from: secondsDate) == 7)
    #expect(calendar.component(.day, from: secondsDate) == 4)

    // 13 位 Unix 毫秒级时间戳：1_710_000_000_000 -> 2024-03-09
    let millisFlow = SubscriptionFlow(
      planName: "MS",
      appURL: nil,
      remainingDays: nil,
      expires: 1_710_000_000_000,
      total: 107_374_182_400,
      usage: .init(upload: 0, download: 0)
    )
    let millisDate = try #require(millisFlow.expiresDate)
    #expect(calendar.component(.year, from: millisDate) == 2024)
    #expect(calendar.component(.month, from: millisDate) == 3)
    #expect(calendar.component(.day, from: millisDate) == 9)

    // ShareRecord 同时兼容秒级与毫秒级 exp/expiresAt
    let shareSeconds = ShareRecord(type: .subscription, name: "A", token: "T1", exp: 1_909_386_300)
    let shareMillis = ShareRecord(
      type: .subscription,
      name: "B",
      token: "T2",
      expiresAt: 1_909_386_300_000
    )
    #expect(calendar.component(.year, from: try #require(shareSeconds.expirationDate)) == 2030)
    #expect(calendar.component(.year, from: try #require(shareMillis.expirationDate)) == 2030)
  }

  @Test
  @MainActor
  func 流量字节格式化严格遵循1024进率并对齐Web端输出() {
    #expect(SubStoreByteFormatter.string(fromByteCount: 0) == "0 B")
    #expect(SubStoreByteFormatter.string(fromByteCount: 1_024) == "1 KB")
    #expect(SubStoreByteFormatter.string(fromByteCount: 1_536) == "1.5 KB")
    #expect(SubStoreByteFormatter.string(fromByteCount: 50 * 1_024 * 1_024 * 1_024) == "50 GB")
    #expect(SubStoreByteFormatter.string(fromByteCount: 100 * 1_024 * 1_024 * 1_024) == "100 GB")

    let used578GB = Int64((578.16 * 1_024 * 1_024 * 1_024).rounded())
    let total128TB = Int64((1.28 * 1_024 * 1_024 * 1_024 * 1_024).rounded())
    #expect(SubStoreByteFormatter.string(fromByteCount: used578GB) == "578.16 GB")
    #expect(SubStoreByteFormatter.string(fromByteCount: total128TB) == "1.28 TB")

    let flow = SubscriptionFlow(
      planName: nil,
      appURL: nil,
      remainingDays: nil,
      expires: nil,
      total: 50 * 1_024 * 1_024 * 1_024,
      usage: .init(upload: 0, download: 0)
    )
    #expect(flow.summary == "0 B / 50 GB")
    #expect(SubscriptionFlowCaption.formatFlowSummary(flow) == "0 B / 50 GB")
    #expect(flow.remainingFraction == 1.0)
  }

  // MARK: - Round 2 任务 1：已有已连接后端时进入/取消/失败新增后端不破坏连接态

  @Test
  @MainActor
  func 已有已连接后端时进入并取消连接配置不破坏当前后端与连接状态() async throws {
    let suiteName = "org.substore.tests.round2.backend.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = Round2MockAPIClient()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    // 先建立并连接初始后端 A
    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com"
    )
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == profileA.id)
    #expect(appState.environment?.backend == "Node")

    // 模拟顶栏后端浮窗与后端管理 Sheet 正处于打开态，触发深链 showConnectionSetup()
    appState.backendMenu.isOpen = true
    appState.backendMenu.showsBackendManagement = true
    appState.showConnectionSetup()

    #expect(appState.phase == .needsConnection)
    #expect(appState.backendMenu.isOpen == false)
    #expect(appState.backendMenu.showsBackendManagement == false)

    // 取消返回后必须完好恢复原后端与 .connected 状态
    appState.dismissConnectionSetup()
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == profileA.id)
    #expect(appState.environment != nil)
  }

  @Test
  @MainActor
  func addAndConnectBackend探测失败时不破坏原后端状态成功后自动切换() async throws {
    let suiteName = "org.substore.tests.round2.addbackend.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = Round2MockAPIClient()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com"
    )
    #expect(appState.phase == .connected)
    #expect(appState.profiles.count == 1)

    // 添加一个不可达的后端，断言报错且原连接态与 currentProfile 均不受破坏
    await #expect(throws: Error.self) {
      _ = try await appState.addAndConnectBackend(address: "https://fail.example.com")
    }
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == profileA.id)
    #expect(appState.profiles.count == 1)

    // 添加可达的新后端 B，自动持久化并切换为当前后端
    let profileB = try await appState.addAndConnectBackend(
      address: "https://backend-b.example.com"
    )
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == profileB.id)
    #expect(appState.currentProfile?.baseURL.absoluteString == "https://backend-b.example.com")
    #expect(appState.profiles.count == 2)
  }

  // MARK: - Round 2 任务 2：全部 5 个 Store 严格保留后端返回标签首次出现顺序

  @Test
  @MainActor
  func 全部五个Store的tags均按后端首次出现顺序保序去重不做字母重排() async throws {
    let client = Round2MockAPIClient()
    let baseURL = try #require(URL(string: "https://backend-a.example.com"))
    let expectedOrder = ["Main", "S2", "Surge", "S1", "Flower"]

    // 1. SubscriptionsStore（先遍历 subscriptions 再遍历 collections）
    let subsStore = SubscriptionsStore()
    subsStore.bindContext("round2-tags", client: client, baseURL: baseURL)
    await subsStore.load(force: true)
    #expect(subsStore.tags == expectedOrder)
    #expect(subsStore.hasRemoteSubscriptions)
    #expect(subsStore.hasLocalSubscriptions)
    #expect(subsStore.hasUntaggedItems)

    // 2. FilesStore（同时验证 远程 / 本地 / Mihomo 筛选）
    let filesStore = FilesStore()
    filesStore.bindContext("round2-tags", client: client, baseURL: baseURL)
    await filesStore.load(force: true)
    #expect(filesStore.tags == expectedOrder)
    #expect(filesStore.hasRemoteFiles)
    #expect(filesStore.hasLocalFiles)
    #expect(filesStore.hasMihomoFiles)
    filesStore.listFilter = .remote
    #expect(filesStore.filteredFiles.map(\.name) == ["remote.conf"])
    filesStore.listFilter = .mihomo
    #expect(filesStore.filteredFiles.map(\.name) == ["mihomo.yaml"])

    // 3. SharesStore
    let sharesStore = SharesStore()
    sharesStore.bindContext("round2-tags", client: client, baseURL: baseURL)
    await sharesStore.load(force: true)
    #expect(sharesStore.tags == expectedOrder)

    // 4. ArtifactsStore
    let artifactsStore = ArtifactsStore()
    artifactsStore.bindContext("round2-tags", client: client, baseURL: baseURL)
    await artifactsStore.load(force: true)
    #expect(artifactsStore.tags == expectedOrder)

    // 5. ArchivesStore
    let archivesStore = ArchivesStore()
    archivesStore.configure(client: client, baseURL: baseURL)
    await archivesStore.load(force: true)
    #expect(archivesStore.tags == expectedOrder)
  }

  // MARK: - Round 2 任务 3：滑动菜单克隆入口

  @Test
  @MainActor
  func subscriptionsStore统一clone接口支持克隆单条订阅与组合订阅() async throws {
    let baseURL = try #require(URL(string: "https://backend-a.example.com"))
    let store = SubscriptionsStore()
    store.configure(client: Round2MockAPIClient(), baseURL: baseURL)
    await store.load(force: true)

    let subName = try #require(store.subscriptions.first?.name)
    let colName = try #require(store.collections.first?.name)
    let initialSubCount = store.subscriptions.count
    let initialColCount = store.collections.count

    #expect(await store.clone(kind: .subscription, name: subName))
    #expect(store.subscriptions.count == initialSubCount + 1)
    let expectedSubCloneName = L10n.tr("%@ 副本", subName)
    if case .succeeded(let message) = store.writeState {
      #expect(message == L10n.tr("已克隆订阅「%@」", expectedSubCloneName))
    } else {
      Issue.record("克隆订阅后 writeState 应为 .succeeded")
    }

    #expect(await store.clone(kind: .collection, name: colName))
    #expect(store.collections.count == initialColCount + 1)
    let expectedColCloneName = L10n.tr("%@ 副本", colName)
    if case .succeeded(let message) = store.writeState {
      #expect(message == L10n.tr("已克隆组合「%@」", expectedColCloneName))
    } else {
      Issue.record("克隆组合后 writeState 应为 .succeeded")
    }
  }

  // MARK: - Round 2 任务 4：关于页 BrandAppIcon 图标可从主 Bundle 加载

  @Test
  @MainActor
  func brandAppIcon品牌图标可从主Bundle正常加载且为高清正方形() throws {
    let image = try #require(
      NSImage(named: NSImage.Name("BrandAppIcon"))
        ?? Bundle.main.image(forResource: NSImage.Name("BrandAppIcon")),
      "BrandAppIcon 资源未能正确打包进 Assets.car"
    )
    let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    #expect(cgImage.width >= 512)
    #expect(cgImage.width == cgImage.height)
  }

  // MARK: - Round 3 任务 2：添加后端支持自定义名称（填写 / 纯空格 / 留空）

  @Test
  @MainActor
  func 添加后端支持自定义名称且纯空格与留空自动回退域名() async throws {
    let suiteName = "org.substore.tests.round3.customname.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = Round2MockAPIClient()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    // 1. 填写自定义名称（含前后空白会被裁剪）
    let custom = try await appState.addAndConnectBackend(
      address: "https://kr.example.com/magic",
      name: "  HK 主力  "
    )
    #expect(custom.name == "HK 主力")

    // 2. 纯空格自动回退至 URL 域名
    let whitespace = try await appState.addAndConnectBackend(
      address: "https://jp.example.com:8443/sub",
      name: "   \n\t  "
    )
    #expect(whitespace.name == "jp.example.com")

    // 3. 留空（nil 与 ""）自动回退至 URL 域名
    let emptyString = try await appState.addAndConnectBackend(
      address: "https://sg.example.com",
      name: ""
    )
    #expect(emptyString.name == "sg.example.com")

    // 4. connect(address:name:) 同样支持自定义名称并持久化
    appState.connect(address: "https://us.example.com", name: "US 节点")
    try await waitUntil {
      appState.phase == .connected && appState.currentProfile?.baseURL.host == "us.example.com"
    }
    #expect(appState.currentProfile?.name == "US 节点")
  }

  // MARK: - Round 3 任务 3：丝滑切换后端不退化为 .connecting，失败完整回滚，同后端不重复探测

  @Test
  @MainActor
  func 已连接态切换后端探测期间保持connected不闪屏且成功后原子更新() async throws {
    let suiteName = "org.substore.tests.round3.smoothswitch.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = GatedSwitchAPIClient()
    let notifications = AppNotificationCenter()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com",
      name: "后端 A"
    )
    let profileB = try await appState.addAndConnectBackend(
      address: "https://backend-b.example.com",
      name: "后端 B"
    )
    // 先切回 A
    appState.switchBackend(to: profileA, notifications: notifications)
    try await waitUntil {
      !appState.isSwitchingBackend && appState.currentProfile?.id == profileA.id
    }
    let contextBefore = appState.connectionContextID
    let probeCountBeforeSameSwitch = await client.probeCount(forHost: "backend-a.example.com")

    // 切到已选中的当前后端：直接返回不重复探测
    appState.switchBackend(to: profileA, notifications: notifications)
    #expect(!appState.isSwitchingBackend)
    #expect(await client.probeCount(forHost: "backend-a.example.com") == probeCountBeforeSameSwitch)

    // 挂起后端 B 的探测请求，验证探测期间 phase 绝不退化为 .connecting
    await client.armGate(forHost: "backend-b.example.com")
    appState.switchBackend(to: profileB, notifications: notifications)

    try await waitUntil {
      await client.isGateWaiting(forHost: "backend-b.example.com")
    }
    #expect(appState.phase == .connected)
    #expect(appState.isSwitchingBackend)
    #expect(appState.switchingProfileID == profileB.id)
    #expect(appState.currentProfile?.id == profileA.id)

    // 放行探测并断言原子切换完成 + 弹出成功 Toast
    await client.releaseGate(forHost: "backend-b.example.com", shouldFail: false)
    try await waitUntil {
      !appState.isSwitchingBackend && appState.currentProfile?.id == profileB.id
    }
    #expect(appState.phase == .connected)
    #expect(appState.connectionContextID != contextBefore)
    #expect(notifications.current?.kind == .success)
    #expect(notifications.current?.title == L10n.tr("已切换至 %@", "后端 B"))
  }

  @Test
  @MainActor
  func 已连接态切换后端探测失败时完整回滚保留原后端与现场() async throws {
    let suiteName = "org.substore.tests.round3.switchfail.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = GatedSwitchAPIClient()
    let notifications = AppNotificationCenter()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com",
      name: "后端 A"
    )
    let failingProfile = BackendProfile(
      id: UUID(),
      name: "离线后端",
      baseURL: try #require(URL(string: "https://offline.example.com")),
      createdAt: .now
    )
    try profileStore.save(failingProfile, makeCurrent: false)
    let contextBefore = appState.connectionContextID

    await client.armGate(forHost: "offline.example.com")
    appState.switchBackend(to: failingProfile, notifications: notifications)

    try await waitUntil {
      await client.isGateWaiting(forHost: "offline.example.com")
    }
    #expect(appState.phase == .connected)
    #expect(appState.switchingProfileID == failingProfile.id)

    await client.releaseGate(forHost: "offline.example.com", shouldFail: true)
    try await waitUntil { !appState.isSwitchingBackend }

    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == profileA.id)
    #expect(appState.connectionContextID == contextBefore)
    #expect(notifications.current?.kind == .error)
    let expectedFailureReason = NetworkError.httpStatus(code: 503, message: "连接超时")
      .localizedDescription
    #expect(
      notifications.current?.title
        == L10n.tr("切换至“%@”失败：%@", "离线后端", expectedFailureReason)
    )
  }

  // MARK: - Round 3 任务 1.2：删除当前后端自动平滑切至剩余首个后端，仅删空时回初始化页

  @Test
  @MainActor
  func 删除当前后端时若有其他已保存后端则平滑切换仅删空时回needsConnection() async throws {
    let suiteName = "org.substore.tests.round3.removebackend.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = Round2MockAPIClient()
    let notifications = AppNotificationCenter()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com",
      name: "主力后端"
    )
    let profileB = try await appState.addAndConnectBackend(
      address: "https://backend-b.example.com",
      name: "备用后端"
    )
    #expect(appState.currentProfile?.id == profileB.id)
    #expect(appState.profiles.count == 2)

    // 删除当前正在使用的 profileB，应自动平滑切换到剩余的 profileA（绝不踢回 .needsConnection）
    appState.removeBackend(profileB, notifications: notifications)
    #expect(appState.phase == .connected)

    try await waitUntil {
      !appState.isSwitchingBackend && appState.currentProfile?.id == profileA.id
    }
    #expect(appState.phase == .connected)
    #expect(appState.profiles.count == 1)

    // 再删空最后一个后端 profileA，应回到 .needsConnection
    appState.removeBackend(profileA, notifications: notifications)
    #expect(appState.profiles.isEmpty)
    #expect(appState.currentProfile == nil)
    #expect(appState.phase == .needsConnection)
  }

  // MARK: - Round 3 任务 4：NetworkError.business 保留后端 details 详情

  @Test
  func networkError业务错误在details有效且不同于message时完整拼接详情() {
    let withDetails = NetworkError.business(
      APIErrorBody(
        code: "INTERNAL_SERVER_ERROR",
        type: "InternalServerError",
        message: "Failed to preview file",
        details: "Reason: proxies.map is not a function"
      )
    )
    #expect(
      withDetails.errorDescription
        == "Failed to preview file\nReason: proxies.map is not a function"
    )

    let duplicateDetails = NetworkError.business(
      APIErrorBody(
        code: "ERR",
        type: nil,
        message: "Failed to preview file",
        details: "Failed to preview file"
      )
    )
    #expect(duplicateDetails.errorDescription == "Failed to preview file")

    let emptyDetails = NetworkError.business(
      APIErrorBody(
        code: "ERR",
        type: nil,
        message: "Failed to preview file",
        details: "   "
      )
    )
    #expect(emptyDetails.errorDescription == "Failed to preview file")
  }

  // MARK: - Round 4 任务 1：删除订阅后数组与 flowStates 顺序清理，不留脏缓存

  @Test
  @MainActor
  func subscriptionsStore删除订阅后彻底移除数组项并清理流量状态与缓存() async throws {
    let client = CountingCacheAPIClient()
    let baseURL = try #require(URL(string: "https://backend-a.example.com"))
    let store = SubscriptionsStore()

    store.bindContext("round4-delete", client: client, baseURL: baseURL)
    await store.loadIfNeeded()

    #expect(store.subscriptions.map(\.name) == ["Sub-ctx-A"])
    try await waitUntil {
      if case .available = store.flowStates["Sub-ctx-A"] { return true }
      return false
    }
    #expect(store.isFlowCacheValid(for: "Sub-ctx-A"))

    // 永久删除后：subscriptions、flowStates、isFlowCacheValid、loadState 均同步清理完成
    let token = await store.delete(kind: .subscription, name: "Sub-ctx-A", mode: .permanent)
    #expect(token == nil)
    #expect(store.subscriptions.isEmpty)
    #expect(store.flowStates["Sub-ctx-A"] == nil)
    #expect(!store.isFlowCacheValid(for: "Sub-ctx-A"))
    #expect(store.loadState == .empty)
    #expect(store.writeState == .succeeded(L10n.tr("已永久删除")))

    // 同样验证单条订阅归档与组合订阅永久删除清理
    let multiStore = SubscriptionsStore()
    multiStore.configure(client: Round2MockAPIClient(), baseURL: baseURL)
    await multiStore.load(force: true)
    let firstSub = try #require(multiStore.subscriptions.first?.name)
    let firstCol = try #require(multiStore.collections.first?.name)

    let archiveToken = await multiStore.delete(kind: .subscription, name: firstSub, mode: .archive)
    #expect(archiveToken != nil)
    #expect(!multiStore.subscriptions.contains { $0.name == firstSub })
    #expect(multiStore.flowStates[firstSub] == nil)
    #expect(!multiStore.isFlowCacheValid(for: firstSub))

    _ = await multiStore.delete(kind: .collection, name: firstCol, mode: .permanent)
    #expect(!multiStore.collections.contains { $0.name == firstCol })
  }

  // MARK: - Round 4 任务 2：BackendScopeMenuState 菜单开关、命中检测与状态清理

  @Test
  @MainActor
  func backendScopeMenuState开关与选定动作后正确重置状态并清理坐标帧() async throws {
    let suiteName = "org.substore.tests.round4.menu.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Round2InMemorySecureStore()
    )
    let client = Round2MockAPIClient()
    let notifications = AppNotificationCenter()
    let syncBus = ResourceSyncBus()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let profileA = try await appState.addAndConnectBackend(
      address: "https://backend-a.example.com",
      name: "后端 A"
    )
    let profileB = try await appState.addAndConnectBackend(
      address: "https://backend-b.example.com",
      name: "后端 B"
    )

    let menu = appState.backendMenu
    menu.isOpen = true
    menu.frames[.profile(profileA.id)] = CGRect(x: 16, y: 120, width: 320, height: 54)
    menu.frames[.manageBackends] = CGRect(x: 180, y: 240, width: 140, height: 42)
    menu.pressed = .profile(profileA.id)

    #expect(menu.row(at: CGPoint(x: 100, y: 145)) == .profile(profileA.id))
    #expect(menu.row(at: CGPoint(x: 200, y: 260)) == .manageBackends)
    #expect(menu.row(at: CGPoint(x: 10, y: 10)) == nil)

    // 关闭菜单应清理 pressed 与 frames
    menu.close()
    #expect(!menu.isOpen)
    #expect(menu.pressed == nil)
    #expect(menu.frames.isEmpty)

    // 点击「管理后端」关闭菜单并打开后端管理 Sheet
    menu.isOpen = true
    menu.frames[.manageBackends] = CGRect(x: 180, y: 240, width: 140, height: 42)
    menu.pick(.manageBackends, appState: appState, notifications: notifications, syncBus: syncBus)
    #expect(!menu.isOpen)
    #expect(menu.frames.isEmpty)
    #expect(menu.showsBackendManagement)

    // 点击切换至后端 A 应平滑触发后端切换
    menu.showsBackendManagement = false
    menu.isOpen = true
    menu.pick(
      .profile(profileA.id),
      appState: appState,
      notifications: notifications,
      syncBus: syncBus
    )
    #expect(!menu.isOpen)
    try await waitUntil {
      !appState.isSwitchingBackend && appState.currentProfile?.id == profileA.id
    }
    #expect(appState.currentProfile?.id != profileB.id)
  }

  // MARK: - 辅助等待工具

  @MainActor
  private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @MainActor () async -> Bool
  ) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
      if await condition() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    Issue.record("等待异步条件超时")
  }
}

@MainActor
private final class MutableClock {
  var now: Date
  init(now: Date) {
    self.now = now
  }
}

private actor CountingCacheAPIClient: APIClient {
  private var counts: [String: Int] = [:]

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let path = endpoint.pathSegments.joined(separator: "/")
    counts[path, default: 0] += 1

    let hostTag = baseURL.host?.contains("backend-b") == true ? "ctx-B" : "ctx-A"
    let payload: String
    if path == "api/subs" {
      payload = """
        {"status":"success","data":[
          {"name":"Sub-\(hostTag)","source":"remote","url":"https://example.com","process":[]}
        ]}
        """
    } else if path == "api/collections" {
      payload = #"{"status":"success","data":[]}"#
    } else if path.hasPrefix("api/sub/flow/") {
      payload = """
        {"status":"success","data":{
          "planName":"套餐",
          "expires":1909386300,
          "total":53687091200,
          "usage":{"upload":0,"download":10737418240}
        }}
        """
    } else if path == "api/files" {
      payload =
        #"{"status":"success","data":[{"name":"sample.conf","type":"file","source":"local"}]}"#
    } else if path == "api/tokens" {
      payload = #"{"status":"success","data":[]}"#
    } else if path == "api/artifacts" {
      payload = #"{"status":"success","data":[]}"#
    } else {
      payload = #"{"status":"success","data":{}}"#
    }

    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(payload.utf8), response)
  }

  func count(forPath path: String) -> Int {
    counts[path, default: 0]
  }

  func count(forPathPrefix prefix: String) -> Int {
    counts.reduce(0) { partial, entry in
      partial + (entry.key.hasPrefix(prefix) ? entry.value : 0)
    }
  }
}

private final class Round2InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [String: Data] = [:]

  func set(_ data: Data, for key: String) {
    lock.withLock { storage[key] = data }
  }

  func data(for key: String) -> Data? {
    lock.withLock { storage[key] }
  }

  func removeValue(for key: String) {
    _ = lock.withLock { storage.removeValue(forKey: key) }
  }
}

private actor Round2MockAPIClient: APIClient {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    if baseURL.host == "fail.example.com" {
      throw NetworkError.httpStatus(code: 503, message: "后端不可达")
    }

    let path = endpoint.pathSegments.joined(separator: "/")
    let payload: String
    if endpoint.method == .post, path == "api/subs" || path == "api/collections" {
      let bodyText = endpoint.body.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
      payload = #"{"status":"success","data":\#(bodyText)}"#
    } else if endpoint.method == .delete {
      payload = #"{"status":"success"}"#
    } else {
      switch path {
      case "api/utils/env":
        payload = """
          {"status":"success","data":{"backend":"Node","version":"2.34.6","feature":{"share":true,"archive":true}}}
          """
      case "api/subs":
        payload = """
          {"status":"success","data":[
            {"name":"Sub1","source":"remote","url":"https://example.com/1","tag":["Main","S2",""],"process":[]},
            {"name":"Sub2","source":"local","content":"ss://abc","tag":["Surge","Main","   "],"process":[]},
            {"name":"Sub3","source":"remote","url":"https://example.com/3","tag":[],"process":[]}
          ]}
          """
      case "api/collections":
        payload = """
          {"status":"success","data":[
            {"name":"Col1","subscriptions":["Sub1"],"tag":["S1","Flower","S2"],"process":[]}
          ]}
          """
      case "api/files":
        payload = """
          {"status":"success","data":[
            {"name":"remote.conf","type":"file","source":"remote","url":"https://example.com/r","tag":["Main","S2",""]},
            {"name":"local.conf","type":"file","source":"local","tag":["Surge","S1","Main"]},
            {"name":"mihomo.yaml","type":"mihomoConfig","source":"local","tag":["Flower","S2"]}
          ]}
          """
      case "api/tokens":
        payload = """
          {"status":"success","data":[
            {"type":"sub","name":"Sub1","token":"T1","tag":["Main","S2"]},
            {"type":"sub","name":"Sub2","token":"T2","tag":["Surge","S1",""]},
            {"type":"col","name":"Col1","token":"T3","tag":["Flower","Main"]}
          ]}
          """
      case "api/artifacts":
        payload = """
          {"status":"success","data":[
            {"name":"a1.yaml","type":"subscription","source":"Sub1","platform":"Stash","tag":["Main","S2"]},
            {"name":"a2.yaml","type":"subscription","source":"Sub2","platform":"ClashMeta","tag":["Surge","S1"]},
            {"name":"a3.yaml","type":"collection","source":"Col1","platform":"Surge","tag":["Flower","S2",""]}
          ]}
          """
      case "api/archives":
        payload = """
          {"status":"success","data":[
            {"id":"ar1","itemType":"sub","name":"Old1","tag":["Main","S2"]},
            {"id":"ar2","itemType":"file","name":"Old2","tag":["Surge","S1",""]},
            {"id":"ar3","itemType":"artifact","name":"Old3","tag":["Flower","Main"]}
          ]}
          """
      default:
        payload = #"{"status":"success","data":{}}"#
      }
    }

    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(payload.utf8), response)
  }
}

private actor GatedSwitchAPIClient: APIClient {
  private var probeCounts: [String: Int] = [:]
  private var armedHosts: Set<String> = []
  private var continuations: [String: CheckedContinuation<Bool, Never>] = [:]

  func armGate(forHost host: String) {
    armedHosts.insert(host)
  }

  func isGateWaiting(forHost host: String) -> Bool {
    continuations[host] != nil
  }

  func releaseGate(forHost host: String, shouldFail: Bool) {
    armedHosts.remove(host)
    if let continuation = continuations.removeValue(forKey: host) {
      continuation.resume(returning: shouldFail)
    }
  }

  func probeCount(forHost host: String) -> Int {
    probeCounts[host, default: 0]
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let host = baseURL.host ?? ""
    let path = endpoint.pathSegments.joined(separator: "/")
    if path == "api/utils/env" {
      probeCounts[host, default: 0] += 1
    }

    if armedHosts.contains(host) {
      let shouldFail = await withCheckedContinuation { continuation in
        continuations[host] = continuation
      }
      if shouldFail {
        throw NetworkError.httpStatus(code: 503, message: "连接超时")
      }
    }

    let payload = """
      {"status":"success","data":{"backend":"Node","version":"2.34.6","feature":{"share":true,"archive":true}}}
      """
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(payload.utf8), response)
  }
}
