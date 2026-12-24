import AppKit
import SwiftUI

extension ToastHostWindowID {
  @MainActor
  init(window: NSWindow) {
    self.init(String(UInt(bitPattern: ObjectIdentifier(window))))
  }
}

/// 底部 Toast 消息负载（支持可选 Undo / 快捷操作与自动消失时长）。
@MainActor
struct SubStoreToast: Identifiable {
  let id: UUID
  let message: String
  var systemImage: String?
  var iconTint: Color
  var actionTitle: String?
  var duration: TimeInterval
  var action: (@MainActor () -> Void)?

  init(
    id: UUID = UUID(),
    message: String,
    systemImage: String? = nil,
    iconTint: Color = SubStorePalette.toastInk,
    actionTitle: String? = nil,
    duration: TimeInterval = 3.2,
    action: (@MainActor () -> Void)? = nil
  ) {
    self.id = id
    self.message = message
    self.systemImage = systemImage
    self.iconTint = iconTint
    self.actionTitle = actionTitle
    self.duration = duration
    self.action = action
  }
}

/// 底部悬浮深色胶囊视觉本体（支持可选前置图标与右侧 44pt 热区操作按钮）。
struct SubStoreToastPill: View {
  var systemImage: String?
  var iconTint: Color = SubStorePalette.toastInk
  var showsProgress = false
  let text: Text
  var actionTitle: Text?
  var action: (() -> Void)?

  var body: some View {
    HStack(spacing: 9) {
      if showsProgress {
        ProgressView()
          .controlSize(.small)
          .tint(SubStorePalette.toastInk)
      } else if let systemImage {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(16, .medium))
          .foregroundStyle(iconTint)
      }

      text
        .font(SubStoreTypography.scaled(14.5, relativeTo: .subheadline))
        .foregroundStyle(SubStorePalette.toastInk)
        .lineLimit(2)
        .truncationMode(.middle)

      if let actionTitle, let action {
        Button(action: action) {
          actionTitle
            .font(SubStoreTypography.scaled(14.5, .semibold, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.onAccent)
        }
        .buttonStyle(.plain)
        .frame(minHeight: SubStoreMetrics.Size.minHitTarget)
        .padding(.leading, 6)
      }
    }
    .padding(.horizontal, 16)
    .frame(minHeight: SubStoreMetrics.Size.minHitTarget)
    .background(SubStorePalette.toast, in: Capsule())
    .shadow(color: SubStorePalette.toastShadow, radius: 15, y: 12)
    .padding(.horizontal, 24)
  }
}

/// 底部统一 Toast 视图：自动消失、支持 Undo/自定义动作、自动播报 VoiceOver。
struct SubStoreToastView: View {
  let toast: SubStoreToast
  var showsProgress = false
  var autoDismiss = true
  var shouldAnnounce: (@MainActor () -> Bool)? = nil
  let dismiss: @MainActor () -> Void

  private var resolvedActionTitle: Text? {
    if let title = toast.actionTitle {
      return Text(verbatim: title)
    }
    return toast.action != nil ? Text(L10n.tr("撤销")) : nil
  }

  var body: some View {
    SubStoreToastPill(
      systemImage: toast.systemImage,
      iconTint: toast.iconTint,
      showsProgress: showsProgress,
      text: Text(verbatim: toast.message),
      actionTitle: resolvedActionTitle,
      action: toast.action.map { perform in
        {
          perform()
          dismiss()
        }
      }
    )
    .accessibilityElement(children: .contain)
    .modifier(
      ToastAccessibilityActionModifier(title: resolvedActionTitle) {
        toast.action?()
        dismiss()
      }
    )
    .task(id: toast.id) {
      if shouldAnnounce?() ?? true {
        AccessibilityNotification.Announcement(toast.message).post()
      }
      guard autoDismiss else { return }
      let delay = max(0.5, toast.duration)
      do {
        try await Task.sleep(for: .seconds(delay))
        dismiss()
      } catch {
        // 已被取消或替换新 Toast，不再重复关闭。
      }
    }
  }
}

