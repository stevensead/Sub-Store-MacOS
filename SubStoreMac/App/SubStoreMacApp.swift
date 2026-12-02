import SwiftUI

@main
struct SubStoreMacApp: App {
  @State private var appState = AppState()
  @State private var preferences = AppPreferences()
  @State private var coordinator = NavigationCoordinator()
  @State private var notifications = AppNotificationCenter()
  @State private var syncBus = ResourceSyncBus()
  @State private var tabStores = AppTabStores()

  var body: some Scene {
    WindowGroup("Sub-Store") {
      MacRootView()
        .frame(minWidth: 920, minHeight: 600)
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
        .environment(tabStores)
        .preferredColorScheme(preferences.appearance.colorScheme)
        .environment(\.locale, preferences.language.locale)
        .onOpenURL { url in
          coordinator.handle(url)
        }
        .task {
          appState.attachNotifications(notifications)
          await appState.bootstrap()
        }
    }
    .defaultSize(width: 1180, height: 760)
    .commands {
      AppCommands(coordinator: coordinator)
    }

    Settings {
      MacSettingsWindowView()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
        .environment(tabStores)
        .preferredColorScheme(preferences.appearance.colorScheme)
        .environment(\.locale, preferences.language.locale)
    }
  }
}
