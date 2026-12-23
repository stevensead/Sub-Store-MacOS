import Foundation
import Testing

@testable import SubStoreMac

struct AgeKeyHelperTests {
  @Test
  @MainActor
  func 生成密钥对后只按模式应用目标值() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = AgeKeyHelperStore(service: StubAgeKeyOperator())
    store.configure(baseURL: baseURL, initialValue: "", mode: .publicKey)

    await store.generate()

    #expect(store.secretKey == "AGE-SECRET-KEY-TEST")
    #expect(store.publicKey == "age1testpublickey")
    #expect(store.appliedValue(for: .publicKey) == "age1testpublickey")
    #expect(store.appliedValue(for: .secretKey) == "AGE-SECRET-KEY-TEST")
  }

  @Test
  @MainActor
  func 输入私钥后可以派生公钥() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let store = AgeKeyHelperStore(service: StubAgeKeyOperator())
    store.configure(baseURL: baseURL, initialValue: "", mode: .publicKey)
    store.secretKey = " AGE-SECRET-KEY-TEST "

    await store.derive()

    #expect(store.publicKey == "age1testpublickey")
    #expect(store.errorMessage == nil)
  }

  @Test
  @MainActor
  func 未连接或空私钥会返回明确错误且不写入值() async {
    let store = AgeKeyHelperStore(service: StubAgeKeyOperator())
    store.configure(baseURL: nil, initialValue: "原公钥", mode: .publicKey)

    await store.generate()
    #expect(store.errorMessage == L10n.tr("尚未连接后端，无法执行 age 密钥操作"))
    #expect(store.appliedValue(for: .publicKey) == "原公钥")

    store.secretKey = " "
    await store.derive()
    #expect(store.errorMessage == L10n.tr("请先输入 age 解密私钥"))
  }
}

private struct StubAgeKeyOperator: AgeKeyOperating {
  func generateKeyPair(type: AgeKeyType, baseURL: URL) async throws -> AgeKeyPair {
    AgeKeyPair(
      type: type.rawValue,
      secretKey: "AGE-SECRET-KEY-TEST",
      publicKey: "age1testpublickey"
    )
  }

  func derivePublicKey(secretKey: String, baseURL: URL) async throws -> AgePublicKey {
    AgePublicKey(publicKey: "age1testpublickey")
  }
}
