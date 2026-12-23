import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// 无插值锐利二维码视图：自带纯白静默区（quiet zone），在浅色与深色模式下均可快速扫码识别。
struct QRCodeImage: View {
  let value: String
  let maximumDimension: CGFloat
  let accessibilityLabel: String

  static let defaultScale: CGFloat = 12
  private static let context = CIContext()

  var body: some View {
    if let cgImage = Self.makeCGImage(for: value, scale: Self.defaultScale) {
      let nsImage = NSImage(
        cgImage: cgImage,
        size: NSSize(width: cgImage.width, height: cgImage.height)
      )
      Image(nsImage: nsImage)
        .interpolation(.none)
        .resizable()
        .scaledToFit()
        .frame(maxWidth: maximumDimension, maxHeight: maximumDimension)
        .padding(DesignToken.Spacing.large)
        .background(
          Color.white,
          in: RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous)
        )
        .overlay(
          RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous)
            .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
        )
        .accessibilityLabel(accessibilityLabel)
    } else {
      ContentUnavailableView(
        L10n.tr("二维码生成失败"),
        systemImage: "qrcode",
        description: Text(L10n.tr("仍可复制原始内容。"))
      )
    }
  }

  /// 返回原始未缩放 QR 矩阵范围（供测试核验缩放倍数）。
  static func matrixExtent(for value: String) -> CGRect? {
    guard !value.isEmpty else { return nil }
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(value.utf8)
    filter.correctionLevel = "M"
    return filter.outputImage?.extent
  }

  /// 生成按指定整数倍放大的完整锐利 `CGImage`，严格使用 `scaled.extent` 避免局部裁切。
  static func makeCGImage(for value: String, scale: CGFloat = defaultScale) -> CGImage? {
    guard !value.isEmpty, scale > 0 else { return nil }
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(value.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    return Self.context.createCGImage(scaled, from: scaled.extent)
  }
}
