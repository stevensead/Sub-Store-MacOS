import AppKit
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

    // 4. 限流（403 + X-RateLimit-Remaining: 0）：静默检查保持安静，手动检查展示明确提示
    let rateLimitResetTimestamp = 1_770_003_600.0
    let svcRateLimited = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: StubUpdateFetcher(
        result: .status(
          403,
          Data(#"{"message":"API rate limit exceeded"}"#.utf8),
          headers: [
            "X-RateLimit-Limit": "60",
            "X-RateLimit-Remaining": "0",
            "X-RateLimit-Reset": "\(Int(rateLimitResetTimestamp))",
          ]
        )
      ),
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    let silentState = await svcRateLimited.checkForUpdates(manual: false)
    if case .failed = silentState {
      Issue.record("静默检查遇限流不应暴露 failed 报错态")
    }
    let manualState = await svcRateLimited.checkForUpdates(manual: true)
    if case .failed(let msg) = manualState {
      let expectedReset = Date(timeIntervalSince1970: rateLimitResetTimestamp)
      #expect(
        svcRateLimited.lastFailureDetail
          == .rateLimited(resetAt: expectedReset, usedToken: false)
      )
      #expect(
        msg
          == L10n.tr(
            "GitHub API 访问频率受限，预计 %@ 重置",
            AppUpdateService.formattedResetTime(expectedReset)
          )
      )
      #expect(svcRateLimited.lastRateLimit?.limit == 60)
      #expect(svcRateLimited.lastRateLimit?.remaining == 0)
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
      sourceAppURL: URL(fileURLWithPath: "/tmp/new/Sub Store.app"),
      targetAppURL: URL(fileURLWithPath: "/Applications/Sub Store.app"),
      cleanupDirectoryURL: URL(fileURLWithPath: "/tmp/new"),
      launchUID: 501
    )
    #expect(script.contains("PID=42123"))
    #expect(script.contains("LAUNCH_UID=501"))
    #expect(script.contains("trap '' HUP"))
    #expect(script.contains("/usr/bin/ditto \"$SRC\" \"$STAGED\""))
    #expect(script.contains("com.apple.quarantine"))
    #expect(script.contains("/usr/bin/open -n"))
    #expect(script.contains("/bin/launchctl asuser \"$LAUNCH_UID\""))

    // 设置搜索关键词命中校验
    for keyword in ["更新", "检查更新", "版本号", "token", "令牌", "限流", "rate limit", "gist"] {
      let result = MacSettingsSearchCatalog.search(keyword)
      #expect(result.matchingSections.contains(.about), "关键词「\(keyword)」应命中关于分组")
    }
    #expect(MacSettingsSearchCatalog.search("检查更新").matchesItem("about.update"))
    #expect(MacSettingsSearchCatalog.search("自动更新").matchesItem("about.autoUpdate"))
    #expect(MacSettingsSearchCatalog.search("token").matchesItem("about.githubToken"))
    #expect(MacSettingsSearchCatalog.search("限流").matchesItem("about.githubToken"))
    #expect(MacSettingsSearchCatalog.search("rate limit").matchesItem("about.githubToken"))
    #expect(MacSettingsSearchCatalog.search("令牌").matchesItem("about.githubToken"))
  }

  // MARK: - 7. ETag 条件请求与 304 Not Modified 零配额命中

  @Test
  func etag缓存与304零配额命中_支持跨实例持久化与无缓存降级重试() async throws {
    let suite = "AppUpdateServiceTests.ETag.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let releaseJSON = Data(
      """
      {
        "tag_name": "v1.3.0",
        "name": "v1.3.0",
        "body": "- ETag 零配额优化",
        "html_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/tag/v1.3.0",
        "assets": []
      }
      """.utf8
    )

    let queue = RecordingUpdateFetcher(responses: [
      .status(
        200,
        releaseJSON,
        headers: [
          "ETag": #"W/"etag-v130""#,
          "X-RateLimit-Limit": "60",
          "X-RateLimit-Remaining": "59",
        ]
      ),
      .status(
        304,
        Data(),
        headers: [
          "X-RateLimit-Limit": "60",
          "X-RateLimit-Remaining": "59",
        ]
      ),
    ])

    let service1 = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: queue,
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )

    // 首次请求不带 If-None-Match，收到 200 并缓存 ETag
    let firstState = await service1.checkForUpdates(manual: true)
    if case .updateAvailable(let info) = firstState {
      #expect(info.version == "1.3.0")
    } else {
      Issue.record("预期首次返回 updateAvailable，实际 \(firstState)")
    }
    let firstCheckedAt = try #require(service1.lastCheckedAt)

    // 重建服务实例验证 ETag 与缓存持久化，第二次请求携带 If-None-Match 并命中 304
    let service2 = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: queue,
      currentVersion: "1.3.0",
      isRunningUnitTests: true
    )
    let secondState = await service2.checkForUpdates(manual: true)
    if case .upToDate(let info) = secondState {
      #expect(info?.version == "1.3.0")
    } else {
      Issue.record("预期 304 复用缓存判定 upToDate，实际 \(secondState)")
    }
    #expect(try #require(service2.lastCheckedAt) >= firstCheckedAt)

    let requests = await queue.capturedRequests()
    #expect(requests.count == 2)
    #expect(requests[0].value(forHTTPHeaderField: "If-None-Match") == nil)
    #expect(requests[0].value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2022-11-28")
    #expect(requests[1].value(forHTTPHeaderField: "If-None-Match") == #"W/"etag-v130""#)

    // 无缓存情况下意外收到 304 不应卡死：不发 If-None-Match，且即便上游异常返回 304 也会走结构化失败
    let emptySuite = "AppUpdateServiceTests.ETagEmpty.\(UUID().uuidString)"
    let emptyDefaults = try #require(UserDefaults(suiteName: emptySuite))
    defer { emptyDefaults.removePersistentDomain(forName: emptySuite) }
    emptyDefaults.set(#"W/"stale-etag""#, forKey: "app.update.cached-release-etag")

    let fallbackFetcher = RecordingUpdateFetcher(responses: [
      .status(200, releaseJSON, headers: ["ETag": #"W/"fresh-etag""#])
    ])
    let serviceNoCache = AppUpdateService(
      defaults: emptyDefaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: fallbackFetcher,
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )
    let fallbackState = await serviceNoCache.checkForUpdates(manual: true)
    #expect(serviceNoCache.availableRelease?.version == "1.3.0")
    if case .updateAvailable = fallbackState {
      let sent = await fallbackFetcher.capturedRequests()
      #expect(sent.first?.value(forHTTPHeaderField: "If-None-Match") == nil)
    } else {
      Issue.record("无缓存场景应拉取 200 并返回 updateAvailable，实际 \(fallbackState)")
    }
  }

  // MARK: - 8. 403/429 限流区分与 401 令牌无效处理

  @Test
  func 限流403与429_普通403及401令牌无效精准区分() async throws {
    let suite = "AppUpdateServiceTests.Errors.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let resetDate = Date(timeIntervalSince1970: 1_770_004_200)
    let fetcher = RecordingUpdateFetcher(responses: [
      // 1. 429 限流
      .status(
        429,
        Data(),
        headers: [
          "X-RateLimit-Limit": "60",
          "X-RateLimit-Remaining": "0",
          "X-RateLimit-Reset": "\(Int(resetDate.timeIntervalSince1970))",
        ]
      ),
      // 2. 普通 403（非限流）
      .status(
        403,
        Data(#"{"message":"Resource not accessible"}"#.utf8),
        headers: [
          "X-RateLimit-Limit": "5000",
          "X-RateLimit-Remaining": "4980",
        ]
      ),
      // 3. 401 令牌无效
      .status(401, Data(#"{"message":"Bad credentials"}"#.utf8)),
    ])

    let secureStore = InMemoryUpdateSecureStore()
    try secureStore.set(Data("ghp_valid_format_token".utf8), for: "app.update.custom-github-token")

    let service = AppUpdateService(
      defaults: defaults,
      secureStore: secureStore,
      fetcher: fetcher,
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )

    // 429 匿名限流
    _ = await service.checkForUpdates(manual: true)
    #expect(service.lastFailureDetail == .rateLimited(resetAt: resetDate, usedToken: false))
    #expect(service.lastFailureDetail?.isActionableAuthOrRateLimit == true)

    // 切换自定义令牌后测试普通 403 不误判为限流
    service.githubTokenSource = .custom
    _ = await service.checkForUpdates(manual: true)
    #expect(service.lastFailureDetail == .httpStatus(403))
    #expect(service.lastFailureDetail?.isRateLimited == false)

    // 401 令牌无效
    let state401 = await service.checkForUpdates(manual: true)
    #expect(service.lastFailureDetail == .invalidToken)
    #expect(service.lastFailureDetail?.isInvalidToken == true)
    if case .failed(let msg) = state401 {
      #expect(msg == L10n.tr("GitHub 令牌无效或已过期，请检查或重新配置"))
    } else {
      Issue.record("401 应进入 failed 状态，实际 \(state401)")
    }

    let detailMessage = service.lastFailureDetail?.detailedMessage(tokenSource: .custom) ?? ""
    #expect(detailMessage.contains("401"))
  }

  // MARK: - 9. 三种令牌来源注入与 GitLab / glpat- 防误发守卫

  @Test
  func 令牌来源注入逻辑与GitLab安全守卫_绝不把GitLab令牌发给GitHub() async throws {
    let suite = "AppUpdateServiceTests.TokenSources.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let releaseJSON = Data(
      """
      {
        "tag_name": "v1.0.0",
        "name": "v1.0.0",
        "body": "",
        "html_url": "https://github.com/stevensead/Sub-Store-MacOS/releases/tag/v1.0.0",
        "assets": []
      }
      """.utf8
    )

    let fetcher = RecordingUpdateFetcher(
      responses: Array(repeating: .status(200, releaseJSON), count: 5)
    )
    let secureStore = InMemoryUpdateSecureStore()
    try secureStore.set(
      Data("github_pat_11ABCDEF_fine_grained".utf8),
      for: "app.update.custom-github-token"
    )

    let profileID = UUID()
    var snapshot = AppUpdateGistTokenSnapshot(
      profileID: profileID,
      profileName: "主后端",
      syncPlatform: "github",
      token: "ghp_reused_github_gist_token"
    )

    let service = AppUpdateService(
      defaults: defaults,
      secureStore: secureStore,
      fetcher: fetcher,
      currentVersion: "1.0.0",
      isRunningUnitTests: true,
      gistContextProvider: { snapshot }
    )

    // 1. .none 匿名访问：不带 Authorization
    service.githubTokenSource = .none
    _ = await service.checkForUpdates(manual: true)

    // 2. .reuseGistToken（GitHub 平台 + 合法令牌）：注入 Bearer Gist 令牌
    service.githubTokenSource = .reuseGistToken
    #expect(service.currentGistTokenAvailability().isAvailable)
    _ = await service.checkForUpdates(manual: true)

    // 3. .reuseGistToken（GitLab 平台）：绝不注入 Authorization
    snapshot = AppUpdateGistTokenSnapshot(
      profileID: profileID,
      profileName: "GitLab后端",
      syncPlatform: "gitlab",
      token: "ghp_even_if_looks_like_github"
    )
    service.notifyGistTokenContextChanged()
    #expect(
      service.currentGistTokenAvailability()
        == .unsupportedPlatform(platform: "gitlab", profileName: "GitLab后端")
    )
    #expect(service.resolveEffectiveGitHubToken() == nil)
    _ = await service.checkForUpdates(manual: true)

    // 4. .reuseGistToken（平台标为 github 但令牌是 glpat- 前缀）：绝不注入 Authorization
    snapshot = AppUpdateGistTokenSnapshot(
      profileID: profileID,
      profileName: "误填后端",
      syncPlatform: "github",
      token: "glpat-secret-gitlab-token-12345"
    )
    service.notifyGistTokenContextChanged()
    #expect(
      service.currentGistTokenAvailability()
        == .unsupportedPlatform(platform: "gitlab", profileName: "误填后端")
    )
    #expect(service.resolveEffectiveGitHubToken() == nil)
    _ = await service.checkForUpdates(manual: true)

    // 5. .custom（Fine-grained PAT）：注入 Bearer 独立令牌
    service.githubTokenSource = .custom
    _ = await service.checkForUpdates(manual: true)

    let requests = await fetcher.capturedRequests()
    #expect(requests.count == 5)
    #expect(requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(
      requests[1].value(forHTTPHeaderField: "Authorization")
        == "Bearer ghp_reused_github_gist_token"
    )
    #expect(requests[2].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(requests[3].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(
      requests[4].value(forHTTPHeaderField: "Authorization")
        == "Bearer github_pat_11ABCDEF_fine_grained"
    )

    // 安全断言：任何令牌绝不写入 UserDefaults 明文或诊断报告
    let persistedDict = defaults.persistentDomain(forName: suite) ?? [:]
    let serializedDefaults = String(describing: persistedDict)
    #expect(!serializedDefaults.contains("github_pat_11ABCDEF_fine_grained"))
    #expect(!serializedDefaults.contains("ghp_reused_github_gist_token"))
    #expect(!serializedDefaults.contains("glpat-secret-gitlab-token-12345"))

    let appState = AppState(
      profileStore: BackendProfileStore(defaults: defaults, secureStore: secureStore)
    )
    let diagnostics = AppDiagnostics.report(appState: appState)
    #expect(!diagnostics.contains("github_pat_11ABCDEF_fine_grained"))
    #expect(!diagnostics.contains("ghp_reused_github_gist_token"))
  }

  // MARK: - 10. 独立令牌加密保存/移除与 /rate_limit + /user 配额校验（含 Fine-grained 降级）

  @Test
  func 独立令牌保存验证与移除_含FineGrained令牌user403优雅降级与匿名配额查询() async throws {
    let suite = "AppUpdateServiceTests.Validation.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let rateLimitAuthedJSON = Data(
      #"{"resources":{"core":{"limit":5000,"remaining":4992,"reset":1770007200}}}"#.utf8
    )
    let rateLimitAnonJSON = Data(
      #"{"resources":{"core":{"limit":60,"remaining":58,"reset":1770007200}}}"#.utf8
    )
    let userJSON = Data(#"{"login":"stevensead"}"#.utf8)

    let fetcher = RecordingUpdateFetcher(responses: [
      // 1. Classic PAT: /rate_limit 200 + /user 200
      .status(200, rateLimitAuthedJSON),
      .status(200, userJSON),
      // 2. Fine-grained PAT: /rate_limit 200 + /user 403（优雅降级，不失败）
      .status(200, rateLimitAuthedJSON),
      .status(403, Data(#"{"message":"Resource not accessible by personal access token"}"#.utf8)),
      // 3. 无效令牌: /rate_limit 401（绝不覆盖保存）
      .status(401, Data(#"{"message":"Bad credentials"}"#.utf8)),
      // 4. 移除后匿名查询配额: /rate_limit 200（不调 /user）
      .status(200, rateLimitAnonJSON),
    ])

    let secureStore = InMemoryUpdateSecureStore()
    let service = AppUpdateService(
      defaults: defaults,
      secureStore: secureStore,
      fetcher: fetcher,
      currentVersion: "1.0.0",
      isRunningUnitTests: true
    )

    // 先验证 glpat- 格式被本地拦截，零网络请求
    let gitLabResult = await service.saveAndVerifyCustomToken("glpat-should-never-send")
    if case .failed(let msg) = gitLabResult {
      #expect(msg == L10n.tr("检测到 GitLab 令牌格式，请输入有效的 GitHub 个人访问令牌"))
    } else {
      Issue.record("GitLab 令牌应在本地被拒绝，实际 \(gitLabResult)")
    }
    #expect(await fetcher.capturedRequests().isEmpty)
    #expect(!service.hasCustomGitHubToken)

    // 1. 保存并验证 Classic PAT
    let classicResult = await service.saveAndVerifyCustomToken("ghp_classic_token_123")
    if case .verified(let info) = classicResult {
      #expect(info.login == "stevensead")
      #expect(info.usedToken)
      #expect(info.rateLimit.limit == 5_000)
      #expect(info.rateLimit.remaining == 4_992)
    } else {
      Issue.record("Classic PAT 应验证成功，实际 \(classicResult)")
    }
    #expect(service.hasCustomGitHubToken)
    #expect(service.customTokenLogin == "stevensead")
    #expect(service.githubTokenSource == .custom)
    #expect(
      secureStore.string(for: "app.update.custom-github-token") == "ghp_classic_token_123"
    )

    // 2. 保存并验证 Fine-grained PAT（/user 返回 403 仍视为有效）
    let fineGrainedResult = await service.saveAndVerifyCustomToken("github_pat_fine_456")
    if case .verified(let info) = fineGrainedResult {
      #expect(info.login == nil)
      #expect(info.usedToken)
      #expect(info.rateLimit.limit == 5_000)
      #expect(info.rateLimit.remaining == 4_992)
    } else {
      Issue.record("Fine-grained PAT /user 403 应优雅降级为有效，实际 \(fineGrainedResult)")
    }
    #expect(service.hasCustomGitHubToken)
    #expect(service.customTokenLogin == nil)
    #expect(
      secureStore.string(for: "app.update.custom-github-token") == "github_pat_fine_456"
    )

    // 3. 无效令牌返回 401，不覆盖已保存的合法令牌
    let invalidResult = await service.saveAndVerifyCustomToken("ghp_invalid_token")
    if case .failed = invalidResult {
      #expect(
        secureStore.string(for: "app.update.custom-github-token") == "github_pat_fine_456"
      )
    } else {
      Issue.record("无效令牌应返回 failed，实际 \(invalidResult)")
    }

    // 4. 一键移除独立令牌，自动切回匿名并清理保险库与登录名
    #expect(service.removeCustomGitHubToken())
    #expect(!service.hasCustomGitHubToken)
    #expect(service.customTokenLogin == nil)
    #expect(service.githubTokenSource == .none)
    #expect(secureStore.string(for: "app.update.custom-github-token") == nil)

    // 5. 匿名查询当前配额（不带 Authorization，仅调 /rate_limit）
    let anonResult = await service.fetchCurrentRateLimit()
    if case .verified(let info) = anonResult {
      #expect(!info.usedToken)
      #expect(info.login == nil)
      #expect(info.rateLimit.limit == 60)
      #expect(info.rateLimit.remaining == 58)
    } else {
      Issue.record("匿名配额查询应成功，实际 \(anonResult)")
    }

    let captured = await fetcher.capturedRequests()
    #expect(captured.count == 6)
    #expect(captured[0].url == AppUpdateService.rateLimitAPIURL)
    #expect(captured[1].url == AppUpdateService.userAPIURL)
    #expect(captured[5].url == AppUpdateService.rateLimitAPIURL)
    #expect(captured[5].value(forHTTPHeaderField: "Authorization") == nil)
  }

  // MARK: - 6. 非沙盒真实 DMG 挂载提取与独立会话替换脚本端到端验证

  @Test
  func 非沙盒环境_真实临时DMG挂载提取并校验应用包且安全卸载卷() throws {
    let fm = FileManager.default
    let rootDir = fm.temporaryDirectory
      .appendingPathComponent("AppUpdateDMGTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: rootDir) }

    let stageDir = rootDir.appendingPathComponent("stage", isDirectory: true)
    let workDir = rootDir.appendingPathComponent("work", isDirectory: true)
    let dmgURL = rootDir.appendingPathComponent("Sub-Store-test.dmg")
    let sampleApp = stageDir.appendingPathComponent("Sub Store.app", isDirectory: true)
    let contentsDir = sampleApp.appendingPathComponent("Contents", isDirectory: true)
    let macOSDir = contentsDir.appendingPathComponent("MacOS", isDirectory: true)
    try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)

    let infoPlist = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
        <key>CFBundleIdentifier</key>
        <string>org.substore.SubStoreMac</string>
        <key>CFBundleShortVersionString</key>
        <string>1.0.2</string>
      </dict>
      </plist>
      """
    try infoPlist.write(
      to: contentsDir.appendingPathComponent("Info.plist"),
      atomically: true,
      encoding: .utf8
    )

    let executableURL = macOSDir.appendingPathComponent("Sub Store")
    try "#!/bin/sh\necho SubStoreV2\n".write(to: executableURL, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executableURL.path)

    // 使用系统 hdiutil 创建真实 UDZO DMG
    let volumeName = "SubStoreTest-\(UUID().uuidString.prefix(8))"
    let createProc = Process()
    createProc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    createProc.arguments = [
      "create",
      "-volname", volumeName,
      "-srcfolder", stageDir.path,
      "-fs", "HFS+",
      "-format", "UDZO",
      "-ov",
      dmgURL.path,
    ]
    createProc.standardOutput = FileHandle.nullDevice
    createProc.standardError = FileHandle.nullDevice
    try createProc.run()
    createProc.waitUntilExit()
    #expect(createProc.terminationStatus == 0, "测试临时 DMG 创建应成功")

    // 执行真实挂载、提取、校验与卸载
    let extractedApp = try AppUpdateService.extractAppBundle(from: dmgURL, workDirectory: workDir)
    #expect(extractedApp.lastPathComponent == "Sub Store.app")
    #expect(AppUpdateService.validateExtractedAppBundle(at: extractedApp))
    let extractedBin = extractedApp.appendingPathComponent("Contents/MacOS/Sub Store")
    #expect(try String(contentsOf: extractedBin, encoding: .utf8).contains("SubStoreV2"))

    // 确认临时卷已彻底 detach
    let mountedPath = "/Volumes/\(volumeName)"
    #expect(!fm.fileExists(atPath: mountedPath), "提取完成后 DMG 卷必须已安全卸载")
  }

  @Test
  func 非沙盒环境_独立会话启动替换脚本并完成原子替换与清理() async throws {
    let fm = FileManager.default
    let rootDir = fm.temporaryDirectory
      .appendingPathComponent("AppUpdateReplaceTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: rootDir) }

    let workDir = rootDir.appendingPathComponent("work", isDirectory: true)
    let sourceApp = workDir.appendingPathComponent("Sub Store.app", isDirectory: true)
    let targetApp = rootDir.appendingPathComponent("Sub Store.app", isDirectory: true)
    try fm.createDirectory(at: sourceApp, withIntermediateDirectories: true)
    try fm.createDirectory(at: targetApp, withIntermediateDirectories: true)

    try "v1-old".write(
      to: targetApp.appendingPathComponent("version.txt"),
      atomically: true,
      encoding: .utf8
    )
    try "v2-new".write(
      to: sourceApp.appendingPathComponent("version.txt"),
      atomically: true,
      encoding: .utf8
    )

    // 生成真实替换脚本，并将末尾 open 命令替换为写入完成标记（避免单测中真正启动假 .app）
    let doneMarker = rootDir.appendingPathComponent("replace-done.marker")
    let rawScript = AppUpdateService.buildRestartReplaceScript(
      pid: 999_999,
      sourceAppURL: sourceApp,
      targetAppURL: targetApp,
      cleanupDirectoryURL: workDir
    )
    let testScript = rawScript.replacingOccurrences(
      of: "/usr/bin/open -n \"$DST\"",
      with: "/usr/bin/touch '\(doneMarker.path)'"
    )
    let scriptURL = workDir.appendingPathComponent("install-update.sh")
    try testScript.write(to: scriptURL, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

    // 通过 posix_spawn + POSIX_SPAWN_SETSID 启动脱离父进程的替换脚本
    let launched = AppUpdateService.launchDetachedShellScript(at: scriptURL)
    #expect(launched)

    // 轮询等待脚本在独立会话中完成原子替换（上限 5 秒）
    for _ in 0..<50 {
      if fm.fileExists(atPath: doneMarker.path) {
        break
      }
      try await Task.sleep(for: .milliseconds(100))
    }

    #expect(fm.fileExists(atPath: doneMarker.path), "独立会话替换脚本应在超时前完成执行")
    let replacedVersion = try String(
      contentsOf: targetApp.appendingPathComponent("version.txt"),
      encoding: .utf8
    )
    #expect(replacedVersion == "v2-new")
    #expect(!fm.fileExists(atPath: workDir.path), "临时工作目录应被自动清理")
  }

  // MARK: - 11. 自动更新拉起脚本成功后的模态解除、优雅退出与兜底强退编排

  @Test
  func 更新替换脚本拉起成功_关闭弹窗并解除嵌套模态Sheet且按序触发优雅退出与兜底强退() throws {
    let suite = "AppUpdateServiceTests.RestartTermination.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    // 构造真实 AppKit 窗口与嵌套模态 Sheet，验证会由内向外解除附着模态阻塞并中止 modalWindow
    let parentWindow = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let outerSheet = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 260, height: 160),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let nestedSheet = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let fakeModalWindow = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    parentWindow.beginSheet(outerSheet, completionHandler: nil)
    outerSheet.beginSheet(nestedSheet, completionHandler: nil)
    defer {
      outerSheet.endSheet(nestedSheet)
      parentWindow.endSheet(outerSheet)
      nestedSheet.orderOut(nil)
      outerSheet.orderOut(nil)
      parentWindow.orderOut(nil)
      fakeModalWindow.orderOut(nil)
    }

    var events: [String] = []
    var pendingMainTickWork: (@MainActor () -> Void)?
    var pendingForceExitDelay: TimeInterval?
    var pendingForceExitWork: (@MainActor () -> Void)?
    var abortModalCallCount = 0

    let spyDriver = AppUpdateTerminationDriver(
      dismissModalPresentations: {
        let count = AppUpdateService.dismissAllAppKitModalPresentations(
          windows: [parentWindow, outerSheet, nestedSheet],
          modalWindow: abortModalCallCount == 0 ? fakeModalWindow : nil,
          inspectLiveModalWindow: false,
          abortModal: {
            abortModalCallCount += 1
            events.append("abortModal")
          }
        )
        events.append("dismissModals:\(count)")
        return count
      },
      scheduleOnMainNextTick: { work in
        events.append("scheduleNextTick")
        pendingMainTickWork = work
      },
      requestGracefulTermination: {
        events.append("gracefulTerminate")
      },
      scheduleForceExit: { delay, work in
        events.append("scheduleForceExit")
        pendingForceExitDelay = delay
        pendingForceExitWork = work
      },
      forceExit: {
        events.append("forceExit")
      }
    )

    let service = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.4",
      isRunningUnitTests: true,
      terminationDriver: spyDriver
    )
    service.presentUpdateSheet()
    #expect(service.showsUpdateSheet)

    let dummyPackage = FileManager.default.temporaryDirectory
      .appendingPathComponent("Sub-Store-1.0.5-macos-arm64.dmg")
    service.handleRestartReplaceScriptLaunchResult(
      launched: true,
      fallbackPackageURL: dummyPackage
    )

    // 1. 更新弹窗状态立即关闭
    #expect(!service.showsUpdateSheet)
    // 2. 立即解除所有附着模态 Sheet（含嵌套）并中止活动模态窗口
    #expect(outerSheet.attachedSheet == nil)
    #expect(parentWindow.attachedSheet == nil)
    #expect(abortModalCallCount == 1)
    #expect(events == ["abortModal", "dismissModals:2", "scheduleNextTick", "scheduleForceExit"])
    #expect(pendingForceExitDelay == AppUpdateService.defaultForceExitDelay)

    // 3. 下一主线程微拍执行优雅退出前会再做一次模态清理并触发优雅退出
    let nextTick = try #require(pendingMainTickWork)
    nextTick()
    #expect(events.suffix(2) == ["dismissModals:0", "gracefulTerminate"])

    // 4. 若 0.6s 兜底计时器到期且进程仍未退出，触发兜底强退回调
    let forceExitWork = try #require(pendingForceExitWork)
    forceExitWork()
    #expect(events.last == "forceExit")
  }

  @Test
  func 更新替换脚本拉起失败与单测默认安全防护_绝不退出测试进程() throws {
    let suite = "AppUpdateServiceTests.RestartSafety.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    var terminateCalled = false
    var forceExitCalled = false
    let spyDriver = AppUpdateTerminationDriver(
      dismissModalPresentations: { 0 },
      scheduleOnMainNextTick: { work in work() },
      requestGracefulTermination: { terminateCalled = true },
      scheduleForceExit: { _, work in work() },
      forceExit: { forceExitCalled = true }
    )

    let serviceWithSpy = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.4",
      isRunningUnitTests: true,
      terminationDriver: spyDriver
    )
    serviceWithSpy.presentUpdateSheet()

    let dummyPackage = FileManager.default.temporaryDirectory
      .appendingPathComponent("missing-\(UUID().uuidString).dmg")
    serviceWithSpy.handleRestartReplaceScriptLaunchResult(
      launched: false,
      fallbackPackageURL: dummyPackage
    )
    #expect(serviceWithSpy.showsUpdateSheet)
    #expect(!terminateCalled)
    #expect(!forceExitCalled)
    if case .readyForManualInstall(let url, _) = serviceWithSpy.installState {
      #expect(url == dummyPackage)
    } else {
      Issue.record("脚本拉起失败应降级为 readyForManualInstall，实际 \(serviceWithSpy.installState)")
    }

    // 单测环境下不注入自定义驱动，直接调用默认 live 路径，应仅关闭弹窗与清理模态，绝不退出测试进程
    let liveGuardedService = AppUpdateService(
      defaults: defaults,
      secureStore: InMemoryUpdateSecureStore(),
      fetcher: StubUpdateFetcher(result: .status(404, Data())),
      currentVersion: "1.0.4",
      isRunningUnitTests: true
    )
    liveGuardedService.presentUpdateSheet()
    liveGuardedService.triggerTerminationForUpdateRestart()
    #expect(!liveGuardedService.showsUpdateSheet)
  }
}

private struct StubUpdateFetcher: AppUpdateFetching {
  enum ResponseKind: Sendable {
    case status(Int, Data, headers: [String: String]? = nil)
    case error(URLError.Code)
  }

  let result: ResponseKind

  func fetchData(from request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let url = request.url ?? AppUpdateService.latestReleaseAPIURL
    switch result {
    case .status(let code, let data, let headers):
      let response = HTTPURLResponse(
        url: url,
        statusCode: code,
        httpVersion: "HTTP/1.1",
        headerFields: headers
      )!
      return (data, response)
    case .error(let code):
      throw URLError(code)
    }
  }
}

private actor RecordingUpdateFetcher: AppUpdateFetching {
  enum ResponseKind: Sendable {
    case status(Int, Data, headers: [String: String]? = nil)
    case error(URLError.Code)
  }

  private var queue: [ResponseKind]
  private var requests: [URLRequest] = []

  init(responses: [ResponseKind]) {
    self.queue = responses
  }

  func fetchData(from request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    let next = queue.isEmpty ? ResponseKind.status(500, Data()) : queue.removeFirst()
    let url = request.url ?? AppUpdateService.latestReleaseAPIURL
    switch next {
    case .status(let code, let data, let headers):
      let response = HTTPURLResponse(
        url: url,
        statusCode: code,
        httpVersion: "HTTP/1.1",
        headerFields: headers
      )!
      return (data, response)
    case .error(let code):
      throw URLError(code)
    }
  }

  func capturedRequests() -> [URLRequest] {
    requests
  }
}

private final class InMemoryUpdateSecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  func set(_ data: Data, for key: String) throws {
    lock.withLock { values[key] = data }
  }

  func data(for key: String) throws -> Data? {
    lock.withLock { values[key] }
  }

  func removeValue(for key: String) throws {
    _ = lock.withLock { values.removeValue(forKey: key) }
  }

  func string(for key: String) -> String? {
    lock.withLock {
      values[key].flatMap { String(data: $0, encoding: .utf8) }
    }
  }
}
