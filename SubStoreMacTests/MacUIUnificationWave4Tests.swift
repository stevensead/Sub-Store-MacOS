import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct MacUIUnificationWave4Tests {
  // MARK: - 1. HorizontalProgressBarShape 零 GeometryReader 渲染测试

  @Test
  func horizontalProgressBarShape在标准比例与越界值下精确缩放并夹紧() {
    let rect = CGRect(x: 12, y: 8, width: 300, height: 100)

    let zeroPath = HorizontalProgressBarShape(progress: 0.0).path(in: rect)
    #expect(zeroPath.isEmpty)
    #expect(zeroPath.boundingRect.width == 0)

    let partialPath = HorizontalProgressBarShape(progress: 0.35).path(in: rect)
    #expect(abs(partialPath.boundingRect.minX - rect.minX) < 0.001)
    #expect(abs(partialPath.boundingRect.minY - rect.minY) < 0.001)
    #expect(abs(partialPath.boundingRect.width - 105) < 0.001)
    #expect(abs(partialPath.boundingRect.height - rect.height) < 0.001)

    let fullPath = HorizontalProgressBarShape(progress: 1.0).path(in: rect)
    #expect(abs(fullPath.boundingRect.width - rect.width) < 0.001)
    #expect(abs(fullPath.boundingRect.height - rect.height) < 0.001)

    let negativePath = HorizontalProgressBarShape(progress: -0.2).path(in: rect)
    #expect(negativePath.isEmpty)
    #expect(negativePath.boundingRect.width == 0)

    let overflowPath = HorizontalProgressBarShape(progress: 1.5).path(in: rect)
    #expect(abs(overflowPath.boundingRect.width - rect.width) < 0.001)

    let nanPath = HorizontalProgressBarShape(progress: .nan).path(in: rect)
    #expect(nanPath.isEmpty)
    #expect(nanPath.boundingRect.width == 0)

    var animated = HorizontalProgressBarShape(progress: 0.25)
    animated.animatableData = 0.75
    #expect(animated.progress == 0.75)
    #expect(abs(animated.path(in: rect).boundingRect.width - 225) < 0.001)
  }

  @Test
  func horizontalProgressBarShape可离屏无异常渲染() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 96),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let host = NSHostingView(
      rootView: ZStack(alignment: .leading) {
        SubStorePalette.progressCardBase
        HorizontalProgressBarShape(progress: 0.5)
          .fill(SubStorePalette.progressFillOk)
      }
      .frame(width: 320, height: 96)
    )
    host.frame = NSRect(x: 0, y: 0, width: 320, height: 96)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    host.displayIfNeeded()

    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    #expect(rep.pixelsWide >= 320)
    #expect(rep.pixelsHigh >= 96)
  }

  // MARK: - 2. 紧凑网格参数与不裁剪测试

  @Test
  func 紧凑网格常量与宽屏无4列上限不溢出契约准确() {
    #expect(SubStoreAdaptiveCardGridLayout.minCardWidth == 290)
    #expect(SubStoreAdaptiveCardGridLayout.maxCardWidth == 380)
    #expect(SubStoreAdaptiveCardGridLayout.columnSpacing == 10)
    #expect(SubStoreAdaptiveCardGridLayout.rowSpacing == 10)
    #expect(SubStoreAdaptiveCardGridLayout.horizontalPadding == 16)

    // 最小主浮卡宽度 724pt：2 列且严格不溢出裁剪
    let minSheet = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 724)
    #expect(minSheet.contentWidth == 692)
    #expect(minSheet.columnCount == 2)
    #expect(minSheet.resolvedCardWidth == 341)
    #expect(minSheet.minimumTotalGridWidth <= minSheet.contentWidth + 0.001)

    // 常规 936pt 主内容区（1180pt 窗宽）：精致 3 列
    let regular = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 936)
    #expect(regular.contentWidth == 904)
    #expect(regular.columnCount == 3)
    #expect(regular.resolvedCardWidth >= 290 && regular.resolvedCardWidth <= 380)
    #expect(regular.minimumTotalGridWidth <= regular.contentWidth + 0.001)

    // 宽屏 1440pt：4 列且单卡受 380pt 上限约束
    let wide = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 1440)
    #expect(wide.contentWidth == 1408)
    #expect(wide.columnCount == 4)
    #expect(wide.resolvedCardWidth <= 380)
    #expect(wide.minimumTotalGridWidth <= wide.contentWidth + 0.001)

    // 全屏宽屏 1920pt / 2560pt（含扣减侧栏后的主浮卡宽）：自动 5 / 6 / 7+ 列且单卡始终 <= 380pt
    let sheet1920 = SubStoreMetrics.Shell.mainSheetWidth(
      forWindowWidth: 1920,
      sidebarCollapsed: false
    )
    let layout1920 = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: sheet1920)
    #expect(layout1920.columnCount >= 5)
    #expect(layout1920.resolvedCardWidth <= 380)

    let sheet2560 = SubStoreMetrics.Shell.mainSheetWidth(
      forWindowWidth: 2560,
      sidebarCollapsed: false
    )
    let layout2560 = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: sheet2560)
    #expect(layout2560.columnCount >= 7)
    #expect(layout2560.resolvedCardWidth <= 380)

    // 极端窄宽与超宽边界也绝不出现总宽超限裁切
    for width in [CGFloat(200), 300, 480, 621, 622, 724, 936, 944, 1204, 1440, 1920, 2560] {
      let grid = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: width)
      #expect(grid.minimumTotalGridWidth <= grid.contentWidth + 0.001)
      #expect(grid.resolvedCardWidth <= SubStoreAdaptiveCardGridLayout.maxCardWidth + 0.001)
      let resolvedTotal =
        CGFloat(grid.columnCount) * grid.resolvedCardWidth
        + CGFloat(max(0, grid.columnCount - 1)) * SubStoreAdaptiveCardGridLayout.columnSpacing
      #expect(resolvedTotal <= grid.contentWidth + 0.001)
    }
  }

  // MARK: - 3. ResourceIcon 后台缩略图降采样与失败缓存测试

  @Test
  func resourceIconDecoder可将大图降采样至128px以内且SVG跳过并缓存失败URL() throws {
    let largePNG = try makeSolidPNGData(width: 512, height: 512)
    let thumbnail = try #require(
      ResourceIconURLNormalizer.decodeThumbnailCGImage(from: largePNG, maxPixelSize: 128)
    )
    #expect(thumbnail.width > 0 && thumbnail.width <= 128)
    #expect(thumbnail.height > 0 && thumbnail.height <= 128)

    #expect(ResourceIconURLNormalizer.decodeThumbnailCGImage(from: Data()) == nil)
    #expect(
      ResourceIconURLNormalizer.decodeThumbnailCGImage(from: Data("not-an-image".utf8)) == nil
    )

    // SVG 文本应快速识别跳过 CGImageSource，避免刷屏错误
    let svgData = Data(
      #"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"></svg>"#.utf8
    )
    #expect(ResourceIconURLNormalizer.isLikelySVGData(svgData) == true)
    #expect(ResourceIconURLNormalizer.decodeThumbnailCGImage(from: svgData) == nil)
    #expect(ResourceIconURLNormalizer.decodeFallbackNSImage(from: Data("invalid".utf8)) == nil)

    // 失败 URL 缓存后再次读取立刻命中失败态，存入有效图片后自动清除失败标记
    let url = try #require(URL(string: "https://example.com/broken-icon.svg"))
    let cache = ResourceIconMemoryCache.shared
    cache.clearAllForTesting()
    defer { cache.clearAllForTesting() }

    #expect(cache.isFailed(for: url) == false)
    cache.markFailed(for: url)
    #expect(cache.isFailed(for: url) == true)

    let validImage = try #require(ResourceIconURLNormalizer.decodeFallbackNSImage(from: largePNG))
    cache.store(validImage, for: url)
    #expect(cache.isFailed(for: url) == false)
    #expect(cache.image(for: url) != nil)
  }

  private func makeSolidPNGData(width: Int, height: Int) throws -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    let context = try #require(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
      )
    )
    context.setFillColor(NSColor.systemBlue.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let cgImage = try #require(context.makeImage())
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return try #require(rep.representation(using: .png, properties: [:]))
  }
}
