#!/usr/bin/env swift
// 生成 SubStoreMac DMG 窗口的 1x (660x420) 与 2x (1320x840) Retina PNG 背景图。
// 用法：swift Scripts/make-dmg-bg.swift <out-1x.png> <out-2x.png>

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: make-dmg-bg.swift <out-1x.png> <out-2x.png>\n", stderr)
    exit(2)
}

let out1x = CommandLine.arguments[1]
let out2x = CommandLine.arguments[2]

let logicalWidth: CGFloat = 660
let logicalHeight: CGFloat = 420

func srgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func renderBackground(scale: Int, outputPath: String) throws {
    let pxW = Int(logicalWidth) * scale
    let pxH = Int(logicalHeight) * scale

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "make-dmg-bg", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate bitmap"])
    }
    // 声明逻辑点尺寸，使 AppKit 以 1x 或 2x 比例清晰绘制。
    rep.size = NSSize(width: logicalWidth, height: logicalHeight)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "make-dmg-bg", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create NSGraphicsContext"])
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.shouldAntialias = true
    ctx.imageInterpolation = .high

    let cg = ctx.cgContext

    // 将 Finder 顶部向下的 Y 坐标转换为 CoreGraphics 底部向上的 Y 坐标。
    func yFromTop(_ topY: CGFloat) -> CGFloat {
        logicalHeight - topY
    }

    // 1. 中性极简双段色调背景
    // 上半区 (0..226): #F5F4EE，下半区 (226..420): #EAEAE2
    let splitFromTop: CGFloat = 226
    let splitCGY = yFromTop(splitFromTop) // 194pt

    cg.setFillColor(srgb(0xF5F4EE).cgColor)
    cg.fill(CGRect(x: 0, y: splitCGY, width: logicalWidth, height: logicalHeight - splitCGY))

    cg.setFillColor(srgb(0xEAEAE2).cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: logicalWidth, height: splitCGY))

    // 物理像素对齐的 1px 分割线，位于 topY = 226 (#DEDDD4)
    let hairlineHeight: CGFloat = 1.0 / CGFloat(scale)
    cg.setFillColor(srgb(0xDEDDD4).cgColor)
    cg.fill(CGRect(x: 0, y: splitCGY, width: logicalWidth, height: hairlineHeight))

    // 2. 三段渐变向右引导箭头 (>>>)，居中对齐于 (330, 148)（cgY = 272）
    let chevronCenterX: CGFloat = logicalWidth / 2.0 // 330
    let chevronCenterY: CGFloat = yFromTop(148)      // 272
    let chevronHalfH: CGFloat = 12.5
    let chevronHalfW: CGFloat = 5.25 // 单个箭头水平跨度 = 10.5pt
    let chevronSpacing: CGFloat = 20.0
    let chevronColors: [UInt32] = [0xBCBBB4, 0x7A7973, 0x1E1E1C]

    cg.setLineWidth(2.6)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    for (idx, hex) in chevronColors.enumerated() {
        let offset = CGFloat(idx - 1) * chevronSpacing
        let cx = chevronCenterX + offset
        let leftX = cx - chevronHalfW
        let tipX = cx + chevronHalfW

        cg.beginPath()
        cg.move(to: CGPoint(x: leftX, y: chevronCenterY + chevronHalfH))
        cg.addLine(to: CGPoint(x: tipX, y: chevronCenterY))
        cg.addLine(to: CGPoint(x: leftX, y: chevronCenterY - chevronHalfH))
        cg.setStrokeColor(srgb(hex).cgColor)
        cg.strokePath()
    }

    NSGraphicsContext.restoreGraphicsState()

    guard let cgImage = rep.cgImage else {
        throw NSError(domain: "make-dmg-bg", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to extract CGImage"])
    }
    let url = URL(fileURLWithPath: outputPath)
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "make-dmg-bg", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
    }
    let dpi = 72 * scale
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
    ]
    CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "make-dmg-bg", code: 5, userInfo: [NSLocalizedDescriptionKey: "Failed to write PNG"])
    }
}

do {
    try renderBackground(scale: 1, outputPath: out1x)
    try renderBackground(scale: 2, outputPath: out2x)
} catch {
    fputs("make-dmg-bg: \(error.localizedDescription)\n", stderr)
    exit(1)
}