/// 挂载于窗口或模态弹窗底部的全局 Toast 宿主，直接消费 `AppNotificationCenter`。
/// 通过活跃宿主栈 + `NSWindow` 焦点探针保证任意时刻全应用仅由唯一顶层活跃宿主渲染与播报。
struct SubStoreToastHost: View {
  @Environment(AppNotificationCenter.self) private var notifications
  var bottomPadding: CGFloat? = nil

  @State private var hostID = UUID()
  @State private var isMounted = false
  @State private var appearanceToken = 0

  private var isActiveHost: Bool {
    notifications.isActiveHost(hostID)
  }

  var body: some View {
    ZStack(alignment: .bottom) {
      ToastHostWindowObserver(
        hostID: hostID,
        notifications: notifications,
        isMounted: isMounted,
        appearanceToken: appearanceToken
      )
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)

      if isActiveHost {
        Group {
          if let notification = notifications.current {
            toastContent(for: notification)
          }
        }
        .animation(.snappy, value: notifications.current?.id)
      }
    }
    .transaction { transaction in
      // 宿主失活切换时直接移除，避免弹窗打开或切换焦点期间在旧宿主上残留退出动画重影。
      if !isActiveHost {
        transaction.disablesAnimations = true
      }
    }
    .onAppear {
      isMounted = true
      notifications.registerHost(hostID)
      appearanceToken &+= 1
    }
    .onDisappear {
      isMounted = false
      notifications.unregisterHost(hostID)
    }
  }

  @ViewBuilder
  private func toastContent(for notification: AppNotification) -> some View {
    let message =
      if let content = notification.content, !content.isEmpty {
        "\(notification.title)：\(content)"
      } else {
        notification.title
      }
    let toast = SubStoreToast(
      id: notification.id,
      message: message,
      systemImage: icon(for: notification.kind),
      iconTint: tint(for: notification.kind),
      actionTitle: notification.actionTitle,
      duration: notification.duration ?? 3.2,
      action: notification.action
    )

    SubStoreToastView(
      toast: toast,
      showsProgress: notification.kind == .progress,
      autoDismiss: false,
      shouldAnnounce: {
        notifications.consumeAnnouncementPermission(for: notification.id)
      }
    ) {
      notifications.dismissCurrent()
    }
    .accessibilityIdentifier("全局通知")
    .onTapGesture {
      if notification.action == nil {
        notifications.dismissCurrent()
      }
    }
    .gesture(
      DragGesture(minimumDistance: 16)
        .onEnded { value in
          if value.translation.height > 18 {
            notifications.dismissCurrent()
          }
        }
    )
    .padding(.bottom, bottomPadding ?? 24)
    .transition(.move(edge: .bottom).combined(with: .opacity))
    .id(notification.id)
  }

  private func icon(for kind: AppNotification.Kind) -> String? {
    switch kind {
    case .information: "info.circle.fill"
    case .success: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .error: "xmark.octagon.fill"
    case .progress: nil
    }
  }

  private func tint(for kind: AppNotification.Kind) -> Color {
    switch kind {
    case .information, .progress: SubStorePalette.toastInk
    case .success: SubStorePalette.ok
    case .warning: SubStorePalette.attentionDot
    case .error: SubStorePalette.dangerStrong
    }
  }
}

/// 轻量 `NSWindow` 焦点探针：为每个 `SubStoreToastHost` 绑定其真实窗口与根窗口（Sheet 链），
/// 并监听 `didBecomeKeyNotification` / `willCloseNotification` 驱动多窗口活跃宿主切换。
private struct ToastHostWindowObserver: NSViewRepresentable {
  let hostID: UUID
  let notifications: AppNotificationCenter
  let isMounted: Bool
  let appearanceToken: Int

