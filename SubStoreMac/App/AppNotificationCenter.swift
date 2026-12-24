import Foundation
import Observation

struct AppNotification: Identifiable, Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case information
    case success
    case warning
    case error
    case progress
  }

  let id: UUID
  let title: String
  let content: String?
  let kind: Kind
  let duration: TimeInterval?
  let channel: String?
  let actionTitle: String?
  let action: (@MainActor @Sendable () -> Void)?

  init(
    id: UUID = UUID(),
    title: String,
    content: String? = nil,
    kind: Kind = .information,
    duration: TimeInterval? = nil,
    channel: String? = nil,
    actionTitle: String? = nil,
    action: (@MainActor @Sendable () -> Void)? = nil
  ) {
    self.id = id
    self.title = title
    self.content = content
    self.kind = kind
    self.duration = duration
    self.channel = channel
    self.actionTitle = actionTitle
    self.action = action
  }

  static func == (lhs: AppNotification, rhs: AppNotification) -> Bool {
    lhs.id == rhs.id
      && lhs.title == rhs.title
      && lhs.content == rhs.content
      && lhs.kind == rhs.kind
      && lhs.duration == rhs.duration
      && lhs.channel == rhs.channel
      && lhs.actionTitle == rhs.actionTitle
      && (lhs.action != nil) == (rhs.action != nil)
  }
}

/// Toast 宿主所属窗口的轻量抽象标识（解耦 AppKit `NSWindow`，便于单元测试确定性验证）。
struct ToastHostWindowID: Hashable, Sendable {
  let rawValue: String

  init(_ rawValue: String) {
    self.rawValue = rawValue
  }
}

@MainActor
@Observable
final class AppNotificationCenter {
  private struct ToastHostEntry: Equatable {
    let id: UUID
    var windowID: ToastHostWindowID?
    var rootWindowID: ToastHostWindowID?

    var effectiveRootWindowID: ToastHostWindowID? {
      rootWindowID ?? windowID
    }
  }

  private(set) var current: AppNotification?
  private(set) var pending: [AppNotification] = []
  /// 当前唯一允许渲染 Toast 与播报 VoiceOver 的活跃宿主 ID。
  private(set) var activeHostID: UUID?

  @ObservationIgnored private var dismissalTask: Task<Void, Never>?
  @ObservationIgnored private let defaultDuration: TimeInterval
  @ObservationIgnored private let minimumDuration: TimeInterval
  @ObservationIgnored private let maximumDuration: TimeInterval
  @ObservationIgnored private var registeredHosts: [ToastHostEntry] = []
  @ObservationIgnored private var focusedWindowID: ToastHostWindowID?
  @ObservationIgnored private var focusedRootWindowID: ToastHostWindowID?
  @ObservationIgnored private var lastAnnouncedNotificationID: UUID?

  init(
    defaultDuration: TimeInterval = 2.8,
    minimumDuration: TimeInterval = 0.8,
    maximumDuration: TimeInterval = 10
  ) {
    self.defaultDuration = defaultDuration
    self.minimumDuration = minimumDuration
    self.maximumDuration = maximumDuration
  }

  func show(
    title: String?,
    content: String? = nil,
    kind: AppNotification.Kind = .information,
    duration: TimeInterval? = nil,
    channel: String? = nil,
    actionTitle: String? = nil,
    action: (@MainActor @Sendable () -> Void)? = nil
  ) {
    let fallbackTitle = kind == .error ? L10n.tr("操作失败") : L10n.tr("通知")
    let safeTitle = normalized(title) ?? fallbackTitle
    let safeContent = normalized(content)
    let safeActionTitle = normalized(actionTitle) ?? (action != nil ? L10n.tr("撤销") : nil)
    let defaultForAction: TimeInterval? = (duration == nil && action != nil) ? 4.2 : duration
    let resolvedDuration = resolvedDuration(kind: kind, requested: defaultForAction)
    let notification = AppNotification(
      title: safeTitle,
      content: safeContent,
      kind: kind,
      duration: resolvedDuration,
      channel: channel,
      actionTitle: safeActionTitle,
      action: action
    )

    if let channel, current?.channel == channel {
      present(notification)
      return
    }
    if let channel,
      let index = pending.firstIndex(where: { $0.channel == channel })
    {
      pending[index] = notification
      return
    }
    guard current == nil else {
      pending.append(notification)
      return
    }
    present(notification)
  }

