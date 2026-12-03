import SwiftUI

/// macOS 侧边栏分区所属逻辑分组。
enum AppSidebarGroup: String, CaseIterable, Hashable, Identifiable, Sendable {
  case resources
  case maintenance

  var id: Self { self }

  var title: LocalizedStringKey {
    switch self {
    case .resources: "资源管理"
    case .maintenance: "维护与工具"
    }
  }

  var sections: [AppSection] {
    switch self {
    case .resources:
      [.subscriptions, .files, .artifacts, .shares]
    case .maintenance:
      [.archives, .logs, .ageKeys, .iconLibrary]
    }
  }
}

/// macOS 侧边栏 8 个业务分区（偏好设置由独立 `Settings` 窗口承载）。
enum AppSection: String, CaseIterable, Hashable, Identifiable, Sendable {
  case subscriptions
  case files
  case artifacts
  case shares
  case archives
  case logs
  case ageKeys
  case iconLibrary

  var id: Self { self }

  var title: LocalizedStringKey {
    switch self {
    case .subscriptions: "订阅"
    case .files: "文件"
    case .artifacts: "同步产物"
    case .shares: "分享"
    case .archives: "归档"
    case .logs: "日志"
    case .ageKeys: "Age 密钥"
    case .iconLibrary: "图标库"
    }
  }

  var displayName: String {
    switch self {
    case .subscriptions: "订阅"
    case .files: "文件"
    case .artifacts: "同步产物"
    case .shares: "分享"
    case .archives: "归档"
    case .logs: "日志"
    case .ageKeys: "Age 密钥"
    case .iconLibrary: "图标库"
    }
  }

  var systemImage: String {
    switch self {
    case .subscriptions: "rectangle.stack"
    case .files: "doc.text"
    case .artifacts: "arrow.triangle.2.circlepath"
    case .shares: "square.and.arrow.up"
    case .archives: "archivebox"
    case .logs: "doc.plaintext"
    case .ageKeys: "key"
    case .iconLibrary: "square.grid.2x2"
    }
  }

  var group: AppSidebarGroup {
    switch self {
    case .subscriptions, .files, .artifacts, .shares:
      .resources
    case .archives, .logs, .ageKeys, .iconLibrary:
      .maintenance
    }
  }

  /// 侧边栏完整 8 项平铺顺序。
  static let sidebarSections: [AppSection] = [
    .subscriptions,
    .files,
    .artifacts,
    .shares,
    .archives,
    .logs,
    .ageKeys,
    .iconLibrary,
  ]
}
