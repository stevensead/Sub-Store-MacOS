import Foundation
import Observation

enum NavigationCommandKind: Equatable, Sendable {
  case create
  case refresh
  case manageBackends
  case toggleSidebar
}

struct NavigationCommand: Equatable, Sendable {
  let id = UUID()
  let kind: NavigationCommandKind
}

/// macOS 侧边栏与深链导航协调器：统一驱动 8 个侧边栏业务分区、独立设置窗口请求与快捷键命令。
@MainActor
@Observable
final class NavigationCoordinator {
  var selectedSection = AppSection.subscriptions

  private(set) var target: DeepLinkTarget?
  private(set) var errorMessage: String?
  private(set) var command: NavigationCommand?
  /// 每次通过快捷键、侧栏按钮、深链或导入备份请求打开设置界面时递增。
  private(set) var settingsRequestCount: Int = 0
  /// 请求打开设置时可选指定的目标分类原始标识（例如导入备份跳转至同步与备份）。
  private(set) var requestedSettingsSectionID: String?

  func handle(_ url: URL) {
    do {
      open(try DeepLinkParser.parse(url))
    } catch {
      target = nil
      errorMessage = error.localizedDescription
    }
  }

  func open(_ target: DeepLinkTarget) {
    self.target = target
    errorMessage = nil
    applyNavigation(for: target)
  }

  func select(_ section: AppSection) {
    selectedSection = section
    target = .section(section)
  }

  func openSettings(sectionID: String? = nil) {
    requestedSettingsSectionID = sectionID
    settingsRequestCount &+= 1
    target = .settings
  }

  func consumeRequestedSettingsSection() -> String? {
    defer { requestedSettingsSectionID = nil }
    return requestedSettingsSectionID
  }

  func isActive(section: AppSection) -> Bool {
    selectedSection == section
  }

  func send(_ kind: NavigationCommandKind) {
    command = NavigationCommand(kind: kind)
  }

  func consumeTarget(if predicate: (DeepLinkTarget) -> Bool) {
    if let target, predicate(target) {
      self.target = nil
    }
  }

  func consumeCommand(_ id: UUID) {
    if command?.id == id {
      command = nil
    }
  }

  func dismissError() {
    errorMessage = nil
  }

  private func applyNavigation(for target: DeepLinkTarget) {
    switch target {
    case .connect:
      break
    case .section(let section):
      selectedSection = section
    case .settings:
      settingsRequestCount &+= 1
    case .subscription, .collection:
      selectedSection = .subscriptions
    case .file:
      selectedSection = .files
    case .artifact:
      selectedSection = .artifacts
    case .share:
      selectedSection = .shares
    case .importedFile(_, let kind):
      switch kind {
      case .subscriptions:
        selectedSection = .subscriptions
      case .files:
        selectedSection = .files
      case .backup:
        requestedSettingsSectionID = "syncBackup"
        settingsRequestCount &+= 1
      }
    }
  }
}

extension DeepLinkTarget {
  var section: AppSection? {
    switch self {
    case .connect, .settings:
      nil
    case .section(let section):
      section
    case .subscription, .collection:
      .subscriptions
    case .file:
      .files
    case .artifact:
      .artifacts
    case .share:
      .shares
    case .importedFile(_, let kind):
      switch kind {
      case .subscriptions: .subscriptions
      case .files: .files
      case .backup: nil
      }
    }
  }
}