  func update<State: AppNotificationState>(_ state: State, channel: String) {
    guard let notification = state.appNotification else {
      dismiss(channel: channel)
      return
    }
    show(
      title: notification.title,
      kind: notification.kind,
      channel: channel
    )
  }

  func dismissCurrent() {
    guard let current else { return }
    dismiss(id: current.id)
  }

  func dismiss(channel: String) {
    pending.removeAll { $0.channel == channel }
    guard current?.channel == channel else { return }
    dismissCurrent()
  }

  func clearAll() {
    dismissalTask?.cancel()
    dismissalTask = nil
    current = nil
    pending.removeAll()
    lastAnnouncedNotificationID = nil
  }

  // MARK: - 活跃 Toast 宿主栈与多窗口焦点感知

  /// 判断指定宿主是否为当前唯一允许渲染的活跃宿主。
  func isActiveHost(_ hostID: UUID) -> Bool {
    activeHostID == hostID
  }

  /// 注册 Toast 宿主（新注册压入 LIFO 栈顶；重复注册同一 ID 仅更新窗口信息而不改变栈序）。
  func registerHost(
    _ hostID: UUID,
    windowID: ToastHostWindowID? = nil,
    rootWindowID: ToastHostWindowID? = nil,
    isKeyWindow: Bool = false
  ) {
    let resolvedRootID = rootWindowID ?? windowID
    if let index = registeredHosts.firstIndex(where: { $0.id == hostID }) {
      if let windowID {
        registeredHosts[index].windowID = windowID
        registeredHosts[index].rootWindowID = resolvedRootID
      } else if let rootWindowID {
        registeredHosts[index].rootWindowID = rootWindowID
      }
    } else {
      registeredHosts.append(
        ToastHostEntry(
          id: hostID,
          windowID: windowID,
          rootWindowID: resolvedRootID
        )
      )
    }

    if isKeyWindow, let windowID {
      focusedWindowID = windowID
      focusedRootWindowID = resolvedRootID
    }
    recomputeActiveHost()
  }

  /// 绑定或刷新已注册宿主所在的 `NSWindow` 及其所属根窗口（用于主窗 / Sheet / 独立设置窗焦点切换）。
  func updateHostWindow(
    _ hostID: UUID,
    windowID: ToastHostWindowID,
    rootWindowID: ToastHostWindowID? = nil,
    isKeyWindow: Bool = false,
    registerIfMissing: Bool = false
  ) {
    let resolvedRootID = rootWindowID ?? windowID
    if let index = registeredHosts.firstIndex(where: { $0.id == hostID }) {
      registeredHosts[index].windowID = windowID
      registeredHosts[index].rootWindowID = resolvedRootID
    } else if registerIfMissing {
      registeredHosts.append(
        ToastHostEntry(
          id: hostID,
          windowID: windowID,
          rootWindowID: resolvedRootID
        )
      )
    } else {
      return
    }

    let isSheetWindow = resolvedRootID != windowID
    if isKeyWindow
      || (isSheetWindow && (focusedRootWindowID == nil || focusedRootWindowID == resolvedRootID))
    {
      focusedWindowID = windowID
      focusedRootWindowID = resolvedRootID
    }
    recomputeActiveHost()
  }

  /// 注销已消失的 Toast 宿主（对不存在的 ID 幂等安全）。
  func unregisterHost(_ hostID: UUID) {
    let previousCount = registeredHosts.count
    registeredHosts.removeAll { $0.id == hostID }
    guard registeredHosts.count != previousCount else { return }

    if let focusedWindowID {
      let targetRootID = focusedRootWindowID ?? focusedWindowID
      let hasRemainingInFocusedFamily = registeredHosts.contains {
        $0.effectiveRootWindowID == targetRootID || $0.windowID == focusedWindowID
      }
      if !hasRemainingInFocusedFamily {
        self.focusedWindowID = nil
        self.focusedRootWindowID = nil
      }
    }
    recomputeActiveHost()
  }

