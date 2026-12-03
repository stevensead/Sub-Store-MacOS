import AppKit
import SwiftUI

/// AppKit 窗口配置器：在 `NSWindow` 挂载瞬间兜底硬锁最小尺寸与透明一体化标题栏，
/// 拖动缩放过程中零阻塞、零重复赋值，并在拖拽结束后兜底复核最小尺寸。
struct MacWindowMinSizeEnforcer: NSViewRepresentable {
  let minSize: NSSize
  var configuresTransparentTitleBar = true

  func makeNSView(context: Context) -> WindowEnforcerNSView {
    let view = WindowEnforcerNSView()
    view.targetMinSize = minSize
    view.configuresTransparentTitleBar = configuresTransparentTitleBar
    return view
  }

  func updateNSView(_ nsView: WindowEnforcerNSView, context: Context) {
    let changed =
      nsView.targetMinSize != minSize
      || nsView.configuresTransparentTitleBar != configuresTransparentTitleBar
    nsView.targetMinSize = minSize
    nsView.configuresTransparentTitleBar = configuresTransparentTitleBar
    if changed {
      nsView.applyWindowConstraintsIfNeeded()
    }
  }

  /// 对指定 `NSWindow` 应用最小尺寸硬锁与透明标题栏融合配置（同步暴露给单元测试验证）。
  @MainActor
  static func apply(
    to window: NSWindow,
    minSize: NSSize,
    configuresTransparentTitleBar: Bool = true
  ) {
    if configuresTransparentTitleBar {
      if window.titleVisibility != .hidden {
        window.titleVisibility = .hidden
      }
      if !window.titlebarAppearsTransparent {
        window.titlebarAppearsTransparent = true
      }
      if !window.styleMask.contains(.fullSizeContentView) {
        window.styleMask.insert(.fullSizeContentView)
      }
      if window.isMovableByWindowBackground {
        window.isMovableByWindowBackground = false
      }
    }

    if window.minSize.width < minSize.width - 0.5 || window.minSize.height < minSize.height - 0.5 {
      window.minSize = NSSize(
        width: max(window.minSize.width, minSize.width),
        height: max(window.minSize.height, minSize.height)
      )
    }

    if window.contentMinSize.width < minSize.width - 0.5
      || window.contentMinSize.height < minSize.height - 0.5
    {
      window.contentMinSize = NSSize(
        width: max(window.contentMinSize.width, minSize.width),
        height: max(window.contentMinSize.height, minSize.height)
      )
    }

    guard !window.inLiveResize else { return }
    let currentSize = window.frame.size
    if currentSize.width < minSize.width - 0.5 || currentSize.height < minSize.height - 0.5 {
      var adjustedFrame = window.frame
      adjustedFrame.size.width = max(currentSize.width, minSize.width)
      adjustedFrame.size.height = max(currentSize.height, minSize.height)
      window.setFrame(adjustedFrame, display: true)
    }
  }
}

final class WindowEnforcerNSView: NSView {
  var targetMinSize = NSSize(
    width: SubStoreMetrics.Shell.minWindowWidth,
    height: SubStoreMetrics.Shell.minWindowHeight
  )
  var configuresTransparentTitleBar = true

  private weak var observedWindow: NSWindow?
  private var minSizeObservation: NSKeyValueObservation?
  private var contentMinSizeObservation: NSKeyValueObservation?
  private var isEnforcing = false

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    if observedWindow !== newWindow {
      stopObservingWindow()
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    startObservingWindowIfNeeded()
    applyWindowConstraintsIfNeeded()
  }

  func applyWindowConstraintsIfNeeded() {
    guard !isEnforcing, let window else { return }
    isEnforcing = true
    defer { isEnforcing = false }
    MacWindowMinSizeEnforcer.apply(
      to: window,
      minSize: targetMinSize,
      configuresTransparentTitleBar: configuresTransparentTitleBar
    )
  }

  private func startObservingWindowIfNeeded() {
    guard let window, observedWindow !== window else { return }
    stopObservingWindow()
    observedWindow = window
    // 仅在拖拽缩放结束与成为主窗时兜底复核，拖动过程中 0 阻塞
    let names: [Notification.Name] = [
      NSWindow.didEndLiveResizeNotification,
      NSWindow.didBecomeMainNotification,
    ]
    for name in names {
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(handleWindowConstraintNotification),
        name: name,
        object: window
      )
    }
    // 仅当 SwiftUI NSHostingView 将 minSize / contentMinSize 压低到目标阈值以下时才补写
    minSizeObservation = window.observe(\.minSize, options: [.new]) { [weak self] win, _ in
      MainActor.assumeIsolated {
        guard let self, !self.isEnforcing else { return }
        if win.minSize.width < self.targetMinSize.width - 0.5
          || win.minSize.height < self.targetMinSize.height - 0.5
        {
          self.applyWindowConstraintsIfNeeded()
        }
      }
    }
    contentMinSizeObservation = window.observe(\.contentMinSize, options: [.new]) {
      [weak self] win, _ in
      MainActor.assumeIsolated {
        guard let self, !self.isEnforcing else { return }
        if win.contentMinSize.width < self.targetMinSize.width - 0.5
          || win.contentMinSize.height < self.targetMinSize.height - 0.5
        {
          self.applyWindowConstraintsIfNeeded()
        }
      }
    }
  }

  private func stopObservingWindow() {
    minSizeObservation?.invalidate()
    minSizeObservation = nil
    contentMinSizeObservation?.invalidate()
    contentMinSizeObservation = nil
    if let observedWindow {
      NotificationCenter.default.removeObserver(self, name: nil, object: observedWindow)
    }
    observedWindow = nil
  }

  @objc
  private func handleWindowConstraintNotification(_ notification: Notification) {
    applyWindowConstraintsIfNeeded()
  }
}

/// 顶栏空白区域拖拽热区：在 `.windowStyle(.hiddenTitleBar)` 下提供与原生标题栏一致的拖动与双击缩放手感，
/// 同时不会拦截同层或上层按钮、搜索框与列表交互。
struct MacWindowDragRegion: NSViewRepresentable {
  func makeNSView(context: Context) -> WindowDragRegionNSView {
    WindowDragRegionNSView()
  }

  func updateNSView(_ nsView: WindowDragRegionNSView, context: Context) {}
}

final class WindowDragRegionNSView: NSView {
  override var mouseDownCanMoveWindow: Bool { true }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      window?.performZoom(nil)
      return
    }
    window?.performDrag(with: event)
  }
}
