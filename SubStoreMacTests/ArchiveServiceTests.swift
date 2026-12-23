import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct ArchiveServiceTests {
  @Test
  func 归档毫秒时间戳和未知类型可稳定解码() throws {
    let entry = try JSONDecoder().decode(
      ArchiveEntry.self,
      from: Data(
        """
        {
          "id":"A",
          "archivedAt":1710000000000,
          "itemType":"future",
          "name":"旧资源",
          "snapshot":{}
        }
        """.utf8
      )
    )

    #expect(entry.archivedDate == Date(timeIntervalSince1970: 1_710_000_000))
    #expect(entry.itemType == .unknown("future"))
    #expect(entry.displayTitle == "旧资源")
  }

  @Test
  func 归档列表详情恢复删除与排序路径完整() async throws {
    let entry =
      #"{"id":"A","archivedAt":1710000000000,"itemType":"sub","name":"旧资源","snapshot":{}}"#
    let client = ArchiveContractClient(
      responses: [
        #"{"status":"success","data":[]}"#,
        #"{"status":"success","data":\#(entry)}"#,
        #"{"status":"success","data":{"name":"旧资源"}}"#,
        #"{"status":"success","data":\#(entry)}"#,
        #"{"status":"success","data":[]}"#,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    let service = ArchiveService(client: client)

    _ = try await service.list(baseURL: baseURL)
    _ = try await service.detail(id: "A", baseURL: baseURL)
    _ = try await service.restore(id: "A", baseURL: baseURL)
    _ = try await service.delete(id: "A", baseURL: baseURL)
    _ = try await service.sort(ids: ["A"], baseURL: baseURL)

    #expect(
      await client.paths()
        == [
          ["api", "archives"],
          ["api", "archives", "A"],
          ["api", "archives", "A", "restore"],
          ["api", "archives", "A"],
          ["api", "sort", "archives"],
        ]
    )
    #expect(await client.methods() == [.get, .get, .post, .delete, .post])
  }

  @Test @MainActor
  func 同名冲突恢复失败时归档条目保留() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = ArchivesStore()
    store.configure(
      client: ArchiveRestoreConflictClient(),
      baseURL: baseURL
    )
    await store.load(force: true)
    let entry = try #require(store.entries.first)

    let restored = await store.restore(entry)

    #expect(!restored)
    #expect(store.entries == [entry])
    guard case .failed(let message) = store.writeState else {
      Issue.record("恢复冲突后应进入失败状态")
      return
    }
    #expect(message == L10n.tr("恢复失败，归档条目已保留：%@", "同名资源已存在"))
  }
}

private actor ArchiveContractClient: APIClient {
  private var responseData: [Data]
  private var recordedPaths: [[String]] = []
  private var recordedMethods: [HTTPMethod] = []

  init(responses: [String]) {
    responseData = responses.map { Data($0.utf8) }
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    recordedPaths.append(endpoint.pathSegments)
    recordedMethods.append(endpoint.method)
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(responseData.removeFirst(), response)
  }

  func paths() -> [[String]] { recordedPaths }
  func methods() -> [HTTPMethod] { recordedMethods }
}

private actor ArchiveRestoreConflictClient: APIClient {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    if endpoint.pathSegments == ["api", "archives", "A", "restore"] {
      throw NetworkError.business(
        APIErrorBody(
          code: "DUPLICATE_NAME",
          type: nil,
          message: "同名资源已存在",
          details: nil
        )
      )
    }
    let json =
      """
      {
        "status":"success",
        "data":[{
          "id":"A",
          "archivedAt":1710000000000,
          "itemType":"sub",
          "name":"旧资源",
          "snapshot":{}
        }]
      }
      """
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(json.utf8), response)
  }
}
