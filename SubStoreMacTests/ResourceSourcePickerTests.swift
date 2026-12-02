import Testing

@testable import SubStoreMac

struct ResourceSourcePickerTests {
  @Test
  func 类型与资源名称必须形成同一分级路径() {
    let groups = [
      ResourceSourceGroup(
        id: "subscription",
        title: "单条订阅",
        systemImage: "link",
        items: [
          ResourceSourceItem(id: "A", title: "订阅 A")
        ]
      ),
      ResourceSourceGroup(
        id: "file",
        title: "文件",
        systemImage: "doc.text",
        items: [
          ResourceSourceItem(id: "rules.conf", title: "规则文件")
        ]
      ),
      ResourceSourceGroup(
        id: "collection",
        title: "组合订阅",
        systemImage: "square.stack.3d.up",
        items: []
      ),
    ]

    #expect(
      groups.contains(
        ResourceSourceSelection(groupID: "subscription", itemID: "A")
      )
    )
    #expect(
      !groups.contains(
        ResourceSourceSelection(groupID: "subscription", itemID: "rules.conf")
      )
    )
    #expect(
      !groups.contains(
        ResourceSourceSelection(groupID: "collection", itemID: "")
      )
    )
    #expect(
      ArtifactSourceType(rawValue: "future") == .unknown("future")
    )
    #expect(
      ShareResourceType(rawValue: "col") == .collection
    )
  }
}
