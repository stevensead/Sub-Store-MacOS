import AppKit
import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct MacPlatformAdaptationTests {
  @Test
  func clipboardService通过隔离剪贴板正确写入读取与清空() {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }

    let service = ClipboardService(pasteboard: pasteboard)
    service.copy("https://sub.example.com/download/Main?target=ClashMeta")
    #expect(service.string() == "https://sub.example.com/download/Main?target=ClashMeta")

    service.copy("AGE-PUBLIC-KEY-EXAMPLE")
    #expect(service.string() == "AGE-PUBLIC-KEY-EXAMPLE")

    service.clear()
    #expect(service.string() == nil)
  }

  @Test
  func subStorePalette动态NSColor在浅色与深色外观下解析正确() throws {
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let darkAppearance = try #require(NSAppearance(named: .darkAqua))

    let lightInk = resolvedSRGB(SubStorePalette.nsInk, appearance: lightAppearance)
    let darkInk = resolvedSRGB(SubStorePalette.nsInk, appearance: darkAppearance)
    #expect(lightInk.red < 0.2)
    #expect(darkInk.red > 0.85)

    let lightControl = resolvedSRGB(SubStorePalette.nsControl, appearance: lightAppearance)
    let darkControl = resolvedSRGB(SubStorePalette.nsControl, appearance: darkAppearance)
    #expect(lightControl.red < 0.2)
    #expect(abs(lightControl.red - lightControl.blue) < 0.05)
    #expect(darkControl.red > 0.85)
    #expect(abs(darkControl.red - darkControl.blue) < 0.05)
    #expect(lightControl.red < darkControl.red)

    let lightKeyword = resolvedSRGB(
      SubStoreCodeColors.nsColor(.keyword),
      appearance: lightAppearance
    )
    let darkKeyword = resolvedSRGB(
      SubStoreCodeColors.nsColor(.keyword),
      appearance: darkAppearance
    )
    #expect(lightKeyword.red != darkKeyword.red)
  }

  @Test
  func subStoreSyntaxHighlighter构建AppKit高亮属性并包含等宽字体与搜索匹配底色() throws {
    let source = #"{"name": "HK", "port": 443, "udp": true}"#
    let matchRange = (source as NSString).range(of: "HK")
    let attributed = SubStoreSyntaxHighlighter.nsAttributedString(
      for: source,
      language: .json,
      searchMatches: [matchRange],
      activeMatchIndex: 0
    )

    #expect(attributed.string == source)
    let font = try #require(
      attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    )
    #expect(font.isFixedPitch)

    let keyRange = (source as NSString).range(of: #""name""#)
    let keyColor = try #require(
      attributed.attribute(.foregroundColor, at: keyRange.location, effectiveRange: nil) as? NSColor
    )
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let resolvedKey = resolvedSRGB(keyColor, appearance: lightAppearance)
    let resolvedPlain = resolvedSRGB(
      SubStoreCodeColors.nsColor(.plain),
      appearance: lightAppearance
    )
    #expect(resolvedKey != resolvedPlain)

    let highlightBg = attributed.attribute(
      .backgroundColor,
      at: matchRange.location,
      effectiveRange: nil
    )
    #expect(highlightBg is NSColor)
  }

  @Test
  func codeEditorTextViewFactory禁用全部破坏代码的智能替换并启用查找栏与撤销() {
    let textView = CodeEditorTextViewFactory.makeConfiguredTextView()

    #expect(textView.isEditable)
    #expect(textView.isSelectable)
    #expect(!textView.isRichText)
    #expect(textView.allowsUndo)
    #expect(textView.usesFindBar)
    #expect(!textView.isAutomaticQuoteSubstitutionEnabled)
    #expect(!textView.isAutomaticDashSubstitutionEnabled)
    #expect(!textView.isAutomaticTextReplacementEnabled)
    #expect(!textView.isAutomaticSpellingCorrectionEnabled)
    #expect(!textView.isContinuousSpellCheckingEnabled)
    #expect(!textView.smartInsertDeleteEnabled)
    #expect(textView.font?.isFixedPitch == true)
  }

  @Test
  func keychainStore默认使用macOS专属Service标识并支持安全读写清理() throws {
    let store = KeychainStore()
    #expect(store.service == "org.substore.SubStoreMac")

    let isolatedStore = KeychainStore(
      service: "org.substore.SubStoreMac.tests.\(UUID().uuidString)")
    let testKey = "phase1-roundtrip"
    let payload = Data("https://substore.example.com/secret".utf8)
    defer { try? isolatedStore.removeValue(for: testKey) }

    try isolatedStore.set(payload, for: testKey)
    #expect(try isolatedStore.data(for: testKey) == payload)

    try isolatedStore.removeValue(for: testKey)
    #expect(try isolatedStore.data(for: testKey) == nil)
  }

  private func resolvedSRGB(
    _ color: NSColor,
    appearance: NSAppearance
  ) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    var result: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    appearance.performAsCurrentDrawingAppearance {
      if let srgb = color.usingColorSpace(.sRGB) {
        result = (srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
      }
    }
    return result
  }
}
