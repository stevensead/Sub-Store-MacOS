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

@MainActor
@Observable
final class AppNotificationCenter {
  private(set) var current: AppNotification?
  private(set) var pending: [AppNotification] = []

  @ObservationIgnored private var dismissalTask: Task<Void, Never>?
  @ObservationIgnored private let defaultDuration: TimeInterval
  @ObservationIgnored private let minimumDuration: TimeInterval
  @ObservationIgnored private let maximumDuration: TimeInterval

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
