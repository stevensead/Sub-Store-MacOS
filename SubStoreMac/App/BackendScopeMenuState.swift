import SwiftUI

/// 顶部多后端切换菜单状态机（管理打开态、锚点坐标、悬停命中与后端管理弹窗开关）。
@MainActor
@Observable
final class BackendScopeMenuState {
  enum Row: Hashable, Sendable {
    case profile(UUID)
    case refreshCache
    case manageBackends
  }

  var isOpen = false
  var anchor: CGRect = .zero
  var pressed: Row?
  var showsBackendManagement = false
  var showsAddBackend = false
  @ObservationIgnored var frames: [Row: CGRect] = [:]

  func row(at point: CGPoint) -> Row? {
    frames.first { $0.value.contains(point) }?.key
  }

  func close() {
    pressed = nil
    frames.removeAll()
    withAnimation(.snappy) {
      isOpen = false
    }
  }

  func pick(
    _ row: Row,
    appState: AppState,
    notifications: AppNotificationCenter,
    syncBus: ResourceSyncBus
  ) {
    pressed = nil
    frames.removeAll()
    withAnimation(.snappy) {
      isOpen = false
    }

    switch row {
    case .profile(let id):
      guard let profile = appState.profiles.first(where: { $0.id == id }) else { return }
      if appState.currentProfile?.id == profile.id,
        appState.phase == .connected,
        !appState.isSwitchingBackend
      {
        return
      }
      appState.switchBackend(to: profile, notifications: notifications)
    case .refreshCache:
      notifications.show(
        title: L10n.tr("正在刷新后端缓存…"),
        kind: .progress,
        channel: "backend.cache"
      )
      Task { @MainActor in
        do {
          try await appState.refreshBackendCache()
          syncBus.notifyAllChanged()
          notifications.show(
            title: L10n.tr("后端缓存已刷新"),
            kind: .success,
            channel: "backend.cache"
          )
        } catch {
          notifications.show(
            title: L10n.tr("刷新缓存失败：%@", error.localizedDescription),
            kind: .error,
            channel: "backend.cache"
          )
        }
      }
    case .manageBackends:
      showsBackendManagement = true
    }
  }
}
