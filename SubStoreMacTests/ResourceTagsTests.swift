import Testing

@testable import SubStoreMac

struct ResourceTagsTests {
  @Test
  func 标签文本会去空白去重并保留顺序() {
    #expect(ResourceTags.parse(" SO, Surge, SO, , iOS ") == ["SO", "Surge", "iOS"])
    #expect(ResourceTags.format([" SO ", "Surge", "SO", ""]) == "SO, Surge")
  }

  @Test
  func 标签建议会优先保留当前选择顺序() {
    #expect(
      ResourceTags.merged(
        ["Surge", "机场", "SO"],
        selected: ["SO", "iOS"]
      ) == ["SO", "iOS", "Surge", "机场"]
    )
  }

  @Test
  func orderedUniqueTags按首次出现顺序保序去重且过滤空字符串不做字母排序() {
    let result = orderedUniqueTags([
      ["Demo", "S2", ""],
      ["Surge", "   ", "S1", "Demo"],
      ["Flower", "S2"],
    ])
    #expect(result == ["Demo", "S2", "Surge", "S1", "Flower"])
  }
}
