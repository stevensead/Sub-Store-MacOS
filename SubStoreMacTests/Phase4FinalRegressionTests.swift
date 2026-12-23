import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct Phase4FinalRegressionTests {
  // MARK: - 1. Mihomo 5 来源切换按类型暂存 sourceName（对齐 v2.34.6 fdea554）

  @Test
  func mihomo切换五种来源类型时会按类型暂存并恢复已选来源名称() {
    var draft = FileDraft(kind: .mihomo)
    draft.sourceType = .collection
    draft.sourceName = "主力组合"

    // 切到单条订阅，原有组合名被暂存
    draft.selectMihomoSourceType(.subscription)
    #expect(draft.sourceType == .subscription)
    #expect(draft.sourceName.isEmpty)

    // 选择单条订阅名称
    draft.sourceName = "Primary-Sub-A"

    // 切到远程、本地、无，再切回组合与单条，均完整恢复
    draft.selectMihomoSourceType(.remote)
    #expect(draft.sourceName.isEmpty)
    draft.selectMihomoSourceType(.local)
    #expect(draft.sourceName.isEmpty)
    draft.selectMihomoSourceType(.none)
    #expect(draft.sourceName.isEmpty)

    draft.selectMihomoSourceType(.collection)
    #expect(draft.sourceName == "主力组合")

    draft.selectMihomoSourceType(.subscription)
    #expect(draft.sourceName == "Primary-Sub-A")
  }

  @Test
  func mihomo从已有定义加载后切走再切回原来源不会误判为脏状态() {
    let existing = FileDefinition(
      name: "clash.yaml",
      type: FileKind.mihomo.rawValue,
      source: "local",
      sourceType: FileSourceType.collection.rawValue,
      sourceName: "日常使用",
      mode: "config"
    )
    let baseline = FileDraft(file: existing)
    var editing = baseline

    editing.selectMihomoSourceType(.subscription)
    editing.sourceName = "临时订阅"
    editing.selectMihomoSourceType(.remote)
    editing.selectMihomoSourceType(.collection)

    #expect(editing.sourceName == "日常使用")
    #expect(editing == baseline)
  }

  // MARK: - 2. 文件克隆重名递增编号与端到端克隆

  @Test
  func 文件克隆名称自动保留扩展名并递增编号() {
    let existing: Set<String> = [
      "clash.conf",
      L10n.tr("%@ 副本%@", "clash", ".conf"),
      L10n.tr("%@ 副本 %lld%@", "clash", 2, ".conf"),
      "rules",
      L10n.tr("%@ 副本%@", "rules", ""),
    ]
    #expect(
      FilesStore.uniqueCloneName(for: "clash.conf", existingNames: existing)
        == L10n.tr("%@ 副本 %lld%@", "clash", 3, ".conf")
    )
    #expect(
      FilesStore.uniqueCloneName(for: "surge.conf", existingNames: existing)
        == L10n.tr("%@ 副本%@", "surge", ".conf")
    )
    #expect(
      FilesStore.uniqueCloneName(for: "rules", existingNames: existing)
        == L10n.tr("%@ 副本 %lld%@", "rules", 2, "")
    )
    #expect(
      FilesStore.uniqueCloneName(for: ".hidden", existingNames: existing)
        == L10n.tr("%@ 副本%@", ".hidden", "")
    )
  }

  @Test
  func filesStore克隆文件自动防重名并保留类型与源码内容() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = FilesStore()
    store.configure(client: Phase4InMemoryAPIClient(), baseURL: baseURL)
    await store.load(force: true)

    let target = try #require(store.files.first { $0.name == "clash_temp.conf" })
    let clone1 = try #require(await store.cloneFile(target))
    let clone2 = try #require(await store.cloneFile(target))

    #expect(clone1.name == L10n.tr("%@ 副本%@", "clash_temp", ".conf"))
    #expect(clone2.name == L10n.tr("%@ 副本 %lld%@", "clash_temp", 2, ".conf"))
    #expect(clone1.normalizedType == .mihomo)
    #expect(clone1.content == target.content)
  }

  // MARK: - 3. 归档快照详情解析与恢复联动 ResourceSyncBus

  @Test
  func 归档快照详情拉取与JSON格式化输出有效() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = ArchivesStore()
    store.configure(client: Phase4InMemoryAPIClient(), baseURL: baseURL)
    await store.load(force: true)

    let entry = try #require(store.entries.first { $0.id == "archive-sub" })
    let detail = try await store.detail(for: entry)
    let jsonText = ArchivesStore.formattedSnapshotJSON(for: detail)

    #expect(jsonText.contains("\"name\""))
    #expect(jsonText.contains("旧订阅"))
    #expect(jsonText.contains("\n"))
  }

  @Test
  func 归档恢复后精确触发ResourceSyncBus对应资源通道刷新() {
    let bus = ResourceSyncBus()

    ArchivesStore.notifySyncBus(bus, for: .subscription)
    #expect(bus.subscriptionsRevision == 1)
    #expect(bus.filesRevision == 0)

    ArchivesStore.notifySyncBus(bus, for: .collection)
    #expect(bus.subscriptionsRevision == 2)

    ArchivesStore.notifySyncBus(bus, for: .file)
    #expect(bus.filesRevision == 1)

    ArchivesStore.notifySyncBus(bus, for: .artifact)
    #expect(bus.artifactsRevision == 1)

    ArchivesStore.notifySyncBus(bus, for: .share)
    #expect(bus.sharesRevision == 1)

    ArchivesStore.notifySyncBus(bus, for: .unknown("custom"))
    #expect(bus.subscriptionsRevision == 3)
    #expect(bus.filesRevision == 2)
    #expect(bus.artifactsRevision == 2)
    #expect(bus.sharesRevision == 2)
  }

  // MARK: - 4. 分享 shareBaseUrl 14 客户端目标拼接

  @Test
  func 分享链接优先拼接shareBaseURL并准确覆盖全部14客户端目标与参数() throws {
    let store = SharesStore()
    let backendURL = try #require(URL(string: "https://backend.internal/secret"))
    let shareBaseURL = try #require(URL(string: "https://share.example.com/public"))
    store.configure(
      client: URLSessionAPIClient(),
      baseURL: backendURL,
      shareBaseURL: shareBaseURL
    )

    let subShare = ShareRecord(
      type: .subscription,
      name: "主力订阅",
      token: "TOK-14"
    )
    let options = SubscriptionDownloadOptions(
      includeUnsupportedProxy: true,
      prettyYaml: true,
      noFlow: true
    )

    #expect(ExportTarget.allCases.count == 14)

    for target in ExportTarget.allCases {
      let url = try #require(store.exportURL(for: subShare, target: target, options: options))
      let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
      let queryMap = Dictionary(
        uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
      )

      #expect(url.host == "share.example.com")
      #expect(components.path.contains("/public/share/sub/"))
      #expect(queryMap["token"] == "TOK-14")
      #expect(queryMap["includeUnsupportedProxy"] == "1")
      #expect(queryMap["prettyYaml"] == "1")
      #expect(queryMap["noFlow"] == "1")
      if let expectedTarget = target.targetQueryValue {
        #expect(queryMap["target"] == expectedTarget)
      } else {
        #expect(queryMap["target"] == nil)
      }
    }

    // 文件分享仅保留 token，不附加客户端 target 参数
    let fileShare = ShareRecord(type: .file, name: "clash.yaml", token: "FILE-TOK")
    let fileURL = try #require(
      store.exportURL(for: fileShare, target: .clashMeta, options: options)
    )
    let fileComponents = try #require(URLComponents(url: fileURL, resolvingAgainstBaseURL: false))
    let fileQuery = Dictionary(
      uniqueKeysWithValues: (fileComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") }
    )
    #expect(fileURL.host == "share.example.com")
    #expect(fileQuery == ["token": "FILE-TOK"])
  }
}

