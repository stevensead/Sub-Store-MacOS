import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct CodeEditorPixelRenderingTests {
  private struct PixelAuditSummary {
    let nonBackgroundPixelCount: Int
    let distinctColorClusterCount: Int
    let activeClusterNames: [String]
  }

  @Test
  func 宽屏离屏窗口渲染YAML与JSON与Conf均绘制大量正文像素且多色语法高亮真实可见() throws {
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let darkAppearance = try #require(NSAppearance(named: .darkAqua))

    let yamlSample = """
      %YAML 1.2
      # Mihomo 订阅配置示例
      mixed-port: 7890
      allow-lan: true
      mode: "rule"
      defaults: &base
        udp: true
        port: !!int 443
      proxies:
        - name: "香港高速 01"
          type: vless
          server: "hk01.example.com"
          port: 443
          tls: true
        - name: "日本节点 02"
          type: trojan
          server: "jp02.example.com"
          port: 8443
          skip-cert-verify: false
      rules:
        - "DOMAIN-SUFFIX,apple.com,DIRECT"
        - "GEOIP,CN,DIRECT"
        - "MATCH,PROXY"
      """

    let jsonSample = """
      {
        // JSON5 节点配置示例
        "name": "香港专线 01",
        "type": "vless",
        "server": "hk.example.com",
        "port": 443,
        "udp": true,
        "tls": true,
        "alpn": ["h2", "http/1.1"],
        "skip-cert-verify": false,
        "network": "ws",
        "ws-opts": {
          "path": "/substore",
          "headers": {
            "Host": "cdn.example.com"
          }
        }
      }
      """

    let confSample = """
      # Shadowrocket / Surge 配置文件示例
      [General]
      bypass-system = true
      skip-proxy = 192.168.0.0/16, 10.0.0.0/8, 172.16.0.0/12
      dns-server = 223.5.5.5, 119.29.29.29
      ipv6 = false
      update-url = https://example.com/profile.conf

      [Proxy]
      HK-01 = vmess, hk.example.com, 443, encrypt-method=aes-256-gcm, tls=true
      JP-02 = trojan, jp.example.com, 8443, skip-cert-verify=false

      [Rule]
      DOMAIN-SUFFIX,apple.com,DIRECT
      DOMAIN-KEYWORD,google,PROXY
      IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
      GEOIP,CN,DIRECT
      FINAL,PROXY
      """

    let cases:
      [(label: String, language: SubStoreCodeLanguage, code: String, appearance: NSAppearance)] = [
        ("YAML-Light", .yaml, yamlSample, lightAppearance),
        ("JSON-Light", .json, jsonSample, lightAppearance),
        ("Conf-Light", .ini, confSample, lightAppearance),
        ("Conf-Dark", .ini, confSample, darkAppearance),
      ]

    for testCase in cases {
      let summary = try renderAndAudit(
        code: testCase.code,
        language: testCase.language,
        appearance: testCase.appearance
      )
      print(
        "[CodeEditorPixelAudit] \(testCase.label): nonBackgroundPixels=\(summary.nonBackgroundPixelCount), clusters=\(summary.distinctColorClusterCount) (\(summary.activeClusterNames.joined(separator: ", ")))"
      )
      #expect(
        summary.nonBackgroundPixelCount > 500,
        "\(testCase.label) 正文区域非背景像素数应大于 500，实测 \(summary.nonBackgroundPixelCount)"
      )
      #expect(
        summary.distinctColorClusterCount >= 3,
        "\(testCase.label) 正文区域应包含至少 3 种明显不同的颜色/色相簇，实测 \(summary.distinctColorClusterCount): \(summary.activeClusterNames)"
      )
    }
  }

  private func renderAndAudit(
    code: String,
    language: SubStoreCodeLanguage,
    appearance: NSAppearance
  ) throws -> PixelAuditSummary {
    let windowRect = NSRect(x: 0, y: 0, width: 900, height: 600)
    let window = NSWindow(
      contentRect: windowRect,
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance
    defer { window.close() }

    let built = CodeEditorTextViewFactory.makeEditorScrollView(
      frame: NSRect(origin: .zero, size: windowRect.size),
      wrapsLines: true
    )
    let scrollView = built.scrollView
    let textView = built.textView

    // 断言 3：100% 纯正 TextKit 1，绝无 TextKit 2 隐式降级
    #expect(textView.textLayoutManager == nil)
    #expect(textView.layoutManager != nil)
    #expect(textView.textStorage != nil)
    #expect(textView.textContainer != nil)
    #expect(textView.drawsBackground == true)

    scrollView.appearance = appearance
    window.contentView = scrollView
    textView.string = code
    CodeEditorTextViewFactory.applyResolvedSyntaxHighlight(
      to: textView,
      language: language,
      appearance: appearance
    )

    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: true, force: true)
    window.contentView?.layoutSubtreeIfNeeded()
    scrollView.displayIfNeeded()
    textView.displayIfNeeded()

    // 二次确认布局与绘制后仍保持纯正 TextKit 1
    #expect(textView.textLayoutManager == nil)
    #expect(textView.frame.width > 500)

    // 确认写入 textStorage 的前景颜色均为确定的实体 sRGB 颜色
    if let storage = textView.textStorage, storage.length > 0 {
      let fgColor = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
      let resolvedColor = try #require(fgColor)
      #expect(resolvedColor.colorSpace == .sRGB)
    }

    // 仅对 textView 正文区域抓图采样（天然排除左侧行号标尺 NSRulerView）
    let captureWidth = min(textView.bounds.width, 820)
    let captureHeight = min(textView.bounds.height, 560)
    let captureRect = NSRect(x: 0, y: 0, width: captureWidth, height: captureHeight)
    let bitmap = try #require(textView.bitmapImageRepForCachingDisplay(in: captureRect))
    textView.cacheDisplay(in: captureRect, to: bitmap)

    let cgImage = try #require(bitmap.cgImage)
    let width = cgImage.width
    let height = cgImage.height
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
    let srgbSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: &pixels,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: srgbSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    let backgroundSRGB = CodeEditorTextViewFactory.resolveNSColor(
      SubStorePalette.nsCodeBlock,
      for: appearance
    )
    let bgR = Double(backgroundSRGB.redComponent)
    let bgG = Double(backgroundSRGB.greenComponent)
    let bgB = Double(backgroundSRGB.blueComponent)

    var nonBackgroundCount = 0
    var clusterCounts: [String: Int] = [:]

    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let r = Double(pixels[offset]) / 255.0
      let g = Double(pixels[offset + 1]) / 255.0
      let b = Double(pixels[offset + 2]) / 255.0

      let dr = abs(r - bgR)
      let dg = abs(g - bgG)
      let db = abs(b - bgB)
      let maxDiff = max(dr, max(dg, db))
      guard maxDiff > 0.08 else { continue }

      nonBackgroundCount += 1

      // 对足够清晰的前景字形像素执行色相簇归类（过滤浅灰抗锯齿边缘）
      guard maxDiff > 0.14 else { continue }
      let maxC = max(r, max(g, b))
      let minC = min(r, min(g, b))
      let delta = maxC - minC
      let sat = maxC > 0 ? delta / maxC : 0

      let bucket: String
      if sat < 0.16 {
        bucket = "neutral"
      } else {
        var hue: Double
        if maxC == r {
          hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
        } else if maxC == g {
          hue = (b - r) / delta + 2.0
        } else {
          hue = (r - g) / delta + 4.0
        }
        hue *= 60.0
        if hue < 0 { hue += 360.0 }

        switch hue {
        case 0..<25, 335...360: bucket = "red"
        case 25..<65: bucket = "orange-amber"
        case 65..<165: bucket = "green"
        case 165..<245: bucket = "blue"
        default: bucket = "purple-violet"
        }
      }
      clusterCounts[bucket, default: 0] += 1
    }

    let significantClusters =
      clusterCounts
      .filter { $0.value >= 20 }
      .sorted { $0.value > $1.value }
      .map { "\($0.key):\($0.value)" }

    return PixelAuditSummary(
      nonBackgroundPixelCount: nonBackgroundCount,
      distinctColorClusterCount: significantClusters.count,
      activeClusterNames: significantClusters
    )
  }

  // MARK: - 真实 NSHostingView(CodeEditorSheet) 整窗合成像素审计

  @Test
  func 真实NSHostingView承载CodeEditorSheet整窗合成渲染深浅双色正文非空白且多色高亮() throws {
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let darkAppearance = try #require(NSAppearance(named: .darkAqua))

    let confSample = """
      # Shadowrocket / Surge 配置文件示例
      [General]
      bypass-system = true
      skip-proxy = 192.168.0.0/16, 10.0.0.0/8, 172.16.0.0/12, localhost, *.local, e.crashlytics.com, captive.apple.com, sequoia.apple.com
      dns-server = 223.5.5.5, 119.29.29.29
      ipv6 = false
      update-url = https://example.com/profile.conf

      [Proxy]
      HK-01 = vmess, hk.example.com, 443, encrypt-method=aes-256-gcm, tls=true
      JP-02 = trojan, jp.example.com, 8443, skip-cert-verify=false

      [Rule]
      DOMAIN-SUFFIX,apple.com,DIRECT
      DOMAIN-KEYWORD,google,PROXY
      IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
      GEOIP,CN,DIRECT
      FINAL,PROXY
      """

    let cases: [(label: String, appearance: NSAppearance, colorScheme: ColorScheme)] = [
      ("Sheet-Conf-Light", lightAppearance, .light),
      ("Sheet-Conf-Dark", darkAppearance, .dark),
    ]

    for testCase in cases {
      let summary = try renderCodeEditorSheetAndAudit(
        title: "WddzzzShadowrocketConfig.conf",
        code: confSample,
        language: .auto,
        appearance: testCase.appearance,
        colorScheme: testCase.colorScheme
      )
      print(
        "[CodeEditorSheetAudit] \(testCase.label): nonBackgroundPixels=\(summary.nonBackgroundPixelCount), clusters=\(summary.distinctColorClusterCount) (\(summary.activeClusterNames.joined(separator: ", ")))"
      )
      #expect(
        summary.nonBackgroundPixelCount > 500,
        "\(testCase.label) 整窗合成正文区域非背景像素数应大于 500，实测 \(summary.nonBackgroundPixelCount)"
      )
      #expect(
        summary.distinctColorClusterCount >= 3,
        "\(testCase.label) 整窗合成正文区域应包含至少 3 种明显不同的色相簇，实测 \(summary.distinctColorClusterCount): \(summary.activeClusterNames)"
      )
    }
  }

  private func renderCodeEditorSheetAndAudit(
    title: String,
    code: String,
    language: EditorLanguage,
    appearance: NSAppearance,
    colorScheme: ColorScheme
  ) throws -> PixelAuditSummary {
    let windowRect = NSRect(x: 0, y: 0, width: 980, height: 720)
    let window = NSWindow(
      contentRect: windowRect,
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance
    defer { window.close() }

    let rootView = CodeEditorSheet(
      title: title,
      initialLanguage: language,
      initialContent: code
    ) { _, _ in
      true
    }
    .preferredColorScheme(colorScheme)

    let hostingView = NSHostingView(rootView: rootView)
    hostingView.appearance = appearance
    hostingView.frame = NSRect(origin: .zero, size: windowRect.size)
    window.contentView = hostingView
    window.orderBack(nil)

    for _ in 0..<8 {
      hostingView.layoutSubtreeIfNeeded()
      hostingView.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
    }

    let foundScrollViews = findDescendants(ofType: NSScrollView.self, in: hostingView)
    let foundTextViews = findDescendants(ofType: NSTextView.self, in: hostingView)
    let textView = try #require(foundTextViews.first, "未在 CodeEditorSheet 中找到 NSTextView")
    let scrollView = try #require(foundScrollViews.first, "未在 CodeEditorSheet 中找到 NSScrollView")
    let gutterViews = findDescendants(ofType: CodeLineNumberGutterView.self, in: hostingView)
    let gutterView = try #require(gutterViews.first, "未在 CodeEditorSheet 中找到独立行号槽")

    #expect(scrollView.hasVerticalRuler == false)
    #expect(scrollView.rulersVisible == false)
    #expect(abs(textView.frame.origin.x) < 0.5)
    #expect(abs(scrollView.contentView.bounds.origin.x) < 0.5)

    // 校验左侧独立行号槽在整窗中可见且坐标非零
    let gutterRectInHost = gutterView.convert(gutterView.bounds, to: hostingView)
    #expect(gutterRectInHost.width >= 40)
    #expect(gutterRectInHost.height > 300)

    let textRectInHost = textView.convert(textView.visibleRect, to: hostingView)

    // 直接对整窗 contentView（hostingView）抓图，再分别裁剪出正文与行号槽区域
    let hostBitmap = try #require(
      hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds)
    )
    hostingView.cacheDisplay(in: hostingView.bounds, to: hostBitmap)

    let fullCGImage = try #require(hostBitmap.cgImage)
    let scaleX = CGFloat(fullCGImage.width) / max(hostingView.bounds.width, 1)
    let scaleY = CGFloat(fullCGImage.height) / max(hostingView.bounds.height, 1)

    func cropFromHost(_ appKitRect: NSRect) throws -> CGImage {
      let clipped = appKitRect.intersection(hostingView.bounds)
      let cgY: CGFloat =
        hostingView.isFlipped
        ? clipped.minY * scaleY
        : (hostingView.bounds.height - clipped.maxY) * scaleY
      let pixelRect = CGRect(
        x: floor(clipped.minX * scaleX),
        y: floor(cgY),
        width: floor(clipped.width * scaleX),
        height: floor(clipped.height * scaleY)
      ).intersection(CGRect(x: 0, y: 0, width: fullCGImage.width, height: fullCGImage.height))
      return try #require(fullCGImage.cropping(to: pixelRect))
    }

    // 确认行号槽确实画出了行号与分割线
    let gutterAudit = try auditPixels(
      of: try cropFromHost(gutterRectInHost), appearance: appearance)
    #expect(
      gutterAudit.nonBackgroundPixelCount > 100,
      "左侧行号槽应绘制行号与分割线，实测非背景像素 \(gutterAudit.nonBackgroundPixelCount)"
    )

    // 确认代码正文区域（纯正文，不含左侧行号槽）宽敞且完整渲染多色高亮
    let cropAppKitRect = textRectInHost.intersection(hostingView.bounds)
    #expect(cropAppKitRect.width > 400, "正文裁剪区宽度过小：\(cropAppKitRect)")
    #expect(cropAppKitRect.height > 300, "正文裁剪区高度过小：\(cropAppKitRect)")

    let croppedCGImage = try cropFromHost(cropAppKitRect)
    return try auditPixels(of: croppedCGImage, appearance: appearance)
  }

  private func findDescendants<T: NSView>(ofType type: T.Type, in root: NSView) -> [T] {
    var results: [T] = []
    if let matched = root as? T {
      results.append(matched)
    }
    for child in root.subviews {
      results.append(contentsOf: findDescendants(ofType: type, in: child))
    }
    return results
  }

  private func auditPixels(
    of cgImage: CGImage,
    appearance: NSAppearance
  ) throws -> PixelAuditSummary {
    let width = cgImage.width
    let height = cgImage.height
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
    let srgbSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: &pixels,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: srgbSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    let backgroundSRGB = CodeEditorTextViewFactory.resolveNSColor(
      SubStorePalette.nsCodeBlock,
      for: appearance
    )
    let bgR = Double(backgroundSRGB.redComponent)
    let bgG = Double(backgroundSRGB.greenComponent)
    let bgB = Double(backgroundSRGB.blueComponent)

    var nonBackgroundCount = 0
    var clusterCounts: [String: Int] = [:]

    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let r = Double(pixels[offset]) / 255.0
      let g = Double(pixels[offset + 1]) / 255.0
      let b = Double(pixels[offset + 2]) / 255.0

      let dr = abs(r - bgR)
      let dg = abs(g - bgG)
      let db = abs(b - bgB)
      let maxDiff = max(dr, max(dg, db))
      guard maxDiff > 0.08 else { continue }

      nonBackgroundCount += 1

      guard maxDiff > 0.14 else { continue }
      let maxC = max(r, max(g, b))
      let minC = min(r, min(g, b))
      let delta = maxC - minC
      let sat = maxC > 0 ? delta / maxC : 0

      let bucket: String
      if sat < 0.16 {
        bucket = "neutral"
      } else {
        var hue: Double
        if maxC == r {
          hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
        } else if maxC == g {
          hue = (b - r) / delta + 2.0
        } else {
          hue = (r - g) / delta + 4.0
        }
        hue *= 60.0
        if hue < 0 { hue += 360.0 }

        switch hue {
        case 0..<25, 335...360: bucket = "red"
        case 25..<65: bucket = "orange-amber"
        case 65..<165: bucket = "green"
        case 165..<245: bucket = "blue"
        default: bucket = "purple-violet"
        }
      }
      clusterCounts[bucket, default: 0] += 1
    }

    let significantClusters =
      clusterCounts
      .filter { $0.value >= 20 }
      .sorted { $0.value > $1.value }
      .map { "\($0.key):\($0.value)" }

    return PixelAuditSummary(
      nonBackgroundPixelCount: nonBackgroundCount,
      distinctColorClusterCount: significantClusters.count,
      activeClusterNames: significantClusters
    )
  }

  @Test
  func 全屏代码编辑器点击查找栏展开后输入框与控件像素真实可见() async throws {
    final class Box: @unchecked Sendable {
      var toggleFindBar: (@MainActor () -> Void)?
    }

    struct HostWrapper: View {
      let box: Box
      @State private var text = "# Sample\nmixed-port: 7890\nport: 6152\n"
      @State private var language: SubStoreCodeLanguage = .yaml
      @State private var wrapsLines = true
      @State private var showsFindBar = false

      var body: some View {
        VStack(spacing: 0) {
          Color.clear.frame(height: 52)
          SubStoreCodeEditorView(
            title: "ClashMix-opt.conf",
            text: $text,
            language: $language,
            embedded: true,
            showsToolbar: false,
            allowsLanguageSwitching: true,
            allowsFileImport: true,
            allowsFormatting: true,
            externalWrapsLines: $wrapsLines,
            externalShowsFindBar: $showsFindBar,
            editorAccessibilityIdentifier: "全屏代码编辑器"
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 920, height: 640)
        .onAppear {
          box.toggleFindBar = {
            withAnimation(.snappy(duration: 0.18)) {
              showsFindBar.toggle()
            }
          }
        }
      }
    }

    let box = Box()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    defer { window.close() }

    let host = NSHostingView(rootView: HostWrapper(box: box))
    host.frame = NSRect(x: 0, y: 0, width: 920, height: 640)
    window.contentView = host
    window.orderFrontRegardless()
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(80))

    box.toggleFindBar?()
    try await Task.sleep(for: .milliseconds(320))
    host.layoutSubtreeIfNeeded()
    host.displayIfNeeded()

    // NSHostingView.isFlipped == true，顶部 52..96 即为查找栏真实区域
    let findBarRect = NSRect(x: 0, y: host.isFlipped ? 52 : (640 - 96), width: 920, height: 44)
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: findBarRect))
    host.cacheDisplay(in: findBarRect, to: rep)
    let cgImage = try #require(rep.cgImage)

    let width = cgImage.width
    let height = cgImage.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let srgbSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let ctx = try #require(
      CGContext(
        data: &pixels,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: srgbSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    var darkInkPixels = 0
    var pureWhiteFieldPixels = 0
    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let r = Double(pixels[offset]) / 255.0
      let g = Double(pixels[offset + 1]) / 255.0
      let b = Double(pixels[offset + 2]) / 255.0
      let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
      if lum < 0.72 { darkInkPixels += 1 }
      if lum > 0.985 { pureWhiteFieldPixels += 1 }
    }
    print(
      "[FindBarPixelAudit] flipped=\(host.isFlipped) size=\(width)x\(height) darkInkPixels=\(darkInkPixels) pureWhiteFieldPixels=\(pureWhiteFieldPixels)"
    )
    #expect(darkInkPixels > 150, "查找栏内必须绘制清晰可见的文字/图标像素（实测 \(darkInkPixels)）")
    #expect(pureWhiteFieldPixels > 5_000, "查找栏内必须绘制清晰可见的输入框区域（实测 \(pureWhiteFieldPixels)）")
  }
}
