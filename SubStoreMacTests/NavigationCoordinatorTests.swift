import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct NavigationCoordinatorTests {
  @Test
  func macOS侧边栏包含完整八个业务分区且分组完整() {
    #expect(AppSection.sidebarSections.count == 8)
    #expect(
      AppSection.sidebarSections == [
        .subscriptions,
        .files,
        .artifacts,
        .shares,
        .archives,
        .logs,
        .ageKeys,
        .iconLibrary,
      ]
    )
    let grouped = AppSidebarGroup.allCases.flatMap(\.sections)
    #expect(grouped == AppSection.sidebarSections)
  }

  @Test
  func 深链正确映射至八个独立侧栏分区() throws {
    let coordinator = NavigationCoordinator()

    let artifactURL = try #require(URL(string: "substore://artifacts/StashConfig"))
    coordinator.handle(artifactURL)
    #expect(coordinator.selectedSection == .artifacts)
    #expect(coordinator.target == .artifact("StashConfig"))
    #expect(coordinator.isActive(section: .artifacts))

    let shareURL = try #require(URL(string: "substore://share/sub/Flower?token=abc"))
    coordinator.handle(shareURL)
    #expect(coordinator.selectedSection == .shares)
    #expect(coordinator.target == .share(type: .subscription, name: "Flower", token: "abc"))

    let archivesURL = try #require(URL(string: "substore://archives"))
    coordinator.handle(archivesURL)
    #expect(coordinator.selectedSection == .archives)

    let logsURL = try #require(URL(string: "substore://logs"))
    coordinator.handle(logsURL)
    #expect(coordinator.selectedSection == .logs)

    let ageURL = try #require(URL(string: "substore://age-keys"))
    coordinator.handle(ageURL)
    #expect(coordinator.selectedSection == .ageKeys)

    let iconURL = try #require(URL(string: "substore://icon-library"))
    coordinator.handle(iconURL)
    #expect(coordinator.selectedSection == .iconLibrary)
  }

  @Test
  func 设置深链触发独立设置窗口请求而不覆盖侧栏选中项() throws {
    let coordinator = NavigationCoordinator()
    coordinator.select(.files)
    #expect(coordinator.settingsRequestCount == 0)

    let settingsURL = try #require(URL(string: "substore://settings"))
    coordinator.handle(settingsURL)

    #expect(coordinator.selectedSection == .files)
    #expect(coordinator.target == .settings)
    #expect(coordinator.settingsRequestCount == 1)
  }
}
