import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct MacPhase2DesktopWorkflowTests {
  @Test
  func 导出参数包含noCache且在AppPreferences中持久同步() throws {
    let suiteName = "org.substore.mac.phase2.export.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let preferences = AppPreferences(defaults: defaults)
    #expect(!preferences.exportNoCache)
    #expect(!preferences.subscriptionDownloadOptions.noCache)

    preferences.exportNoCache = true
    preferences.exportIncludeUnsupportedProxy = true
    preferences.exportPrettyYaml = true
    preferences.exportNoFlow = true

    let reloaded = AppPreferences(defaults: defaults)
    #expect(reloaded.exportNoCache)
    #expect(
      reloaded.subscriptionDownloadOptions
        == SubscriptionDownloadOptions(
          includeUnsupportedProxy: true,
          prettyYaml: true,
          noFlow: true,
          noCache: true
        )
    )

    let baseURL = try #require(URL(string: "https://sub.example.com/magic"))
    let url = try #require(
      SubscriptionDownloadURLBuilder.downloadURL(
        baseURL: baseURL,
        kind: .subscription,
        name: "桌面订阅",
        target: .surgeMac,
        options: reloaded.subscriptionDownloadOptions
      )
    )
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(
      components.queryItems == [
        URLQueryItem(name: "target", value: "SurgeMac"),
        URLQueryItem(name: "includeUnsupportedProxy", value: "1"),
        URLQueryItem(name: "prettyYaml", value: "1"),
        URLQueryItem(name: "noFlow", value: "1"),
        URLQueryItem(name: "noCache", value: "1"),
      ]
    )
  }

  @Test
  func 导航协调器支持CmdShiftB后端管理命令与8分区切换及独立设置窗口请求() {
    let coordinator = NavigationCoordinator()

    for section in AppSection.sidebarSections {
      coordinator.select(section)
      #expect(coordinator.selectedSection == section)
      #expect(coordinator.isActive(section: section))
    }

    coordinator.send(.manageBackends)
    #expect(coordinator.command?.kind == .manageBackends)
    if let commandID = coordinator.command?.id {
      coordinator.consumeCommand(commandID)
    }
    #expect(coordinator.command == nil)

    let beforeCount = coordinator.settingsRequestCount
    coordinator.openSettings()
    #expect(coordinator.settingsRequestCount == beforeCount + 1)
  }

  @Test
  func 切换后端上下文时AppTabStores彻底隔离并清空旧后端订阅与流量缓存() async throws {
    let client = Phase2StubAPIClient()
    let tabStores = AppTabStores()

    let profileA = BackendProfile(
      id: UUID(),
      name: "后端 A",
      baseURL: try #require(URL(string: "https://a.example.com")),
      createdAt: .now
    )
    let profileB = BackendProfile(
      id: UUID(),
      name: "后端 B",
      baseURL: try #require(URL(string: "https://b.example.com")),
      createdAt: .now
    )

    tabStores.bindContext("ctx-A", client: client, profile: profileA)
    await tabStores.subscriptions.load(force: true)
    #expect(tabStores.subscriptions.subscriptions.count == 1)
    #expect(tabStores.subscriptions.subscriptions.first?.name == "sub-a")

    tabStores.bindContext("ctx-B", client: client, profile: profileB)
    #expect(tabStores.subscriptions.subscriptions.isEmpty)
    #expect(tabStores.subscriptions.loadState == .idle)

    await tabStores.subscriptions.loadIfNeeded()
    #expect(tabStores.subscriptions.subscriptions.count == 1)
    #expect(tabStores.subscriptions.subscriptions.first?.name == "sub-b")
  }

  @Test
  func 后端详细探测返回往返延迟与运行环境版本() async throws {
    let client = Phase2StubAPIClient()
    let suiteName = "org.substore.mac.phase2.probe.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: InMemorySecureStore()
    )
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )
    let profile = BackendProfile(
      id: UUID(),
      name: "测试节点",
      baseURL: try #require(URL(string: "https://a.example.com")),
      createdAt: .now
    )

    let report = await appState.testBackendDetailed(profile)
    #expect(report.latencyMilliseconds >= 1)
    guard case .succeeded(let environment) = report.result else {
      Issue.record("预期探测成功")
      return
    }
    #expect(environment.backend == "Node")
    #expect(environment.version == "2.34.6")
    #expect(environment.supportsArchive)
    #expect(environment.supportsShare)
  }

  @Test
  func 桌面节点对比表格模型准确解析改名状态搜索过滤特性微标与协议分布() {
    let original: JSONValue = .array([
      .object([
        "id": .string("1"),
        "name": .string("HK 01"),
        "type": .string("vless"),
        "server": .string("hk1.example.com"),
        "port": .number(443),
        "udp": .bool(true),
        "tfo": .bool(true),
      ]),
      .object([
        "id": .string("2"),
        "name": .string("JP 01"),
        "type": .string("ss"),
        "server": .string("jp1.example.com"),
        "port": .number(8388),
        "aead": .bool(true),
      ]),
      .object([
        "id": .string("3"),
        "name": .string("Expired Notice"),
        "type": .string("trojan"),
        "server": .string("notice.example.com"),
        "port": .number(443),
      ]),
    ])

    let processed: JSONValue = .array([
      .object([
        "id": .string("1"),
        "name": .string("🇭🇰 香港 01 [VLESS]"),
        "type": .string("vless"),
        "server": .string("hk1.example.com"),
        "port": .number(443),
        "udp": .bool(true),
        "tfo": .bool(true),
      ]),
      .object([
        "id": .string("2"),
        "name": .string("JP 01"),
        "type": .string("ss"),
        "server": .string("jp1.example.com"),
        "port": .number(8388),
        "aead": .bool(true),
      ]),
    ])

    let comparison = PreviewNodeComparison(
      result: SubscriptionPreviewResult(original: original, processed: processed)
    )

    let retained = PreviewNodeTableRow.retainedRows(from: comparison, searchText: "")
    #expect(retained.count == 2)
    #expect(retained[0].order == 1)
    #expect(retained[0].isRenamed)
    #expect(retained[0].originalName == "HK 01")
    #expect(retained[0].capabilities == ["UDP", "TFO"])
    #expect(!retained[1].isRenamed)
    #expect(retained[1].capabilities == ["AEAD"])

    // 搜索原始名称也能命中对应处理后节点
    let matchedByOriginal = PreviewNodeTableRow.retainedRows(from: comparison, searchText: "HK 01")
    #expect(matchedByOriginal.count == 1)
    #expect(matchedByOriginal[0].displayName == "🇭🇰 香港 01 [VLESS]")

    let filtered = PreviewNodeTableRow.filteredRows(from: comparison, searchText: "")
    #expect(filtered.count == 1)
    #expect(filtered[0].displayName == "Expired Notice")
    #expect(filtered[0].protocolType == "TROJAN")

    let distribution = PreviewNodeTableRow.protocolDistribution(
      from: comparison.pairs.map(\.processed)
    )
    #expect(distribution.count == 2)
    #expect(Set(distribution.map(\.protocolName)) == Set(["VLESS", "SS"]))
  }
}

