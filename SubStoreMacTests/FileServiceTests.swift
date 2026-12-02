import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct FileServiceTests {
  @Test
  func 摘要列表与完整文件使用不同接口() async throws {
    let client = FileContractClient(
      responses: [
        #"{"status":"success","data":[{"name":"a.yaml","type":"file","source":"local","process":[]}]}"#,
        #"{"status":"success","data":{"name":"a.yaml","type":"file","source":"local","content":"proxies: []","process":[]}}"#,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com/prefix"))
    let service = FileService(client: client)

    let summaries = try await service.summaries(baseURL: baseURL)
    #expect(summaries.first?.content == nil)
    let detail = try await service.detail(name: "a/b 文件", baseURL: baseURL)

    #expect(detail.content == "proxies: []")
    #expect(
      await client.paths()
        == [["api", "files"], ["api", "wholeFile", "a/b 文件"]]
    )
  }

  @Test
  func 编辑请求携带完整正文且不使用摘要对象() async throws {
    let client = FileContractClient(
      responses: [
        #"{"status":"success","data":{"name":"a.js","type":"file","source":"local","content":"const a = 1","process":[]}}"#
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    var draft = FileDraft(kind: .regular)
    draft.originalName = "a.js"
    draft.name = "a.js"
    draft.content = "const a = 1"
    draft.editorLanguage = .javascript

    let result = try await FileService(client: client).update(draft, baseURL: baseURL)
    let optionalBody = try #require(await client.bodies().first)
    let body = try #require(optionalBody)
    let object = try #require(
      JSONSerialization.jsonObject(with: body) as? [String: Any]
    )

    #expect(result.content == "const a = 1")
    #expect(object["content"] as? String == "const a = 1")
    #expect(object["editorLanguage"] as? String == "javascript")
    #expect(await client.paths() == [["api", "file", "a.js"]])
  }

  @Test
  func mihomo旧类型归一化并编码来源字段() throws {
    let legacy = try JSONDecoder().decode(
      FileDefinition.self,
      from: Data(
        """
        {
          "name":"clash.yaml",
          "type":"mihomoProfile",
          "sourceType":"collection",
          "sourceName":"日常使用",
          "process":[]
        }
        """.utf8
      )
    )
    #expect(legacy.normalizedType == .mihomo)

    var draft = FileDraft(file: legacy)
    draft.includeUnsupportedProxy = true
    let data = try JSONEncoder().encode(FileWriteRequest(draft: draft))
    let object = try #require(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )

    #expect(object["type"] as? String == "mihomoConfig")
    #expect(object["sourceType"] as? String == "collection")
    #expect(object["sourceName"] as? String == "日常使用")
    #expect(object["includeUnsupportedProxy"] as? Bool == true)
  }

  @Test
  func 普通文件会移除Mihomo专用处理器() throws {
    var draft = FileDraft(kind: .regular)
    draft.name = "rules.txt"
    let script = try #require(ProcessDefinition.definition(for: "Script Operator"))
    let addProxies = try #require(
      ProcessDefinition.definition(for: "Add Proxies From Subscription Operator")
    )
    draft.processes = [
      script.makeProcess(),
      addProxies.makeProcess(),
    ]

    let data = try JSONEncoder().encode(FileWriteRequest(draft: draft))
    let object = try #require(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    let processes = try #require(object["process"] as? [[String: Any]])
    let types = processes.compactMap { $0["type"] as? String }

    #expect(types.contains("Script Operator"))
    #expect(!types.contains("Add Proxies From Subscription Operator"))
    #expect(!types.contains("Quick Setting Operator"))
    #expect(object["sourceType"] == nil)
    #expect(object["produceType"] == nil)
  }

  @Test
  func 普通文件与Mihomo文件编码均不包含QuickSettingOperator() throws {
    let quickSetting = SubscriptionProcess(type: "Quick Setting Operator")
    let script = try #require(ProcessDefinition.definition(for: "Script Operator")).makeProcess()

    // 1. 普通文件（即使草稿误含 Quick Setting Operator 也会被过滤）
    var regularDraft = FileDraft(kind: .regular)
    regularDraft.name = "rules.yaml"
    regularDraft.content = "payload:\n  - DOMAIN,example.com"
    regularDraft.processes = [quickSetting, script]

    let regularData = try JSONEncoder().encode(FileWriteRequest(draft: regularDraft))
    let regularObject = try #require(
      JSONSerialization.jsonObject(with: regularData) as? [String: Any]
    )
    let regularProcesses = try #require(regularObject["process"] as? [[String: Any]])
    let regularTypes = regularProcesses.compactMap { $0["type"] as? String }
    #expect(regularTypes == ["Script Operator"])
    #expect(!regularTypes.contains("Quick Setting Operator"))
    #expect(regularObject["sourceType"] == nil)
    #expect(regularObject["produceType"] == nil)

    // 2. 空操作链普通文件编码为空数组
    var emptyRegularDraft = FileDraft(kind: .regular)
    emptyRegularDraft.name = "empty.txt"
    let emptyData = try JSONEncoder().encode(FileWriteRequest(draft: emptyRegularDraft))
    let emptyObject = try #require(
      JSONSerialization.jsonObject(with: emptyData) as? [String: Any]
    )
    let emptyProcesses = try #require(emptyObject["process"] as? [[String: Any]])
    #expect(emptyProcesses.isEmpty)

    // 3. Mihomo 配置文件同样绝不发送 Quick Setting Operator
    var mihomoDraft = FileDraft(kind: .mihomo)
    mihomoDraft.name = "mihomo.yaml"
    mihomoDraft.sourceType = .collection
    mihomoDraft.sourceName = "日常"
    mihomoDraft.processes = [quickSetting, script]

    let mihomoData = try JSONEncoder().encode(FileWriteRequest(draft: mihomoDraft))
    let mihomoObject = try #require(
      JSONSerialization.jsonObject(with: mihomoData) as? [String: Any]
    )
    let mihomoProcesses = try #require(mihomoObject["process"] as? [[String: Any]])
    let mihomoTypes = mihomoProcesses.compactMap { $0["type"] as? String }
    #expect(mihomoTypes == ["Script Operator"])
    #expect(!mihomoTypes.contains("Quick Setting Operator"))
    #expect(mihomoObject["produceType"] == nil)
  }

  @Test
  func 文件预览保留原始与处理后文本() async throws {
    let client = FileContractClient(
      responses: [
        #"{"status":"success","data":{"original":"a: 1","processed":"a: 2"}}"#
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    var draft = FileDraft(kind: .mihomo)
    draft.name = "clash.yaml"
    draft.sourceType = .none

    let result = try await FileService(client: client).preview(draft, baseURL: baseURL)

    #expect(result.original == "a: 1")
    #expect(result.processed == "a: 2")
    #expect(await client.paths() == [["api", "preview", "file"]])
  }

  @Test
  func 处理结果与定义导出路径严格区分() async throws {
    let client = FileContractClient(
      responses: ["processed", #"{"name":"a.txt"}"#],
      envelopeResponses: false
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    let service = FileService(client: client)

    _ = try await service.processedContent(name: "a.txt", baseURL: baseURL)
    _ = try await service.exportDefinition(name: "a.txt", baseURL: baseURL)

    #expect(
      await client.paths()
        == [["api", "file", "a.txt"], ["api", "wholeFile", "a.txt"]]
    )
    #expect(
      await client.queries().last
        == [URLQueryItem(name: "raw", value: "1")]
    )
  }
}

private actor FileContractClient: APIClient {
  private var responseData: [Data]
  private var recordedPaths: [[String]] = []
  private var recordedQueries: [[URLQueryItem]] = []
  private var recordedBodies: [Data?] = []
  private let envelopeResponses: Bool

  init(responses: [String], envelopeResponses: Bool = true) {
    responseData = responses.map { Data($0.utf8) }
    self.envelopeResponses = envelopeResponses
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    recordedPaths.append(endpoint.pathSegments)
    recordedQueries.append(endpoint.queryItems)
    recordedBodies.append(endpoint.body)
    let data = responseData.removeFirst()
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: envelopeResponses ? nil : ["Content-Type": "text/plain"]
    )!
    return try endpoint.decode(data, response)
  }

  func paths() -> [[String]] { recordedPaths }
  func queries() -> [[URLQueryItem]] { recordedQueries }
  func bodies() -> [Data?] { recordedBodies }
}
