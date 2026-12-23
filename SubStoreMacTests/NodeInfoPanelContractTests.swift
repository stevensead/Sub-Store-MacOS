import Testing

@testable import SubStoreMac

struct NodeInfoPanelContractTests {
  @Test
  func 节点字段排除保留键并保持稳定顺序() {
    let rows = NodeInfoPanelContract.nodeRows(
      from: .object([
        "type": .string("ss"),
        "name": .string("香港 01"),
        "id": .string("hk-01"),
        "udp": .bool(true),
        "port": .number(443),
      ])
    )

    #expect(rows.map(\.key) == ["port", "udp"])
  }

  @Test
  func 网络摘要组合地区经纬度并保留扩展字段() {
    let rows = NodeInfoPanelContract.networkRows(
      from: .object([
        "query": .string("1.2.3.4"),
        "country": .string("中国"),
        "city": .string("香港"),
        "isp": .string("Demo ISP"),
        "org": .string("Demo Org"),
        "timezone": .string("Asia/Hong_Kong"),
        "lon": .number(114.17),
        "lat": .number(22.32),
        "hosting": .bool(false),
      ])
    )

    #expect(
      rows.map(\.key)
        == [
          "IP",
          L10n.tr("地区"),
          "ISP",
          L10n.tr("组织"),
          L10n.tr("时区"),
          L10n.tr("经纬度"),
          "hosting",
        ]
    )
    #expect(rows[1].value == .string("中国 - 香港"))
    #expect(rows[5].value == .string("lon 114.17 - lat 22.32"))
    #expect(NodeInfoPanelContract.displayText(for: rows[1].value) == "中国 - 香港")
    #expect(
      NodeInfoPanelContract.networkRows(
        from: .object(["country": .string("新加坡"), "city": .string("新加坡")])
      ).first?.value == .string("新加坡")
    )
    #expect(NodeInfoPanelContract.networkRows(from: .array([])).isEmpty)
  }

  @Test
  func json搜索忽略大小写和首尾空白() {
    let node = JSONValue.object([
      "name": .string("Hong Kong"),
      "server": .string("hk.example.com"),
      "port": .number(443),
    ])

    let result = NodeInfoPanelContract.filteredJSON(for: node, query: "  EXAMPLE  ")
    #expect(result.contains("hk.example.com"))
    #expect(!result.contains("Hong Kong"))
    #expect(
      NodeInfoPanelContract.filteredJSON(for: node, query: "  ")
        == NodeInfoPanelContract.formatted(node, pretty: true)
    )
  }
}
