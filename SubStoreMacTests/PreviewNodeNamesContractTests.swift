import Testing

@testable import SubStoreMac

struct PreviewNodeNamesContractTests {
  @Test
  func 节点名称提取与提示词格式符合前端契约() {
    let value = JSONValue.object([
      "processed": .array([
        .object([
          "name": .string("  🇭🇰 香港 01  "),
          "type": .string("ss"),
          "server": .string("hk.example.com"),
        ]),
        .object([
          "tag": .string("日本 01"),
          "type": .string("vmess"),
        ]),
      ])
    ])

    let infos = PreviewNodeNamesContract.extract(from: value)
    #expect(
      infos
        == [
          PreviewNodeInfo(name: "🇭🇰 香港 01", type: "ss"),
          PreviewNodeInfo(name: "日本 01", type: "vmess"),
        ]
    )
    #expect(PreviewNodeNamesContract.formattedNames(infos) == "🇭🇰 香港 01\n日本 01")
    let prompt = PreviewNodeNamesContract.prompt(for: infos)
    #expect(prompt.contains(#"{ "name": "🇭🇰 香港 01", "type": "ss" }"#))
    #expect(prompt.contains("async function operator"))
    #expect(prompt.contains("ProxyUtils.getFlag"))
  }

  @Test
  func 空名称未知结构和嵌套JSON文本不会破坏提取() {
    let nested = JSONValue.array([
      .object(["name": .string(" "), "server": .string("invalid")]),
      .string(#"{"proxies":[{"name":"新加坡 01","type":"trojan","port":443}]}"#),
      .object(["unrelated": .string("value")]),
    ])

    #expect(
      PreviewNodeNamesContract.extract(from: nested)
        == [PreviewNodeInfo(name: "新加坡 01", type: "trojan")]
    )
    #expect(PreviewNodeNamesContract.formattedNames([]).isEmpty)
  }
}
