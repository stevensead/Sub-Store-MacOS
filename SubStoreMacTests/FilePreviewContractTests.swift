import Testing

@testable import SubStoreMac

struct FilePreviewContractTests {
  @Test
  func 原始处理后切换与搜索保持稳定文本() {
    let result = FilePreviewResult(
      original: "proxies:\n  - name: Hong Kong\n  - name: Japan",
      processed: "proxies:\n  - name: Singapore"
    )

    #expect(FilePreviewContract.content(result, side: .processed).contains("Singapore"))
    let original = FilePreviewContract.content(result, side: .original)
    #expect(FilePreviewContract.filteredContent(original, query: " hong ").contains("Hong Kong"))
    #expect(!FilePreviewContract.filteredContent(original, query: " hong ").contains("Japan"))
    #expect(FilePreviewContract.filteredContent(original, query: " ") == original)
    #expect(
      FilePreviewContract.content(
        FilePreviewResult(original: nil, processed: ""),
        side: .original
      ) == L10n.tr("无原始内容")
    )
  }
}
