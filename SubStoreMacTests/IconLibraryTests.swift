import Foundation
import Testing

@testable import SubStoreMac

struct IconLibraryTests {
  @Test
  func 图标集合会解析名称说明和图标链接() throws {
    let service = IconCollectionService()
    let sourceURL = try #require(URL(string: "https://example.com/icons.json"))
    let collection = try service.decode(
      Data(
        """
        {
          "name": "演示仓库",
          "description": "用于测试",
          "icons": [
            {"name": "火箭", "url": "https://example.com/rocket.png"},
            {"url": "https://example.com/cloud.svg"}
          ]
        }
        """.utf8
      ),
      sourceURL: sourceURL
    )

    #expect(collection.name == "演示仓库")
    #expect(collection.description == "用于测试")
    #expect(collection.icons.map(\.name) == ["火箭", "cloud"])
    #expect(collection.icons.last?.url == "https://example.com/cloud.svg")
  }

  @Test
  func 非法图标集合会返回明确错误() throws {
    let service = IconCollectionService()
    let sourceURL = try #require(URL(string: "https://example.com/icons.json"))

    #expect(throws: IconLibraryError.invalidCollection) {
      try service.decode(Data(#"{"name":"缺少图标"}"#.utf8), sourceURL: sourceURL)
    }
    #expect(throws: IconLibraryError.invalidCollection) {
      try service.decode(
        Data(#"{"icons":[{"name":"缺少链接"}]}"#.utf8),
        sourceURL: sourceURL
      )
    }
  }

  @Test
  func github代理只改写匹配且尚未代理的地址() {
    let rewriter = GitHubProxyURLRewriter(
      proxyBase: "https://proxy.example.com/",
      pattern: #"^https?://.+\.(githubusercontent|github)\.com($|/)"#
    )

    #expect(
      rewriter.rewrite("https://raw.githubusercontent.com/demo/icons.json")
        == "https://proxy.example.com/https://raw.githubusercontent.com/demo/icons.json"
    )
    #expect(
      rewriter.rewrite(
        "https://proxy.example.com/https://raw.githubusercontent.com/demo/icons.json"
      ) == "https://proxy.example.com/https://raw.githubusercontent.com/demo/icons.json"
    )
    #expect(
      rewriter.rewrite("https://example.com/icons.json")
        == "https://example.com/icons.json"
    )
  }

  @Test
  @MainActor
  func 图标仓库加载后支持本地搜索() async throws {
    let suiteName = "IconLibrarySearchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let collection = IconLibraryCollection(
      name: "测试图标仓库",
      description: "",
      icons: [
        IconLibraryItem(name: "火箭", url: "https://example.com/rocket.png", systemImage: nil),
        IconLibraryItem(name: "云服务", url: "https://example.com/cloud.png", systemImage: nil),
      ]
    )
    let store = IconLibraryStore(
      defaults: defaults,
      loader: StubIconCollectionLoader(collection: collection)
    )
    store.configure(client: URLSessionAPIClient(), baseURL: nil)

    await store.loadInitial()
    #expect(store.loadState == .loaded)
    #expect(store.collection?.icons.count == 2)

    store.searchText = "火箭"
    #expect(store.filteredIcons.map(\.name) == ["火箭"])
  }

  @Test
  @MainActor
  func 自定义仓库成功后会加入本机集合() async throws {
    let suiteName = "IconLibraryTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let collection = IconLibraryCollection(
      name: "自定义仓库",
      description: "",
      icons: [
        IconLibraryItem(
          name: "自定义",
          url: "https://example.com/custom.png",
          systemImage: nil
        )
      ]
    )
    let store = IconLibraryStore(
      defaults: defaults,
      loader: StubIconCollectionLoader(collection: collection)
    )
    store.configure(client: URLSessionAPIClient(), baseURL: nil)
    store.customCollectionURL = "https://example.com/custom.json"

    await store.loadCustomCollection()

    #expect(store.loadState == .loaded)
    #expect(store.selectedCollectionURL == "https://example.com/custom.json")
    #expect(store.options.first?.name == "自定义仓库")
  }
}

private struct StubIconCollectionLoader: IconCollectionLoading {
  let collection: IconLibraryCollection

  func load(from url: URL, timeout: TimeInterval) async throws -> IconLibraryCollection {
    collection
  }
}
