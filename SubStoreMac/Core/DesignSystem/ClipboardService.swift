import AppKit
import Foundation

/// 剪贴板底层读写协议（支持单测注入隔离剪贴板，避免污染系统 `NSPasteboard.general`）。
@MainActor
protocol ClipboardBacking {
  func writeString(_ value: String)
  func readString() -> String?
  func clear()
}

/// 基于 `NSPasteboard` 的默认剪贴板后端实现。
@MainActor
struct NSPasteboardBacking: ClipboardBacking {
  let pasteboard: NSPasteboard

  init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
  }

  func writeString(_ value: String) {
    pasteboard.clearContents()
    pasteboard.setString(value, forType: .string)
  }

  func readString() -> String? {
    pasteboard.string(forType: .string)
  }

  func clear() {
    pasteboard.clearContents()
  }
}

/// macOS 全局剪贴板服务：封装 `NSPasteboard.general`，供导出链接、代码复制、密钥复制复用。
@MainActor
struct ClipboardService {
  static let shared = ClipboardService()

  private let backing: any ClipboardBacking

  init(backing: any ClipboardBacking = NSPasteboardBacking()) {
    self.backing = backing
  }

  init(pasteboard: NSPasteboard) {
    self.backing = NSPasteboardBacking(pasteboard: pasteboard)
  }

  func copy(_ string: String) {
    backing.writeString(string)
  }

  func string() -> String? {
    backing.readString()
  }

  func clear() {
    backing.clear()
  }

  static func copy(_ string: String) {
    shared.copy(string)
  }

  static func currentString() -> String? {
    shared.string()
  }
}
