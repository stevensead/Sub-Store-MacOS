import Foundation
import Testing

@testable import SubStoreMac

struct MagicPathContractTests {
  @Test
  func 路径前缀使用官方域名并提供输入类型() throws {
    let preview = try MagicPathContract.preview(for: " /private/path/ ")

    #expect(preview.type == .path)
    #expect(preview.url.absoluteString == "https://sub.store/private/path")
    #expect(!preview.usesInsecureHTTP)
  }

  @Test
  func 主机端口与路径使用Web兼容HTTP规则() throws {
    let preview = try MagicPathContract.preview(for: "192.168.1.2:3001/sub-store/")
    let localDNS = try MagicPathContract.preview(for: "nas:8080/api")

    #expect(preview.type == .host)
    #expect(preview.url.absoluteString == "http://192.168.1.2:3001/sub-store")
    #expect(preview.usesInsecureHTTP)
    #expect(localDNS.url.absoluteString == "http://nas:8080/api")
  }

  @Test
  func 完整URL保留协议并移除查询与Fragment() throws {
    let preview = try MagicPathContract.preview(
      for: "https://api.example.com/prefix/?token=secret#value"
    )

    #expect(preview.type == .fullURL)
    #expect(preview.url.absoluteString == "https://api.example.com/prefix")
  }

  @Test
  func 本地主机和IP缺少端口会给出专用错误() {
    #expect(throws: MagicPathError.portRequired) {
      try MagicPathContract.preview(for: "localhost/path")
    }
    #expect(throws: MagicPathError.portRequired) {
      try MagicPathContract.preview(for: "192.168.1.2")
    }
  }

  @Test
  func 空值和不支持协议会被拒绝() {
    #expect(throws: MagicPathError.empty) {
      try MagicPathContract.preview(for: "  ")
    }
    #expect(throws: MagicPathError.invalid) {
      try MagicPathContract.preview(for: "ftp://example.com")
    }
    #expect(throws: MagicPathError.invalid) {
      try MagicPathContract.preview(for: "localhost:not-a-port/path")
    }
    #expect(throws: MagicPathError.invalid) {
      try MagicPathContract.preview(for: "999.168.1.2")
    }
  }
}