  /// 更新当前获得焦点的窗口（响应 `NSWindow.didBecomeKeyNotification`）。
  func setFocusedWindow(
    _ windowID: ToastHostWindowID?,
    rootWindowID: ToastHostWindowID? = nil
  ) {
    focusedWindowID = windowID
    focusedRootWindowID = windowID.map { rootWindowID ?? $0 }
    recomputeActiveHost()
  }

  /// 处理窗口即将关闭事件（响应 `NSWindow.willCloseNotification`，兜底清理残留宿主并回退焦点）。
  func handleWindowWillClose(_ windowID: ToastHostWindowID) {
    registeredHosts.removeAll { $0.windowID == windowID }

    if focusedWindowID == windowID || focusedRootWindowID == windowID {
      if let focusedRootWindowID,
        let fallbackInFamily = registeredHosts.last(where: {
          $0.effectiveRootWindowID == focusedRootWindowID
        })
      {
        focusedWindowID = fallbackInFamily.windowID
      } else {
        focusedWindowID = nil
        focusedRootWindowID = nil
      }
    }
    recomputeActiveHost()
  }

  /// 确保同一条通知在活跃宿主切换期间最多触发一次 VoiceOver 播报。
  func consumeAnnouncementPermission(for notificationID: UUID) -> Bool {
    guard lastAnnouncedNotificationID != notificationID else { return false }
    lastAnnouncedNotificationID = notificationID
    return true
  }

  private func recomputeActiveHost() {
    let resolved = resolveActiveHostID()
    if activeHostID != resolved {
      activeHostID = resolved
    }
  }

  private func resolveActiveHostID() -> UUID? {
    guard !registeredHosts.isEmpty else { return nil }

    if let focusedWindowID {
      // 刚 onAppear 但尚未绑定 NSWindow 的栈顶新宿主优先响应，避免弹窗首帧闪回底层宿主。
      if let unboundTop = registeredHosts.last, unboundTop.windowID == nil {
        return unboundTop.id
      }

      // 优先命中当前焦点窗口所属家族（父窗及其上挂载的各级 Sheet）中的栈顶宿主。
      let targetRootID = focusedRootWindowID ?? focusedWindowID
      if let familyTop = registeredHosts.last(where: { $0.effectiveRootWindowID == targetRootID }) {
        return familyTop.id
      }

      if let exactTop = registeredHosts.last(where: { $0.windowID == focusedWindowID }) {
        return exactTop.id
      }
    }

    // 未绑定窗口（单元测试 / SwiftUI Preview）或焦点窗口无注册宿主时，退化为纯 LIFO 栈顶。
    return registeredHosts.last?.id
  }

  private func present(_ notification: AppNotification) {
    dismissalTask?.cancel()
    current = notification
    guard let duration = notification.duration else {
      dismissalTask = nil
      return
    }

    dismissalTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(Int(duration * 1_000)))
      guard !Task.isCancelled else { return }
      self?.dismiss(id: notification.id)
    }
  }

  private func dismiss(id: UUID) {
    guard current?.id == id else { return }
    dismissalTask?.cancel()
    dismissalTask = nil
    current = nil
    guard !pending.isEmpty else { return }
    present(pending.removeFirst())
  }

  private func normalized(_ value: String?) -> String? {
    guard let value else { return nil }
    let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
  }

  private func resolvedDuration(
    kind: AppNotification.Kind,
    requested: TimeInterval?
  ) -> TimeInterval? {
    if kind == .progress { return nil }
    let value = requested ?? defaultDuration
    return min(max(value, minimumDuration), maximumDuration)
  }
}

protocol AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? { get }
}

extension SubscriptionsStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready, .submitting: nil
    }
  }
}

extension FilesStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready, .submitting: nil
    }
  }
}

extension ArtifactsStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready, .submitting: nil
    }
  }
}

extension SharesStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready, .submitting: nil
    }
  }
}

extension ArchivesStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready, .submitting: nil
    }
  }
}

extension SettingsStore.WriteState: AppNotificationState {
  var appNotification: (title: String, kind: AppNotification.Kind)? {
    switch self {
    case .submitting(let message): (message, .progress)
    case .succeeded(let message): (message, .success)
    case .failed(let message): (message, .error)
    case .ready: nil
    }
  }
}
