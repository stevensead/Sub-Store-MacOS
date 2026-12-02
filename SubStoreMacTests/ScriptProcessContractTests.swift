import Testing

@testable import SubStoreMac

struct ScriptProcessContractTests {
  @Test
  func 链接参数裸标记与远程选项可以解码并稳定重编码() {
    let process = makeProcess(
      args: .object([
        "mode": .string("link"),
        "content": .string("https://example.com/a.js#name=Hong%20Kong&enabled#noCache&insecure"),
      ])
    )

    let draft = ScriptProcessContract.draft(from: process)
    #expect(draft.linkURL == "https://example.com/a.js")
    #expect(draft.noCache)
    #expect(draft.insecure)
    #expect(draft.parameters.map(\.key) == ["enabled", "name"])
    #expect(draft.parameters.first?.isFlag == true)

    let updated = ScriptProcessContract.applying(draft, to: process)
    #expect(
      updated.args
        == .object([
          "mode": .string("link"),
          "content": .string("https://example.com/a.js#enabled&name=Hong%20Kong#noCache&insecure"),
        ])
    )
  }

  @Test
  func 链接兼容JSON编码参数和旧版内联标记() {
    let encoded = "%7B%22region%22%3A%22HK%22%2C%22enabled%22%3Atrue%2C%22noCache%22%3Atrue%7D"
    let draft = ScriptProcessContract.draft(
      from: makeProcess(
        args: .object([
          "mode": .string("link"),
          "content": .string("https://example.com/filter.js#\(encoded)"),
        ])
      )
    )

    #expect(draft.noCache)
    #expect(!draft.insecure)
    #expect(draft.parameters.map(\.key) == ["enabled", "region"])
  }

  @Test
  func 本地脚本语言参数和未知字段往返不丢失() {
    let process = makeProcess(
      args: .object([
        "mode": .string("script"),
        "content": .string("return true"),
        "editorLanguage": .string("typescript"),
        "arguments": .object(["region": .string("HK")]),
        "futureOption": .object(["enabled": .bool(true)]),
      ])
    )
    var draft = ScriptProcessContract.draft(from: process)
    draft.scriptContent = "return false"

    let updated = ScriptProcessContract.applying(draft, to: process)
    guard case .object(let args) = updated.args else {
      Issue.record("脚本参数应编码为对象")
      return
    }
    #expect(args["content"] == .string("return false"))
    #expect(args["editorLanguage"] == .string("typescript"))
    #expect(args["arguments"] == .object(["region": .string("HK")]))
    #expect(args["futureOption"] == .object(["enabled": .bool(true)]))
  }

  @Test
  func 空Key与重复Key会在保存前被识别() {
    let parameters = [
      ScriptProcessParameter(key: "region", value: "HK", isFlag: false),
      ScriptProcessParameter(key: " region ", value: "JP", isFlag: false),
      ScriptProcessParameter(key: " ", value: "", isFlag: false),
    ]
    #expect(ScriptProcessContract.duplicateKeys(in: parameters) == ["region"])
    #expect(ScriptProcessContract.hasEmptyKeys(in: parameters))
  }

  @Test
  func 空链接的远程标记保留双Fragment分隔符() {
    let value = ScriptProcessContract.buildLink(
      url: "",
      parameters: [],
      noCache: true,
      insecure: false
    )
    #expect(value == "##noCache")
    let parsed = ScriptProcessContract.parseLink(value)
    #expect(parsed.url.isEmpty)
    #expect(parsed.parameters.isEmpty)
    #expect(parsed.noCache)
  }

  private func makeProcess(args: JSONValue) -> SubscriptionProcess {
    SubscriptionProcess(
      type: "Script Operator",
      id: "script-1",
      customName: nil,
      args: args,
      disabled: false
    )
  }
}
