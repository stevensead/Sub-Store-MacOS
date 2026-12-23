import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 二维码图片生成、剪贴板复制与 `NSSavePanel` 保存 PNG 辅助器。
@MainActor
enum ShareQRCodeExporter {
  /// 生成带纯白静默区（quiet zone）的高清 PNG 数据，避免深色背景扫码失败。
  static func makePNGData(for value: String, scale: CGFloat = 14, quietZone: Int = 28) -> Data? {
    guard let cgImage = QRCodeImage.makeCGImage(for: value, scale: scale) else { return nil }
    let width = cgImage.width + quietZone * 2
    let height = cgImage.height + quietZone * 2
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
      ),
      let context = NSGraphicsContext(bitmapImageRep: rep)
    else {
      return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.setFillColor(NSColor.white.cgColor)
    context.cgContext.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.cgContext.interpolationQuality = .none
    context.cgContext.draw(
      cgImage,
      in: CGRect(
        x: quietZone,
        y: quietZone,
        width: cgImage.width,
        height: cgImage.height
      )
    )
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
  }

  /// 将二维码高清图片复制到 macOS 系统剪贴板。
  @discardableResult
  static func copyImageToPasteboard(for value: String) -> Bool {
    guard let data = makePNGData(for: value), let image = NSImage(data: data) else {
      return false
    }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    return pasteboard.writeObjects([image])
  }

  /// 通过原生 `NSSavePanel` 将二维码保存为 PNG 文件。
  @discardableResult
  static func savePNGWithPanel(for value: String, suggestedName: String) -> URL? {
    guard let data = makePNGData(for: value) else { return nil }
    let sanitized =
      suggestedName
      .replacingOccurrences(of: #"[/\\:\u{0000}-\u{001F}]"#, with: "-", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let baseName = sanitized.isEmpty ? "sub-store-share-qr" : sanitized
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "\(baseName)-qrcode.png"
    panel.title = L10n.tr("保存分享二维码")
    panel.message = L10n.tr("将高清二维码保存为 PNG 图片文件")
    guard panel.runModal() == .OK, let destination = panel.url else { return nil }
    do {
      try data.write(to: destination, options: .atomic)
      return destination
    } catch {
      return nil
    }
  }
}

/// macOS 分享二维码弹窗（高清二维码 + 脱敏/完整链接切换 + 复制链接/复制图片 + `NSSavePanel` 保存 PNG）。
struct ShareQRCodeSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications

  let title: String
  let url: URL

  @State private var revealsFullURL = false

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(L10n.tr("扫码或在代理客户端粘贴公开分享链接"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("完成")) {
          dismiss()
        }
        .buttonStyle(.secondary(.small))
        .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      ScrollView {
        VStack(spacing: 16) {
          VStack(spacing: 14) {
            QRCodeImage(
              value: url.absoluteString,
              maximumDimension: 230,
              accessibilityLabel: L10n.tr("分享二维码")
            )

            VStack(spacing: 8) {
              Text(verbatim: revealsFullURL ? url.absoluteString : redactedURLString)
                .font(SubStoreTypography.code)
                .foregroundStyle(SubStorePalette.ink2)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .lineLimit(4)

              Button {
                withAnimation(.snappy(duration: 0.2)) {
                  revealsFullURL.toggle()
                }
              } label: {
                Label(
                  revealsFullURL ? L10n.tr("隐藏 Token 脱敏显示") : L10n.tr("显示完整分享链接"),
                  systemImage: revealsFullURL ? "eye.slash" : "eye"
                )
              }
              .buttonStyle(.quiet(.small))
            }
          }
          .padding(18)
          .frame(maxWidth: .infinity)
          .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.card)
        }
        .padding(20)
      }
      .background(SubStorePalette.desk)

      FormBottomActionBar {
        Button {
          ClipboardService.copy(url.absoluteString)
          notifications.show(
            title: L10n.tr("分享链接已复制"),
            kind: .success,
            channel: "shares.qrcode.copy"
          )
        } label: {
          Label(L10n.tr("复制链接"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.secondary(.regular))

        Button {
          if ShareQRCodeExporter.copyImageToPasteboard(for: url.absoluteString) {
            notifications.show(
              title: L10n.tr("二维码图片已复制到剪贴板"),
              kind: .success,
              channel: "shares.qrcode.image"
            )
          } else {
            notifications.show(
              title: L10n.tr("二维码图片复制失败"),
              kind: .error,
              channel: "shares.qrcode.image"
            )
          }
        } label: {
          Label(L10n.tr("复制图片"), systemImage: "photo.on.rectangle")
        }
        .buttonStyle(.secondary(.regular))

        Spacer()

        Button {
          if let savedURL = ShareQRCodeExporter.savePNGWithPanel(
            for: url.absoluteString,
            suggestedName: title
          ) {
            notifications.show(
              title: L10n.tr("已保存二维码至 %@", savedURL.lastPathComponent),
              kind: .success,
              channel: "shares.qrcode.save"
            )
          }
        } label: {
          Label(L10n.tr("保存 PNG…"), systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.primary(.regular))
        .accessibilityIdentifier("保存分享二维码PNG")
      }
    }
    .frame(minWidth: 460, idealWidth: 500, minHeight: 500, idealHeight: 540)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 58)
    }
  }

  private var redactedURLString: String {
    SensitiveDataRedactor.redact(url.absoluteString)
  }
}
