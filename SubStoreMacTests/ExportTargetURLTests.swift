import Foundation
import Testing

@testable import SubStoreMac

struct ExportTargetURLTests {
  @Test
  func 全部14个客户端目标顺序与target查询参数准确() throws {
    #expect(ExportTarget.allCases.count == 14)

    let expected: [(ExportTarget, String, String?)] = [
      (.universal, L10n.tr("通用"), nil),
      (.stash, "Stash", "Stash"),
      (.clashMeta, "mihomo", "ClashMeta"),
      (.egern, "Egern", "Egern"),
      (.surfboard, "Surfboard", "Surfboard"),
      (.surge, "Surge", "Surge"),
      (.surgeMac, "Surge Mac", "SurgeMac"),
      (.loon, "Loon", "Loon"),
      (.shadowrocket, "Shadowrocket", "Shadowrocket"),
      (.qx, "Quantumult X", "QX"),
      (.singBox, "sing-box", "sing-box"),
      (.v2ray, "V2Ray", "V2Ray"),
      (.uri, "URI", "URI"),
      (.json, "JSON", "JSON"),
    ]

    let baseURL = try #require(URL(string: "https://sub.example.com/magic"))

    for (index, item) in expected.enumerated() {
      let target = ExportTarget.allCases[index]
      #expect(target == item.0)
      #expect(target.displayName == item.1)
      #expect(target.targetQueryValue == item.2)

      let url = try #require(
        SubscriptionDownloadURLBuilder.downloadURL(
          baseURL: baseURL,
          kind: .subscription,
          name: "MySub",
          target: target
        )
      )
      let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
      let targetQuery = components.queryItems?.first { $0.name == "target" }?.value
      #expect(targetQuery == item.2)
    }
  }

  @Test
  func 单条与组合订阅路径编码处理中文与特殊字符且支持3项参数组合() throws {
    let baseURL = try #require(URL(string: "https://sub.example.com/prefix/"))
    let options = SubscriptionDownloadOptions(
      includeUnsupportedProxy: true,
      prettyYaml: true,
      noFlow: true
    )

    let subURL = try #require(
      SubscriptionDownloadURLBuilder.downloadURL(
        baseURL: baseURL,
        kind: .subscription,
        name: "香港 节点+测试&100%#1",
        target: .clashMeta,
        options: options
      )
    )
    #expect(
      subURL.absoluteString
        == "https://sub.example.com/prefix/download/%E9%A6%99%E6%B8%AF%20%E8%8A%82%E7%82%B9%2B%E6%B5%8B%E8%AF%95%26100%25%231?target=ClashMeta&includeUnsupportedProxy=1&prettyYaml=1&noFlow=1"
    )

    let colURL = try #require(
      SubscriptionDownloadURLBuilder.downloadURL(
        baseURL: baseURL,
        kind: .collection,
        name: "日常 组合",
        target: .universal,
        options: SubscriptionDownloadOptions(prettyYaml: true)
      )
    )
    #expect(
      colURL.absoluteString
        == "https://sub.example.com/prefix/download/collection/%E6%97%A5%E5%B8%B8%20%E7%BB%84%E5%90%88?prettyYaml=1"
    )
  }

  @Test
  func 主流客户端URLScheme构造准确且不支持目标返回nil() throws {
    let downloadURL = try #require(
      URL(string: "https://sub.example.com/download/Demo?target=Stash&prettyYaml=1")
    )

    let stash = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .stash,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(stash.absoluteString.hasPrefix("stash://install-config?url="))
    #expect(stash.absoluteString.contains("%26prettyYaml%3D1"))

    let mihomo = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .clashMeta,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(mihomo.absoluteString.hasPrefix("clash://install-config?url="))

    let egern = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .egern,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(egern.absoluteString.hasPrefix("egern:/profiles/new?name="))
    #expect(egern.absoluteString.contains("&url="))

    let surge = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .surge,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(surge.absoluteString.hasPrefix("surge:///install-config?url="))

    let loon = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .loon,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(loon.absoluteString.hasPrefix("loon://import?nodelist="))

    let shadowrocket = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .shadowrocket,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    let expectedBase64 = Data(downloadURL.absoluteString.utf8).base64EncodedString()
    #expect(shadowrocket.absoluteString == "sub://\(expectedBase64)")

    let qx = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .qx,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(qx.absoluteString.hasPrefix("quantumult-x:///add-resource?remote-resource="))

    let singBox = try #require(
      SubscriptionDownloadURLBuilder.importAppURL(
        for: .singBox,
        downloadURL: downloadURL,
        displayName: "测试订阅"
      )
    )
    #expect(singBox.absoluteString.hasPrefix("sing-box://import-remote-profile?url="))

    for unsupported: ExportTarget in [.universal, .surfboard, .surgeMac, .v2ray, .uri, .json] {
      #expect(
        SubscriptionDownloadURLBuilder.importAppURL(
          for: unsupported,
          downloadURL: downloadURL,
          displayName: "测试订阅"
        ) == nil
      )
    }
  }

  @Test
  func 下载服务正确携带target与选项查询参数() async throws {
    let client = RecordingDownloadAPIClient()
    let baseURL = try #require(URL(string: "https://sub.example.com"))
    let options = SubscriptionDownloadOptions(
      includeUnsupportedProxy: true,
      prettyYaml: false,
      noFlow: true
    )

    _ = try await SubscriptionService(client: client).download(
      name: "机场 A",
      target: .singBox,
      options: options,
      baseURL: baseURL
    )
    _ = try await CollectionService(client: client).download(
      name: "组合 A",
      target: .qx,
      options: SubscriptionDownloadOptions(prettyYaml: true),
      baseURL: baseURL
    )

    let paths = await client.recordedPaths()
    let queries = await client.recordedQueries()
    #expect(paths == [["download", "机场 A"], ["download", "collection", "组合 A"]])
    #expect(
      queries[0] == [
        URLQueryItem(name: "target", value: "sing-box"),
        URLQueryItem(name: "includeUnsupportedProxy", value: "1"),
        URLQueryItem(name: "noFlow", value: "1"),
      ]
    )
    #expect(
      queries[1] == [
        URLQueryItem(name: "target", value: "QX"),
        URLQueryItem(name: "prettyYaml", value: "1"),
      ]
    )
  }
}

private actor RecordingDownloadAPIClient: APIClient {
  private var paths: [[String]] = []
  private var queries: [[URLQueryItem]] = []

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    paths.append(endpoint.pathSegments)
    queries.append(endpoint.queryItems)
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data("proxies: []".utf8), response)
  }

  func recordedPaths() -> [[String]] { paths }
  func recordedQueries() -> [[URLQueryItem]] { queries }
}
