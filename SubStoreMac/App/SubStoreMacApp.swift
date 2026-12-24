import SwiftUI

@main
struct SubStoreMacApp: App {
  private static var isRunningUnitTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  @State private var appState: AppState
  @State private var preferences: AppPreferences
  @State private var coordinator: NavigationCoordinator
  @State private var notifications: AppNotificationCenter
  @State private var syncBus: ResourceSyncBus
  @State private var tabStores: AppTabStores
  @State private var updateService: AppUpdateService

  init() {
    if Self.isRunningUnitTests {
      let suiteName = "org.substore.SubStoreMac.testHost.\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: suiteName) ?? .standard
      let memorySecureStore = TestHostMemorySecureStore()
      let store = BackendProfileStore(defaults: defaults, secureStore: memorySecureStore)
      let initialAppState = AppState(profileStore: store)
      let initialTabStores = AppTabStores()
      let initialUpdateService = AppUpdateService(
        defaults: defaults,
        secureStore: memorySecureStore,
        isRunningUnitTests: true
      )
      initialUpdateService.bindGistTokenContext(
        appState: initialAppState,
        settingsStore: initialTabStores.settings
      )
      _appState = State(initialValue: initialAppState)
      _preferences = State(
        initialValue: AppPreferences(defaults: defaults, syncsGlobalLocalization: false)
      )
      _coordinator = State(initialValue: NavigationCoordinator())
      _notifications = State(initialValue: AppNotificationCenter())
      _syncBus = State(initialValue: ResourceSyncBus())
      _tabStores = State(initialValue: initialTabStores)
      _updateService = State(initialValue: initialUpdateService)
    } else {
      // 必须在任何读取 UserDefaults.standard 或 vault.bin 的对象初始化前同步完成旧沙盒容器迁移。
      SandboxContainerMigrator.migrateIfNeeded()
      let initialAppState = AppState()
      let initialTabStores = AppTabStores()
      let initialUpdateService = AppUpdateService()
      initialUpdateService.bindGistTokenContext(
        appState: initialAppState,
        settingsStore: initialTabStores.settings
      )
      _appState = State(initialValue: initialAppState)
      _preferences = State(initialValue: AppPreferences())
      _coordinator = State(initialValue: NavigationCoordinator())
      _notifications = State(initialValue: AppNotificationCenter())
      _syncBus = State(initialValue: ResourceSyncBus())
      _tabStores = State(initialValue: initialTabStores)
      _updateService = State(initialValue: initialUpdateService)
    }
  }

  var body: some Scene {
    WindowGroup("Sub Store") {
      if Self.isRunningUnitTests {
        Color.clear
          .frame(width: 1, height: 1)
      } else {
        MacRootView()
          .frame(
            minWidth: SubStoreMetrics.Shell.minWindowWidth,
            maxWidth: .infinity,
            minHeight: SubStoreMetrics.Shell.minWindowHeight,
            maxHeight: .infinity
          )
          .background(
            MacWindowMinSizeEnforcer(
              minSize: NSSize(
                width: SubStoreMetrics.Shell.minWindowWidth,
                height: SubStoreMetrics.Shell.minWindowHeight
              )
            )
          )
          .trackMacWindowVisibility()
          .environment(appState)
          .environment(preferences)
          .environment(coordinator)
          .environment(notifications)
          .environment(syncBus)
          .environment(tabStores)
          .environment(updateService)
          .preferredColorScheme(preferences.appearance.colorScheme)
          .environment(\.locale, preferences.effectiveLocale)
          .onOpenURL { url in
            coordinator.handle(url)
          }
          .task {
            preferences.syncLocalization()
            preferences.applyCurrentDockIcon()
            if coordinator.target == nil {
              coordinator.selectedSection = preferences.defaultLaunchSection
            }
            appState.attachNotifications(notifications)
            await appState.bootstrap()
          }
      }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentMinSize)
    .defaultSize(
      width: SubStoreMetrics.Shell.defaultWindowWidth,
      height: SubStoreMetrics.Shell.defaultWindowHeight
    )
    .commands {
      AppCommands(coordinator: coordinator, preferences: preferences)
    }

    Settings {
      MacSettingsWindowView()
        .frame(
          minWidth: SubStoreMetrics.Shell.settingsMinWindowWidth,
          minHeight: SubStoreMetrics.Shell.settingsMinWindowHeight
        )
        .background(
          MacWindowMinSizeEnforcer(
            minSize: NSSize(
              width: SubStoreMetrics.Shell.settingsMinWindowWidth,
              height: SubStoreMetrics.Shell.settingsMinWindowHeight
            ),
            configuresTransparentTitleBar: true
          )
        )
        .trackMacWindowVisibility()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
        .environment(tabStores)
        .environment(updateService)
        .preferredColorScheme(preferences.appearance.colorScheme)
        .environment(\.locale, preferences.effectiveLocale)
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentMinSize)
  }
}

private final class TestHostMemorySecureStore: SecureStoring, @unchecked Sendable {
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
