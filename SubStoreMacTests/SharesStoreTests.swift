import Foundation
import Testing

@testable import SubStoreMac

struct SharesStoreTests {
  @Test
  @MainActor
  func 独立分享地址优先于接口地址() throws {
    let apiURL = try #require(URL(string: "https://api.example.com"))
    let shareURL = try #require(URL(string: "https://share.example.com"))
    let store = SharesStore()
    store.configure(
      client: URLSessionAPIClient(),
      baseURL: apiURL,
      shareBaseURL: shareURL
    )
    let share = ShareRecord(
      type: .subscription,
      name: "Flower Cloud",
      token: "secret"
    )

    let result = try #require(store.publicURL(for: share))

    #expect(result.host == "share.example.com")
    #expect(result.path == "/share/sub/Flower Cloud")
    #expect(result.query == "token=secret")
  }

  @Test
  @MainActor
  func 从资源创建分享会预选类型和名称() throws {
    let store = SharesStore()
    let draft = try store.draft(
      for: .createSource(type: .collection, name: "日常使用")
    )

    #expect(draft.type == .collection)
    #expect(draft.sourceName == "日常使用")
  }
}
