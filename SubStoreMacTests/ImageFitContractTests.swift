import Foundation
import Testing

@testable import SubStoreMac

struct ImageFitContractTests {
  @Test
  func 五种真实填充模式与继承语义保持独立() {
    #expect(
      ImageFitMode.allCases.map(\.rawValue)
        == [
          "contain",
          "cover",
          "fill",
          "none",
          "scale-down",
        ]
    )
    #expect(ImageFitMode.cover.title == L10n.tr("裁剪填充"))
    #expect(SubscriptionDraft(kind: .subscription).iconFit == nil)
    #expect(FileDraft(kind: .regular).iconFit == nil)
    #expect(ArtifactDraft().iconFit == nil)
    #expect(ShareDraft().iconFit == nil)
    let settings = SettingsDraft(
      settings: RemoteSettings(
        values: [
          "appearanceSetting": .object([
            "iconFit": .string("__inherit__")
          ])
        ]
      )
    )
    #expect(settings.iconFit == .contain)
  }

  @Test
  func 缺失或未知资源值会稳定回退到继承() throws {
    for value in ["null", #""future-fit""#] {
      let subscription = try JSONDecoder().decode(
        Subscription.self,
        from: Data(
          """
          {
            "name":"A",
            "source":"local",
            "iconFit":\(value),
            "process":[]
          }
          """.utf8
        )
      )
      #expect(SubscriptionDraft(subscription: subscription).iconFit == nil)
    }
  }

  @Test
  func 四类资源继承值创建时省略更新时清空() throws {
    var subscription = SubscriptionDraft(kind: .subscription)
    subscription.name = "A"
    var object = try encodedObject(SubscriptionCreateRequest(draft: subscription))
    #expect(!object.keys.contains("iconFit"))
    subscription.originalName = "A"
    object = try encodedObject(SubscriptionPatchRequest(draft: subscription))
    #expect(object["iconFit"] is NSNull)

    var file = FileDraft(kind: .regular)
    file.name = "a.txt"
    object = try encodedObject(FileWriteRequest(draft: file))
    #expect(!object.keys.contains("iconFit"))
    file.originalName = "a.txt"
    object = try encodedObject(FileWriteRequest(draft: file))
    #expect(object["iconFit"] is NSNull)

    var artifact = ArtifactDraft()
    artifact.name = "a.yaml"
    artifact.source = "A"
    object = try encodedObject(ArtifactWriteRequest(draft: artifact))
    #expect(!object.keys.contains("iconFit"))
    artifact.originalName = "a.yaml"
    object = try encodedObject(ArtifactWriteRequest(draft: artifact))
    #expect(object["iconFit"] is NSNull)

    var share = ShareDraft()
    share.sourceName = "A"
    object = try encodedObject(ShareCreateRequest(draft: share))
    var payload = try #require(object["payload"] as? [String: Any])
    #expect(!payload.keys.contains("iconFit"))

    share.iconFit = .cover
    object = try encodedObject(ShareCreateRequest(draft: share))
    payload = try #require(object["payload"] as? [String: Any])
    #expect(payload["iconFit"] as? String == "cover")
  }

  private func encodedObject<T: Encodable>(_ value: T) throws -> [String: Any] {
    let data = try JSONEncoder().encode(value)
    return try #require(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
  }
}
