import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct LogServiceTests {
  @Test
  func 日志毫秒时间和未知级别可稳定解码() throws {
    let page = try JSONDecoder().decode(
      BackendLogPage.self,
      from: Data(
        """
        {
          "logs":[{
            "id":"A",
            "time":1710000000000,
            "level":"FUTURE",
            "message":"测试"
          }],
          "total":1,
          "maxCount":1000
        }
        """.utf8
      )
    )

    #expect(page.logs[0].date == Date(timeIntervalSince1970: 1_710_000_000))
    #expect(page.logs[0].level == .unknown("FUTURE"))
  }

  @Test
  func 日志搜索正则忽略大小写和清空契约完整() async throws {
    let client = LogContractClient(
      responses: [
        #"{"status":"success","data":{"logs":[],"total":0,"maxCount":1000}}"#,
        #"{"status":"success"}"#,
      ]
    )
    let baseURL = try #require(URL(string: "https://example.com"))
    let service = LogService(client: client)

    _ = try await service.list(
      limit: 50,
      keyword: "error.*",
      regex: true,
      ignoreCase: false,
      baseURL: baseURL
    )
    try await service.clear(baseURL: baseURL)

    #expect(await client.paths() == [["api", "logs"], ["api", "logs"]])
    #expect(await client.methods() == [.get, .delete])
    #expect(
      await client.queries()[0]
        == [
          URLQueryItem(name: "limit", value: "50"),
          URLQueryItem(name: "regex", value: "true"),
          URLQueryItem(name: "ignoreCase", value: "false"),
          URLQueryItem(name: "keyword", value: "error.*"),
        ]
    )
    #expect(await client.queries()[1].isEmpty)
  }
}

private actor LogContractClient: APIClient {
  private var responseData: [Data]
  private var recordedPaths: [[String]] = []
  private var recordedMethods: [HTTPMethod] = []
  private var recordedQueries: [[URLQueryItem]] = []

  init(responses: [String]) {
    responseData = responses.map { Data($0.utf8) }
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    recordedPaths.append(endpoint.pathSegments)
    recordedMethods.append(endpoint.method)
    recordedQueries.append(endpoint.queryItems)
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
  func queries() -> [[URLQueryItem]] { recordedQueries }
}
