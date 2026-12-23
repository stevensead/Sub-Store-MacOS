import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct LaunchSplashAndSkeletonTests {
  // MARK: - 1. 冷启动 RootStage 状态机回归

  @Test
  func 冷启动状态机_有后端时探测期间驻留Splash绝不闪现连接页() async throws {
    let suite = "LaunchSplashTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let profileStore = BackendProfileStore(
      defaults: defaults, secureStore: SplashMemorySecureStore())
    let profile = BackendProfile(
      id: UUID(),
      name: "本地开发后端",
      baseURL: try #require(URL(string: "https://splash.substore.local")),
      shareBaseURL: nil,
      createdAt: .now
    )
    try profileStore.save(profile, makeCurrent: true)

    let probeGate = SplashProbeGate()
    let client = DelayedProbeAPIClient(gate: probeGate)
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client,
      minimumLaunchSplashDuration: .zero
    )

    // 初始 booting 阶段必须在 .splash
    #expect(appState.phase == .booting)
    #expect(appState.rootStage == .splash)

    let bootstrapTask = Task {
      await appState.bootstrap()
    }

    // 等待进入 probe 连接探测中，断言此时 isBootstrappingConnection == true 且 rootStage 仍为 .splash
    await probeGate.waitUntilEntered()
    #expect(appState.phase == .connecting)
    #expect(appState.isBootstrappingConnection)
    #expect(appState.rootStage == .splash)
    #expect(appState.currentProfile?.name == "本地开发后端")

    // 放行探测，校验平滑切入 .main 且重置 isBootstrappingConnection
    await probeGate.releaseSuccess()
    await bootstrapTask.value
    #expect(appState.phase == .connected)
    #expect(!appState.isBootstrappingConnection)
    #expect(appState.rootStage == .main)
  }

  @Test
  func 冷启动状态机_无后端直接进入Connection_探测失败回退Connection() async throws {
    // 场景 A：本机无已保存后端
    let suiteA = "LaunchSplashTests.Empty.\(UUID().uuidString)"
    let defaultsA = try #require(UserDefaults(suiteName: suiteA))
    defer { defaultsA.removePersistentDomain(forName: suiteA) }

    let emptyStore = BackendProfileStore(
      defaults: defaultsA, secureStore: SplashMemorySecureStore())
    let stateEmpty = AppState(
      profileStore: emptyStore,
      apiClient: FailingProbeAPIClient(),
      minimumLaunchSplashDuration: .zero
    )
    #expect(stateEmpty.rootStage == .splash)
    await stateEmpty.bootstrap()
    #expect(stateEmpty.phase == .needsConnection)
    #expect(stateEmpty.rootStage == .connection)

    // 场景 B：有已保存后端但首次探测失败 -> 回退到 .connection
    let suiteB = "LaunchSplashTests.Fail.\(UUID().uuidString)"
    let defaultsB = try #require(UserDefaults(suiteName: suiteB))
    defer { defaultsB.removePersistentDomain(forName: suiteB) }

    let failStore = BackendProfileStore(defaults: defaultsB, secureStore: SplashMemorySecureStore())
    let profile = BackendProfile(
      id: UUID(),
      name: "不可达后端",
      baseURL: try #require(URL(string: "https://offline.substore.local")),
      shareBaseURL: nil,
      createdAt: .now
    )
    try failStore.save(profile, makeCurrent: true)

    let stateFail = AppState(
      profileStore: failStore,
      apiClient: FailingProbeAPIClient(),
      minimumLaunchSplashDuration: .zero
    )
    await stateFail.bootstrap()
    if case .failed = stateFail.phase {
      #expect(stateFail.rootStage == .connection)
      #expect(!stateFail.isBootstrappingConnection)
    } else {
      Issue.record("预期失败阶段，实际 \(stateFail.phase)")
    }
  }

  // MARK: - 2. 方案 B 几何变形曲线与冷启动视图渲染

  @Test
  func 方案B几何变形曲线与文案格式化及双外观渲染() throws {
    #expect(
      SubStoreLaunchSplashView.formattedStatusText(backendName: "家里软路由")
        == L10n.tr("正在连接 %@…", "家里软路由")
    )
    #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: "   ") == L10n.tr("正在启动…"))
    #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: nil) == L10n.tr("正在启动…"))

    AppLocalization.withLanguage("zh-Hans") {
      #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: "家里软路由") == "正在连接 家里软路由…")
      #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: "   ") == "正在启动…")
      #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: nil) == "正在启动…")
    }

    AppLocalization.withLanguage("en") {
      #expect(
        SubStoreLaunchSplashView.formattedStatusText(backendName: "家里软路由") == "Connecting to 家里软路由…"
      )
      #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: "   ") == "Starting…")
      #expect(SubStoreLaunchSplashView.formattedStatusText(backendName: nil) == "Starting…")
    }

    // reduceMotion 冻结相位
    #expect(SubStoreLaunchSplashView.animationPhase(for: Date(), reduceMotion: true) == 0)

    // 方案 B 周期曲线验证（聚拢 0->1->0，旋转 0°->90°->180°，舒展涟漪 >= 0.74）
    #expect(SubStoreLaunchSplashView.morphProgress(at: 0.05) == 0)
    #expect(SubStoreLaunchSplashView.morphProgress(at: 0.50) == 1)
    #expect(SubStoreLaunchSplashView.morphProgress(at: 0.92) == 0)

    #expect(SubStoreLaunchSplashView.rotationAngle(at: 0.05) == 0)
    #expect(SubStoreLaunchSplashView.rotationAngle(at: 0.50) == 90)
    #expect(SubStoreLaunchSplashView.rotationAngle(at: 0.92) == 180)

    #expect(SubStoreLaunchSplashView.rippleMetrics(at: 0.50).opacity == 0)
    #expect(SubStoreLaunchSplashView.rippleMetrics(at: 0.80).opacity > 0.1)

    // 实际挂载渲染验证（浅色 + 深色）
    for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
      let cgImage = try renderView(
        SubStoreLaunchSplashView(backendName: "主力后端"),
        size: NSSize(width: 640, height: 420),
        appearanceName: appearanceName
      )
      #expect(cgImage.width > 0 && cgImage.height > 0)
    }

    // 冷启动动画与骨架屏扫光均仅在 key 且可见、未开启减弱动态与低电量时运行
    #expect(
      SubStoreLaunchSplashView.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreLaunchSplashView.shouldAnimate(
        controlActiveState: .inactive,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreLaunchSplashView.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: false,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreLaunchSplashView.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: true,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreLaunchSplashView.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: true
      )
    )

    #expect(abs(SubStoreSkeletonShimmerPolicy.frameInterval - (1.0 / 30.0)) < 0.0001)
    #expect(
      SubStoreSkeletonShimmerPolicy.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreSkeletonShimmerPolicy.shouldAnimate(
        controlActiveState: .inactive,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreSkeletonShimmerPolicy.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: false,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    let phase = SubStoreSkeletonShimmerPolicy.shimmerPhase(
      for: Date(timeIntervalSinceReferenceDate: 0.7)
    )
    #expect(phase >= -1.0 && phase <= 1.0)
  }

  // MARK: - 3. 全页面骨架屏与设置页骨架屏渲染契约

  @Test
  func 全部Store骨架屏视觉阶段映射契约() {
    // 刷新态与已加载态必须保持同视觉阶段，避免静默刷新时误闪骨架屏
    #expect(SubscriptionsStore.LoadState.idle.skeletonVisualStage == 0)
    #expect(SubscriptionsStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(SubscriptionsStore.LoadState.failed("err").skeletonVisualStage == 1)
    #expect(
      SubscriptionsStore.LoadState.loaded.skeletonVisualStage
        == SubscriptionsStore.LoadState.refreshing.skeletonVisualStage
    )

    #expect(FilesStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(
      FilesStore.LoadState.loaded.skeletonVisualStage
        == FilesStore.LoadState.refreshing.skeletonVisualStage
    )

    #expect(ArtifactsStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(SharesStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(ArchivesStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(LogsStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(IconLibraryStore.LoadState.loading.skeletonVisualStage == 0)

    #expect(SettingsStore.LoadState.idle.skeletonVisualStage == 0)
    #expect(SettingsStore.LoadState.loading.skeletonVisualStage == 0)
    #expect(SettingsStore.LoadState.failed("err").skeletonVisualStage == 1)
    #expect(
      SettingsStore.LoadState.loaded.skeletonVisualStage
        == SettingsStore.LoadState.refreshing.skeletonVisualStage
    )
  }

  @Test
  func 骨架屏组件与设置加载态_真实窗口挂载渲染无崩溃() throws {
    let skeletonSamples: [(String, AnyView)] = [
      ("CardGrid", AnyView(MacCardGridSkeleton(cardCount: 6))),
      ("Settings", AnyView(MacSettingsSkeletonView(groupRowCounts: [2, 3, 2]))),
      ("ArchiveList", AnyView(MacArchiveListSkeleton(rowCount: 4))),
      ("CodeLines", AnyView(MacCodeLinesSkeleton(lineCount: 8, cardStyle: true))),
      ("FormEditor", AnyView(MacFormEditorSkeleton())),
      ("IconGrid", AnyView(MacIconGridSkeleton(itemCount: 8))),
      ("CardRows", AnyView(MacCardRowsSkeleton(rowCount: 5))),
    ]

    for (name, sampleView) in skeletonSamples {
      let image = try renderView(
        sampleView,
        size: NSSize(width: 960, height: 640),
        appearanceName: .aqua
      )
      #expect(image.width >= 960 && image.height >= 640, "骨架屏 \(name) 渲染尺寸异常")
    }

    // 设置远端页在 .idle/.loading 态下挂载渲染骨架屏
    let suite = "LaunchSplashTests.Settings.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let profile = BackendProfile(
      id: UUID(),
      name: "远端测试后端",
      baseURL: try #require(URL(string: "https://settings.substore.local")),
      shareBaseURL: nil,
      createdAt: .now
    )
    let profileStore = BackendProfileStore(
      defaults: defaults, secureStore: SplashMemorySecureStore())
    try profileStore.save(profile, makeCurrent: true)

    let appState = AppState(profileStore: profileStore, minimumLaunchSplashDuration: .zero)
    let settingsStore = SettingsStore()
    let searchResult = MacSettingsSearchCatalog.search("")

    let settingsImage = try renderView(
      ScrollView {
        MacSyncBackupSettingsPane(
          store: settingsStore,
          scopedProfile: profile,
          searchResult: searchResult
        )
        .padding(24)
      }
      .environment(appState)
      .environment(AppNotificationCenter())
      .environment(ResourceSyncBus()),
      size: NSSize(width: 720, height: 600),
      appearanceName: .darkAqua
    )
    #expect(settingsImage.width >= 720 && settingsImage.height >= 600)
  }

  // MARK: - 渲染辅助

  private func renderView<V: View>(
    _ view: V,
    size: NSSize,
    appearanceName: NSAppearance.Name
  ) throws -> CGImage {
    let appearance = try #require(NSAppearance(named: appearanceName))
    let rect = NSRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: rect,
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance
    defer { window.close() }

    let hosting = NSHostingView(
      rootView: view.frame(width: size.width, height: size.height)
    )
    hosting.appearance = appearance
    hosting.frame = rect
    window.contentView = hosting
    window.orderBack(nil)
    hosting.layoutSubtreeIfNeeded()
    hosting.displayIfNeeded()

    let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    return try #require(bitmap.cgImage)
  }
}

