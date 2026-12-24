import SwiftUI

/// macOS 独立 `Settings` 场景容器：
/// 直接复用统一的 `MacSettingsDialogView`（左侧 232pt 导航 + 搜索 + 当前后端切换器 + 右侧 640pt 居中白卡），
/// 确保无论从主窗口左下角齿轮、`⌘,` 还是系统菜单栏「设置…」打开，都呈现完全一致的双栏设置体验。
struct MacSettingsWindowView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores
  @Environment(AppUpdateService.self) private var updateService

  var body: some View {
    @Bindable var bindableUpdate = updateService

    ZStack(alignment: .bottom) {
      MacSettingsDialogView(presentation: .window) {
        dismiss()
      }

      SubStoreToastHost(bottomPadding: 20)
        .zIndex(900)
    }
    .frame(
      minWidth: SubStoreMetrics.Shell.settingsMinWindowWidth,
      idealWidth: 920,
      minHeight: SubStoreMetrics.Shell.settingsMinWindowHeight,
      idealHeight: 660
    )
    .tint(SubStorePalette.control)
    .environment(\.locale, preferences.effectiveLocale)
    .onChange(of: appState.connectionContextID, initial: true) { _, _ in
      updateService.bindGistTokenContext(
        appState: appState,
        settingsStore: tabStores.settings
      )
    }
    .onChange(of: tabStores.settings.loadState) { _, _ in
      updateService.notifyGistTokenContextChanged()
    }
    .onChange(of: tabStores.settings.writeState) { _, _ in
      updateService.notifyGistTokenContextChanged()
    }
    .sheet(isPresented: $bindableUpdate.showsUpdateSheet) {
      AppUpdateSheetView()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(tabStores)
        .environment(updateService)
        .environment(\.locale, preferences.effectiveLocale)
    }
  }
}