private actor Phase4InMemoryAPIClient: APIClient {
  private var files: [FileDefinition] = [
    FileDefinition(
      name: "clash_temp.conf",
      type: FileKind.mihomo.rawValue,
      source: "local",
      content: "proxies: []",
      process: [],
      tag: ["Profile"],
      editorLanguage: EditorLanguage.yaml.rawValue,
      sourceType: FileSourceType.collection.rawValue,
      sourceName: "日常使用",
      mode: "config"
    )
  ]

  private let archiveEntry = ArchiveEntry(
    id: "archive-sub",
    archivedAt: 1_710_000_000_000,
    itemType: .subscription,
    shareType: nil,
    name: "旧订阅",
    displayName: "旧订阅",
    remark: "等待恢复",
    tag: ["Profile"],
    snapshot: .object([
      "name": .string("旧订阅"),
      "displayName": .string("旧订阅"),
      "source": .string("remote"),
    ])
  )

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
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    switch (endpoint.method, endpoint.pathSegments) {
    case (.get, ["api", "files"]):
      let data = try encoder.encode(Phase4Envelope(status: "success", data: files))
      return try endpoint.decode(data, response)
    case (.get, let segments)
    where segments.count == 3 && segments[0] == "api" && segments[1] == "wholeFile":
      let name = segments[2]
      let matched = files.first { $0.name == name } ?? files[0]
      let data = try encoder.encode(Phase4Envelope(status: "success", data: matched))
      return try endpoint.decode(data, response)
    case (.post, ["api", "files"]):
      let created = try decoder.decode(FileDefinition.self, from: endpoint.body ?? Data())
      files.append(created)
      let data = try encoder.encode(Phase4Envelope(status: "success", data: created))
      return try endpoint.decode(data, response)
    case (.get, ["api", "archives"]):
      let data = try encoder.encode(Phase4Envelope(status: "success", data: [archiveEntry]))
      return try endpoint.decode(data, response)
    case (.get, ["api", "archives", "archive-sub"]):
      let data = try encoder.encode(Phase4Envelope(status: "success", data: archiveEntry))
      return try endpoint.decode(data, response)
    default:
      return try endpoint.decode(Data(#"{"status":"success","data":[]}"#.utf8), response)
    }
  }
}

private struct Phase4Envelope<T: Encodable>: Encodable {
  let status: String
  let data: T
}