  func makeNSView(context: Context) -> ToastHostWindowObserverNSView {
    let view = ToastHostWindowObserverNSView()
    view.hostID = hostID
    view.notifications = notifications
    view.isMounted = isMounted
    view.lastSyncedToken = appearanceToken
    return view
  }

  func updateNSView(_ nsView: ToastHostWindowObserverNSView, context: Context) {
    let contextChanged =
      nsView.hostID != hostID
      || nsView.notifications !== notifications
      || nsView.lastSyncedToken != appearanceToken
    nsView.hostID = hostID
    nsView.notifications = notifications
    nsView.isMounted = isMounted
    if contextChanged {
      nsView.lastSyncedToken = appearanceToken
      nsView.scheduleWindowSync(registerIfMissing: false)
    }
  }
}

private final class ToastHostWindowObserverNSView: NSView {
  var hostID = UUID()
  weak var notifications: AppNotificationCenter?
  var isMounted = false
  var lastSyncedToken = 0

  private weak var observedWindow: NSWindow?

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
    scheduleWindowSync(registerIfMissing: false)
  }

  func scheduleWindowSync(registerIfMissing: Bool) {
    guard let targetWindow = window else { return }
    DispatchQueue.main.async { [weak self, weak targetWindow] in
      guard let self,
        self.isMounted,
        let targetWindow,
        self.window === targetWindow,
        let notifications = self.notifications
      else { return }
      let windowID = ToastHostWindowID(window: targetWindow)
      let rootWindowID = ToastHostWindowID(window: Self.rootWindow(for: targetWindow))
      notifications.updateHostWindow(
        self.hostID,
        windowID: windowID,
        rootWindowID: rootWindowID,
        isKeyWindow: targetWindow.isKeyWindow,
        registerIfMissing: registerIfMissing
      )
    }
  }

  private func startObservingWindowIfNeeded() {
    guard let window, observedWindow !== window else { return }
    stopObservingWindow()
    observedWindow = window

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleWindowDidBecomeKey),
      name: NSWindow.didBecomeKeyNotification,
      object: window
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleWindowWillClose),
      name: NSWindow.willCloseNotification,
      object: window
    )
  }

  private func stopObservingWindow() {
    if let observedWindow {
      NotificationCenter.default.removeObserver(self, name: nil, object: observedWindow)
    }
    observedWindow = nil
  }

  @objc
  private func handleWindowDidBecomeKey(_ notification: Notification) {
    guard let targetWindow = observedWindow, targetWindow === window else { return }
    DispatchQueue.main.async { [weak self, weak targetWindow] in
      guard let self,
        let targetWindow,
        self.window === targetWindow,
        targetWindow.isKeyWindow,
        let notifications = self.notifications
      else { return }
      let windowID = ToastHostWindowID(window: targetWindow)
      let rootWindowID = ToastHostWindowID(window: Self.rootWindow(for: targetWindow))
      if self.isMounted {
        notifications.updateHostWindow(
          self.hostID,
          windowID: windowID,
          rootWindowID: rootWindowID,
          isKeyWindow: true,
          registerIfMissing: true
        )
      }
      notifications.setFocusedWindow(windowID, rootWindowID: rootWindowID)
    }
  }

  @objc
  private func handleWindowWillClose(_ notification: Notification) {
    guard let closingWindow = observedWindow else { return }
    let windowID = ToastHostWindowID(window: closingWindow)
    DispatchQueue.main.async { [weak notifications = self.notifications] in
      notifications?.handleWindowWillClose(windowID)
    }
  }

  private static func rootWindow(for window: NSWindow) -> NSWindow {
    var current = window
    var depth = 0
    while let parent = current.sheetParent, depth < 16 {
      current = parent
      depth += 1
    }
    return current
  }
}

private struct ToastAccessibilityActionModifier: ViewModifier {
  let title: Text?
  let perform: () -> Void

  @ViewBuilder
  func body(content: Content) -> some View {
    if let title {
      content.accessibilityAction(named: title, perform)
    } else {
      content
    }
  }
}
