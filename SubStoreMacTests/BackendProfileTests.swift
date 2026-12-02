import Foundation
import Testing

@testable import SubStoreMac

struct BackendProfileTests {
  @Test
  func 后端地址会补全协议并移除末尾斜杠() throws {
    let url = try BackendProfile.normalizedURL(from: "example.com:3000/path///")

    #expect(url.absoluteString == "https://example.com:3000/path")
  }

  @Test
  func 后端地址保留路径前缀并移除查询参数() throws {
    let url = try BackendProfile.normalizedURL(
      from: "https://example.com/sub-store/?token=secret#fragment"
    )

    #expect(url.absoluteString == "https://example.com/sub-store")
  }

  @Test
  func 单独路径前缀使用官方默认域名() throws {
    let url = try BackendProfile.normalizedURL(from: "/sub-store/backend/")

    #expect(url.absoluteString == "https://sub.store/sub-store/backend")
  }

  @Test
  func 不支持的协议会被拒绝() {
    #expect(throws: BackendProfileError.invalidURL) {
      try BackendProfile.normalizedURL(from: "ftp://example.com")
    }
  }

  @Test
  @MainActor
  func 后端完整地址只保存在钥匙串抽象中() throws {
    let suiteName = "BackendProfileTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let secureStore = InMemorySecureStore()
    let store = BackendProfileStore(defaults: defaults, secureStore: secureStore)
    let baseURL = try #require(URL(string: "https://user:password@example.com/private"))
    let profile = BackendProfile(
      id: UUID(),
      name: "测试后端",
      baseURL: baseURL,
      createdAt: .now
    )

    try store.save(profile)

    let metadata = try #require(defaults.data(forKey: "backendProfiles"))
    #expect(!String(decoding: metadata, as: UTF8.self).contains("password"))
    #expect(store.currentProfile() == profile)
    #expect(secureStore.count == 1)
  }

  @Test
  @MainActor
  func 独立分享地址与接口地址一同隔离存储() throws {
    let suiteName = "BackendProfileShareTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let secureStore = InMemorySecureStore()
    let store = BackendProfileStore(defaults: defaults, secureStore: secureStore)
    let baseURL = try #require(URL(string: "https://api.example.com/private"))
    let shareBaseURL = try #require(URL(string: "https://share.example.com"))
    let profile = BackendProfile(
      id: UUID(),
      name: "测试后端",
      baseURL: baseURL,
      shareBaseURL: shareBaseURL,
      createdAt: .now
    )

    try store.save(profile)

    let restored = try #require(store.currentProfile())
    #expect(restored.shareBaseURL == shareBaseURL)
    #expect(secureStore.count == 2)
  }

  @Test
  func magicPath可以从官方路径和自建后端生成() throws {
    #expect(try BackendProfile.magicPath(from: "https://sub.store/custom/path") == "/custom/path")
    #expect(
      try BackendProfile.magicPath(from: "http://192.168.1.2:3001/prefix")
        == "192.168.1.2:3001/prefix"
    )
  }

  @Test @MainActor
  func 进入不同连接上下文会使业务Store重新加载() async throws {
    let suiteName = "BackendProfileContextTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: InMemorySecureStore()
    )
    let state = AppState(
      profileStore: profileStore,
      apiClient: StubEnvAPIClient()
    )
    let original = state.connectionContextID

    _ = try await state.addAndConnectBackend(
      address: "https://example.com/backend",
      name: "生产后端"
    )

    #expect(state.phase == .connected)
    #expect(state.connectionContextID != original)
  }
}

private struct StubEnvAPIClient: APIClient {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let json =
      #"{"status":"success","data":{"backend":"Node","version":"2.34.6","feature":{"share":true,"archive":true}}}"#
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(json.utf8), response)
  }
}

private final class InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  var count: Int {
    lock.withLock {
      values.count
    }
  }

  func set(_ data: Data, for key: String) {
    lock.withLock {
      values[key] = data
    }
  }

  func data(for key: String) -> Data? {
    lock.withLock {
      values[key]
    }
  }

  func removeValue(for key: String) {
    _ = lock.withLock {
      values.removeValue(forKey: key)
    }
  }
}