// MARK: - 冷启动测试桩

private actor SplashProbeGate {
  private var entered = false
  private var enterWaiter: CheckedContinuation<Void, Never>?
  private var releaseWaiter: CheckedContinuation<Void, Never>?

  func markEnteredAndWait() async {
    entered = true
    enterWaiter?.resume()
    enterWaiter = nil
    await withCheckedContinuation { continuation in
      releaseWaiter = continuation
    }
  }

  func waitUntilEntered() async {
    if entered { return }
    await withCheckedContinuation { continuation in
      enterWaiter = continuation
    }
  }

  func releaseSuccess() {
    releaseWaiter?.resume()
    releaseWaiter = nil
  }
}

private struct DelayedProbeAPIClient: APIClient {
  let gate: SplashProbeGate

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    await gate.markEnteredAndWait()
    let json =
      #"{"status":"success","data":{"backend":"Node","version":"2.44.5","feature":{"share":true,"archive":true}}}"#
    let http = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(json.utf8), http)
  }
}

private struct FailingProbeAPIClient: APIClient {
  func send<Response: Sendable>(
    _: Endpoint<Response>,
    baseURL _: URL
  ) async throws -> Response {
    throw NetworkError.timedOut
  }
}

private final class SplashMemorySecureStore: SecureStoring, @unchecked Sendable {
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
