import Foundation
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct NetworkingTests {
  @Test
  func 标准成功响应可以解码环境信息() throws {
    let data = Data(
      """
      {
        "status": "success",
        "data": {
          "backend": "Node",
          "version": "2.36.26",
          "feature": {"archive": true, "share": false},
          "meta": {}
        }
      }
      """.utf8
    )
    let response = try makeResponse(statusCode: 200)
    let endpoint = Endpoint<BackendEnvironment>.envelope(pathSegments: [])

    let environment = try endpoint.decode(data, response)

    #expect(environment.backend == "Node")
    #expect(environment.version == "2.36.26")
    #expect(environment.capabilities.archive)
    #expect(!environment.capabilities.share)
  }

  @Test
  func 业务失败即使返回五百也保留错误信息() throws {
    let data = Data(
      """
      {
        "status": "failed",
        "error": {
          "code": "RESOURCE_NOT_FOUND",
          "type": "ResourceNotFoundError",
          "message": "资源不存在"
        }
      }
      """.utf8
    )
    let response = try makeResponse(statusCode: 500)
    let endpoint = Endpoint<BackendEnvironment>.envelope(pathSegments: [])

    #expect(
      throws: NetworkError.business(
        APIErrorBody(
          code: "RESOURCE_NOT_FOUND",
          type: "ResourceNotFoundError",
          message: "资源不存在",
          details: nil
        )
      )
    ) {
      try endpoint.decode(data, response)
    }
  }

  @Test
  func 非JSON四零四映射为HTTP错误() throws {
    let data = Data("Not Found".utf8)
    let response = try makeResponse(statusCode: 404)
    let endpoint = Endpoint<BackendEnvironment>.envelope(pathSegments: [])

    #expect(throws: NetworkError.httpStatus(code: 404, message: "Not Found")) {
      try endpoint.decode(data, response)
    }
  }

  @Test
  func 成功状态但响应格式错误会报告解码失败() throws {
    let response = try makeResponse(statusCode: 200)
    let endpoint = Endpoint<BackendEnvironment>.envelope(pathSegments: [])

    #expect(throws: NetworkError.decoding) {
      try endpoint.decode(Data("<html></html>".utf8), response)
    }
  }

  @Test
  func 原始数据模式不会强制解析JSON() throws {
    let data = Data("mixed-yaml-content".utf8)
    let response = try makeResponse(statusCode: 200)
    let endpoint = Endpoint<Data>.rawData(pathSegments: [])

    #expect(try endpoint.decode(data, response) == data)
  }

  @Test
  func 动态JSON可以无损往返() throws {
    let original: JSONValue = .object([
      "name": .string("示例"),
      "enabled": .bool(true),
      "count": .number(3),
      "items": .array([.null, .string("A")]),
    ])

    let data = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)

    #expect(decoded == original)
  }

  @Test
  func 日志脱敏不会保留令牌和私钥() {
    let source =
      #"{"gistToken":"secret","age-secret-key":"AGE-SECRET-KEY-1ABC","password":"123456"}"#
    let redacted = SensitiveDataRedactor.redact(source)

    #expect(!redacted.contains(#""secret""#))
    #expect(!redacted.contains("AGE-SECRET-KEY-1ABC"))
    #expect(!redacted.contains("123456"))
    #expect(redacted.contains(L10n.tr("<已脱敏>")))
  }

  @Test(
    arguments: [
      (NetworkError.canceled, "请求已取消"),
      (NetworkError.timedOut, "连接超时，请检查网络或后端地址"),
      (
        NetworkError.transport(code: .secureConnectionFailed),
        "TLS 安全连接失败"
      ),
    ]
  )
  func 网络错误具有明确用户状态(error: NetworkError, messageKey: String) {
    #expect(error.localizedDescription == L10n.tr(messageKey))
  }

  @Test(
    arguments: [
      (URLError.Code.timedOut, NetworkError.timedOut),
      (URLError.Code.cancelled, NetworkError.canceled),
      (
        URLError.Code.secureConnectionFailed,
        NetworkError.transport(code: .secureConnectionFailed)
      ),
    ]
  )
  func urlSession错误会映射为稳定领域状态(
    code: URLError.Code,
    expected: NetworkError
  ) async throws {
    StubURLProtocol.result = .failure(URLError(code))
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    let client = URLSessionAPIClient(session: URLSession(configuration: configuration))
    let endpoint = Endpoint<Data>.rawData(pathSegments: ["api", "utils", "env"])
    let baseURL = try #require(URL(string: "https://example.com/prefix"))

    await #expect(throws: expected) {
      try await client.send(endpoint, baseURL: baseURL)
    }
  }

  private func makeResponse(statusCode: Int) throws -> HTTPURLResponse {
    let url = try #require(URL(string: "https://example.com/api/utils/env"))
    return try #require(
      HTTPURLResponse(
        url: url,
        statusCode: statusCode,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )
  }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var result: Result<(HTTPURLResponse, Data), Error>?

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    guard let result = Self.result else {
      client?.urlProtocol(self, didFailWithError: URLError(.unknown))
      return
    }

    switch result {
    case .success(let value):
      let (response, data) = value
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    case .failure(let error):
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}
