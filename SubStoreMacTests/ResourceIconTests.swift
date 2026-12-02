import Foundation
import Testing

@testable import SubStoreMac

struct ResourceIconTests {
  @Test
  func 规范化合法远程图标地址并修剪空白() {
    let https = ResourceIconURLNormalizer.normalize("  https://cdn.example.com/icon.png \n")
    #expect(https?.absoluteString == "https://cdn.example.com/icon.png")

    let http = ResourceIconURLNormalizer.normalize("http://127.0.0.1:3001/logo.webp")
    #expect(http?.absoluteString == "http://127.0.0.1:3001/logo.webp")

    let schemeRelative = ResourceIconURLNormalizer.normalize("//cdn.example.com/sub.png")
    #expect(schemeRelative?.absoluteString == "https://cdn.example.com/sub.png")
  }

  @Test
  func 拒绝空串与非HTTP协议地址() {
    #expect(ResourceIconURLNormalizer.normalize(nil) == nil)
    #expect(ResourceIconURLNormalizer.normalize("") == nil)
    #expect(ResourceIconURLNormalizer.normalize("   \t\n  ") == nil)
    #expect(ResourceIconURLNormalizer.normalize("javascript:alert(1)") == nil)
    #expect(ResourceIconURLNormalizer.normalize("file:///etc/passwd") == nil)
    #expect(ResourceIconURLNormalizer.normalize("https://") == nil)
    #expect(ResourceIconURLNormalizer.normalize("not a url") == nil)
  }

  @Test
  func 首字回退规则处理中英文与空白() {
    #expect(ResourceIconURLNormalizer.fallbackInitial(for: "  airport ") == "A")
    #expect(ResourceIconURLNormalizer.fallbackInitial(for: "香港专线") == "香")
    #expect(ResourceIconURLNormalizer.fallbackInitial(for: "   ") == nil)
  }

  @Test
  func 回退色桶索引稳定且安全处理边界() {
    let first = ResourceIconURLNormalizer.fallbackTintIndex(for: "SubStore", bucketCount: 6)
    let second = ResourceIconURLNormalizer.fallbackTintIndex(for: "  SubStore ", bucketCount: 6)
    #expect(first == second)
    #expect((0..<6).contains(first))
    #expect(ResourceIconURLNormalizer.fallbackTintIndex(for: "SubStore", bucketCount: 0) == 0)
  }
}
