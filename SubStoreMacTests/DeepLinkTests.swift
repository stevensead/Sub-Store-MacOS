import Foundation
import Testing

@testable import SubStoreMac

struct DeepLinkTests {
  @Test
  func 自定义协议可以定位指定资源() throws {
    let subscriptionURL = try #require(
      URL(string: "substore://subscriptions/Flower%20Cloud")
    )
    let fileURL = try #require(URL(string: "substore://files/config.yaml"))

    #expect(try DeepLinkParser.parse(subscriptionURL) == .subscription("Flower Cloud"))
    #expect(try DeepLinkParser.parse(fileURL) == .file("config.yaml"))
  }

  @Test
  func 分享链接保留类型名称和Token() throws {
    let url = try #require(URL(string: "substore://share/sub/Flower?token=secret"))

    #expect(
      try DeepLinkParser.parse(url)
        == .share(type: .subscription, name: "Flower", token: "secret")
    )
  }

  @Test
  func 应用链接可以导入魔术路径和分享地址() throws {
    let url = try #require(
      URL(
        string:
          "https://app.example/connect?magicpath=private/path&shareBaseUrl=https%3A%2F%2Fshare.example"
      )
    )
    let origin = try #require(URL(string: "https://app.example"))

    #expect(
      try DeepLinkParser.parse(url)
        == .connect(
          api: nil,
          magicPath: "private/path",
          shareBaseURL: "https://share.example",
          sourceOrigin: origin
        )
    )
  }

  @Test
  func 未知页面返回明确错误() throws {
    let url = try #require(URL(string: "substore://missing"))

    #expect(throws: DeepLinkError.unsupportedPath) {
      try DeepLinkParser.parse(url)
    }
  }

  @Test
  func 文件导入可以区分订阅文件和完整备份() {
    let subscription = Data(#"[{"name":"demo","source":"remote"}]"#.utf8)
    let file = Data(#"[{"name":"config","type":"file"}]"#.utf8)
    let backup = Data(#"{"subscriptions":[],"collections":[],"files":[]}"#.utf8)

    #expect(
      ResourceImportClassifier.classify(data: subscription, filename: "sub.json")
        == .subscriptions
    )
    #expect(
      ResourceImportClassifier.classify(data: file, filename: "file.json") == .files
    )
    #expect(
      ResourceImportClassifier.classify(data: backup, filename: "backup.json") == .backup
    )
  }

  @Test
  @MainActor
  func 导航协调器会同步选择资源所属栏目() throws {
    let coordinator = NavigationCoordinator()
    let url = try #require(URL(string: "substore://artifacts/Stash"))

    coordinator.handle(url)
    #expect(coordinator.selectedSection == .artifacts)
    #expect(coordinator.target == .artifact("Stash"))

    let logsURL = try #require(URL(string: "substore://logs"))
    coordinator.handle(logsURL)
    #expect(coordinator.selectedSection == .logs)
    #expect(coordinator.target == .section(.logs))
  }
}