// MARK: - 测试替身

private actor Phase2StubAPIClient: APIClient {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!

    if endpoint.pathSegments == ["api", "utils", "env"] {
      let json = """
        {
          "status": "success",
          "data": {
            "backend": "Node",
            "version": "2.34.6",
            "feature": { "archive": true, "share": true }
          }
        }
        """
      return try endpoint.decode(Data(json.utf8), response)
    }

    if endpoint.pathSegments == ["api", "subs"] {
      let subName = baseURL.host == "a.example.com" ? "sub-a" : "sub-b"
      let json = """
        {
          "status": "success",
          "data": [
            {
              "name": "\(subName)",
              "source": "local",
              "process": []
            }
          ]
        }
        """
      return try endpoint.decode(Data(json.utf8), response)
    }

    if endpoint.pathSegments == ["api", "collections"] {
      let json = #"{"status":"success","data":[]}"#
      return try endpoint.decode(Data(json.utf8), response)
    }

    let empty = #"{"status":"success","data":null}"#
    return try endpoint.decode(Data(empty.utf8), response)
  }
}

private final class InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private var storage: [String: Data] = [:]

  func data(for key: String) throws -> Data? {
    storage[key]
  }

  func set(_ data: Data, for key: String) throws {
    storage[key] = data
  }

  func removeValue(for key: String) throws {
    storage.removeValue(forKey: key)
  }
}
