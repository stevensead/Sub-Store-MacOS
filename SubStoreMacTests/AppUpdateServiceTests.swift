import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct AppUpdateServiceTests {
  // MARK: - 1. 语义化版本解析与比对

  @Test
  func 语义化版本比对_支持前缀与多位数与预发布版() {
    #expect(AppSemanticVersion.isNewer("v1.0.1", than: "1.0.0"))
    #expect(AppSemanticVersion.isNewer("1.0.1", than: "v1.0.0"))
    #expect(AppSemanticVersion.isNewer("v1.10.0", than: "1.2.9"))
    #expect(AppSemanticVersion.isNewer("2.0.0", than: "1.9.9"))
    #expect(AppSemanticVersion.isNewer("1.0.1", than: "1.0.1-beta.1"))
    #expect(AppSemanticVersion.isNewer("1.0.1-beta.2", than: "1.0.1-beta.1"))

    #expect(!AppSemanticVersion.isNewer("1.0.0", than: "1.0.0"))
    #expect(!AppSemanticVersion.isNewer("v1.0.0", than: "1.0.1"))
    #expect(!AppSemanticVersion.isNewer("1.0.1-rc.1", than: "1.0.1"))
    #expect(!AppSemanticVersion.isNewer("invalid", than: "1.0.0"))
  }

  // MARK: - 2. Release JSON 解析与资产筛选（优先 arm64 / universal DMG，次选 ZIP）

  @Test
  func release解析_按架构优先挑选DMG并自动关联SHA256() throws {
    let json = """
      {
        "tag_name": "v1.2.0",
        "name": "Sub-Store macOS 1.2.0",
        "body": "## 更新亮点\\n- 新增冷启动动画\\n- 优化骨架屏体验",
        "html_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/tag/v1.2.0",
        "published_at": "2026-12-02T10:30:00Z",
        "assets": [
          {
            "name": "SubStoreMac-1.2.0-macos-x86_64.dmg",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.2.0/SubStoreMac-1.2.0-macos-x86_64.dmg",
            "size": 12000000
          },
          {
            "name": "SubStoreMac-1.2.0-macos-universal.dmg",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.2.0/SubStoreMac-1.2.0-macos-universal.dmg",
            "size": 18000000
          },
          {
            "name": "SubStoreMac-1.2.0-macos-arm64.dmg",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.2.0/SubStoreMac-1.2.0-macos-arm64.dmg",
            "size": 11500000
          },
          {
            "name": "SubStoreMac-1.2.0-macos-arm64.dmg.sha256",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.2.0/SubStoreMac-1.2.0-macos-arm64.dmg.sha256",
            "size": 102
          },
          {
            "name": "SubStoreMac-1.2.0-macos-arm64.zip",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.2.0/SubStoreMac-1.2.0-macos-arm64.zip",
            "size": 11000000
          }
        ]
      }
      """
    let data = Data(json.utf8)

    let armRelease = try AppUpdateService.parseRelease(from: data, hostArch: "arm64")
    #expect(armRelease.tagName == "v1.2.0")
    #expect(armRelease.version == "1.2.0")
    #expect(armRelease.assetName == "SubStoreMac-1.2.0-macos-arm64.dmg")
    #expect(armRelease.assetSize == 11_500_000)
    #expect(
      armRelease.sha256AssetURL?.lastPathComponent == "SubStoreMac-1.2.0-macos-arm64.dmg.sha256")
    #expect(armRelease.publishedAt != nil)

    let intelRelease = try AppUpdateService.parseRelease(from: data, hostArch: "x86_64")
    #expect(intelRelease.assetName == "SubStoreMac-1.2.0-macos-x86_64.dmg")
  }

  @Test
  func 资产筛选_无DMG时优雅回退ZIP() throws {
    let assets = [
      GitHubReleaseAsset(
        name: "SubStoreMac-1.2.0-macos-x86_64.zip",
        browserDownloadURL: try #require(URL(string: "https://example.com/x86_64.zip")),
        size: 100
      ),
      GitHubReleaseAsset(
        name: "SubStoreMac-1.2.0-macos-arm64.zip",
        browserDownloadURL: try #require(URL(string: "https://example.com/arm64.zip")),
        size: 100
      ),
      GitHubReleaseAsset(
        name: "SubStoreMac-1.2.0-macos-arm64.zip.sha256",
        browserDownloadURL: try #require(URL(string: "https://example.com/arm64.zip.sha256")),
        size: 64
      ),
    ]
    let picked = AppUpdateService.selectBestAsset(from: assets, hostArch: "arm64")
    #expect(picked?.name == "SubStoreMac-1.2.0-macos-arm64.zip")
    let sha = picked.flatMap { AppUpdateService.selectSHA256Asset(for: $0, in: assets) }
    #expect(sha?.name == "SubStoreMac-1.2.0-macos-arm64.zip.sha256")
  }

  // MARK: - 3. SHA-256 解析与真实文件流式哈希校验

  @Test
  func sha256解析与文件流式校验_精确匹配() throws {
    let tempFile = FileManager.default.temporaryDirectory
      .appendingPathComponent("substore-sha-test-\(UUID().uuidString).bin")
    let payload = Data("Sub-Store macOS update payload verification".utf8)
    try payload.write(to: tempFile)
    defer { try? FileManager.default.removeItem(at: tempFile) }

    let actual = try AppUpdateService.sha256Hex(of: tempFile)
    #expect(actual.count == 64)

    let multiLineChecksum = """
      0000000000000000000000000000000000000000000000000000000000000000  other.dmg
      \(actual)  SubStoreMac-1.2.0-macos-arm64.dmg
      """
    let parsed = AppUpdateService.parseSHA256Digest(
      from: multiLineChecksum,
      expectedFilename: "SubStoreMac-1.2.0-macos-arm64.dmg"
    )
    #expect(parsed == actual)
    #expect(AppUpdateService.parseSHA256Digest(from: actual) == actual)
    #expect(AppUpdateService.parseSHA256Digest(from: "not-a-valid-sha") == nil)
  }

  // MARK: - 4. 自动检查偏好、相对时间文案与状态机（200 / 404 / 限流 / 网络失败）

  @Test
  func 自动检查偏好持久化与上次检查时间文案() throws {
    let suite = "AppUpdateServiceTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let service1 = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    #expect(service1.autoUpdateMode == .onLaunch)
    #expect(service1.autoCheckUpdates)

    service1.autoUpdateMode = .manualOnly
    let service2 = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    #expect(service2.autoUpdateMode == .manualOnly)
    #expect(!service2.autoCheckUpdates)

    let now = Date(timeIntervalSince1970: 1_770_000_000)
    #expect(AppUpdateService.relativeLastCheckedText(for: nil, now: now) == L10n.tr("尚未检查更新"))
    #expect(
      AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-12), now: now)
        == L10n.tr("上次检查：刚刚")
    )
    #expect(
      AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-300), now: now)
        == L10n.tr("上次检查：%lld 分钟前", 5)
    )
    #expect(
      AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-7_200), now: now)
        == L10n.tr("上次检查：%lld 小时前", 2)
    )

    AppLocalization.withLanguage("zh-Hans") {
      #expect(AppUpdateService.relativeLastCheckedText(for: nil, now: now) == "尚未检查更新")
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-12), now: now)
          == "上次检查：刚刚"
      )
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-300), now: now)
          == "上次检查：5 分钟前"
      )
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-7_200), now: now)
          == "上次检查：2 小时前"
      )
    }

    AppLocalization.withLanguage("en") {
      #expect(AppUpdateService.relativeLastCheckedText(for: nil, now: now) == "Not checked yet")
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-12), now: now)
          == "Last checked: Just now"
      )
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-300), now: now)
          == "Last checked: 5 minutes ago"
      )
      #expect(
        AppUpdateService.relativeLastCheckedText(for: now.addingTimeInterval(-7_200), now: now)
          == "Last checked: 2 hours ago"
      )
    }
  }

  @Test
  func 更新检查状态机_覆盖有新版本_已最新_404无发布_限流与静默容错() async throws {
    let suite = "AppUpdateServiceTests.State.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let newReleaseJSON = Data(
      """
      {
        "tag_name": "v1.0.5",
        "name": "v1.0.5",
        "body": "- 修复问题",
        "html_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/tag/v1.0.5",
        "assets": [
          {
            "name": "SubStoreMac-1.0.5-macos-arm64.dmg",
            "browser_download_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.0.5/SubStoreMac-1.0.5-macos-arm64.dmg",
            "size": 9000000
          }
        ]
      }
      """.utf8
    )

    // 1. 发现新版本
    let svcNew = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(200, newReleaseJSON)),
      currentVersion: "1.0.0",
      hostArchitecture: "arm64",
      isRunningUnitTests: true
    )
    let stateNew = await svcNew.checkForUpdates(manual: true)
    #expect(svcNew.hasAvailableUpdate)
    #expect(svcNew.availableRelease?.version == "1.0.5")
    if case .updateAvailable(let info) = stateNew {
      #expect(info.assetName == "SubStoreMac-1.0.5-macos-arm64.dmg")
    } else {
      Issue.record("预期 updateAvailable，实际 \(stateNew)")
    }

    // 2. 当前版本已最新
    let svcUpToDate = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(200, newReleaseJSON)),
      currentVersion: "1.0.5",
      hostArchitecture: "arm64",
      isRunningUnitTests: true
    )
    let stateUpToDate = await svcUpToDate.checkForUpdates(manual: true)
    #expect(!svcUpToDate.hasAvailableUpdate)
    if case .upToDate(let info) = stateUpToDate {
      #expect(info?.version == "1.0.5")
    } else {
      Issue.record("预期 upToDate，实际 \(stateUpToDate)")
    }

    // 3. 404 暂无正式 Release（优雅不报错）
    let svc404 = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    let state404 = await svc404.checkForUpdates(manual: true)
    #expect(state404 == .noReleasePublished)
    #expect(svc404.statusHeadline == L10n.tr("已是最新版本"))

    // 4. 限流（403）：静默检查保持安静，手动检查展示明确提示
    let svcRateLimited = AppUpdateService(
      defaults: defaults,
      fetcher: StubUpdateFetcher(result: .status(403, Data())),
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    let silentState = await svcRateLimited.checkForUpdates(manual: false)
    if case .failed = silentState {
      Issue.record("静默检查遇限流不应暴露 failed 报错态")
    }
    let manualState = await svcRateLimited.checkForUpdates(manual: true)
    if case .failed(let msg) = manualState {
      #expect(msg == L10n.tr("GitHub API 访问频率受限，请稍后再试"))
    } else {
      Issue.record("手动检查遇限流应返回 failed，实际 \(manualState)")
    }
  }

  // MARK: - 5. 开发目录保护、重启脚本契约与设置搜索目录命中

  @Test
  func 开发目录检测_重启脚本生成与关于页搜索高亮() {
    #expect(
      AppUpdateService.isDevelopmentBuildLocation(
        URL(
          fileURLWithPath:
            "/Users/dev/Library/Developer/Xcode/DerivedData/SubStoreMac/Build/Products/Debug/SubStoreMac.app"
        )
      )
    )
    #expect(
      !AppUpdateService.isDevelopmentBuildLocation(
        URL(fileURLWithPath: "/Applications/SubStoreMac.app")
      )
    )

    let script = AppUpdateService.buildRestartReplaceScript(
      pid: 42_123,
      sourceAppURL: URL(fileURLWithPath: "/tmp/new/SubStoreMac.app"),
      targetAppURL: URL(fileURLWithPath: "/Applications/SubStoreMac.app"),
      cleanupDirectoryURL: URL(fileURLWithPath: "/tmp/new")
    )
    #expect(script.contains("PID=42123"))
    #expect(script.contains("com.apple.quarantine"))
    #expect(script.contains("/usr/bin/open -n"))

    // 设置搜索关键词命中校验
    for keyword in ["更新", "检查更新", "版本号"] {
      let result = MacSettingsSearchCatalog.search(keyword)
      #expect(result.matchingSections.contains(.about), "关键词「\(keyword)」应命中关于分组")
    }
    #expect(MacSettingsSearchCatalog.search("检查更新").matchesItem("about.update"))
    #expect(MacSettingsSearchCatalog.search("自动更新").matchesItem("about.autoUpdate"))
  }
}

private struct StubUpdateFetcher: AppUpdateFetching {
  enum ResponseKind: Sendable {
    case status(Int, Data)
    case error(URLError.Code)
  }

  let result: ResponseKind

  func fetchData(from request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let url = request.url ?? AppUpdateService.latestReleaseAPIURL
    switch result {
    case .status(let code, let data):
      let response = HTTPURLResponse(
        url: url,
        statusCode: code,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )!
      return (data, response)
    case .error(let code):
      throw URLError(code)
    }
  }
}
