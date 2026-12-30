import AppKit
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppState {
  enum Phase: Equatable {
    case booting
    case needsConnection
    case connecting
    case connected
    case failed(message: String)
  }

  /// 顶层窗口展示阶段（对齐 iOS `RootStage`）：
  /// 当本机已有已保存后端时，冷启动探测期间全程驻留在 `.splash`，绝不闪现添加后端页。
  enum RootStage: Equatable, Sendable {
    case splash
    case connection
    case main
  }

  private(set) var phase: Phase = .booting
  private(set) var isBootstrappingConnection = false
  private(set) var currentProfile: BackendProfile?
  private(set) var environment: BackendEnvironment?
  private(set) var securityWarning: String?
  private(set) var profiles: [BackendProfile] = []
  private(set) var connectionContextID = UUID()
  private(set) var switchingProfileID: UUID?
  var hasAvailableUpdate = false
  let backendMenu = BackendScopeMenuState()

  /// 当前顶层窗口应展示的阶段视图。
  var rootStage: RootStage {
    switch phase {
    case .booting:
      .splash
    case .connecting:
      isBootstrappingConnection ? .splash : .connection
    case .needsConnection, .failed:
      .connection
    case .connected:
      .main
    }
  }

  /// 当前是否正处于平滑切换后端探测中。
  var isSwitchingBackend: Bool {
    switchingProfileID != nil
  }

  /// 是否存在已持久化且可安全返回的工作台后端。
  /// 首次无任何已保存后端时（`profiles.isEmpty`），无论处于引导、连接中或失败态均严格为 `false`。
  var canReturnToWorkspace: Bool {
    guard !profiles.isEmpty else { return false }
    if currentProfile != nil, environment != nil {
      return true
    }
    return phase != .connecting
  }

  /// 当前正在切换的目标后端（供顶栏胶囊呈现切换中目标名称）。
  var switchingProfile: BackendProfile? {
    guard let switchingProfileID else { return nil }
    return profiles.first { $0.id == switchingProfileID }
  }

  static let defaultSilentEnvironmentRefreshMinimumInterval: TimeInterval = 3
  static let foregroundActivationStaleInterval: TimeInterval = 300

  private let profileStore: BackendProfileStore
  private let environmentService: EnvironmentService
  @ObservationIgnored
  let apiClient: any APIClient
  @ObservationIgnored
  private let minimumLaunchSplashDuration: Duration
  @ObservationIgnored
  private let nowProvider: @Sendable () -> Date
  @ObservationIgnored
  private(set) var lastEnvironmentRefreshedAt: Date?
  @ObservationIgnored
  private var connectionTask: Task<Void, Never>?
  @ObservationIgnored
  private var environmentRefreshTask: Task<BackendEnvironment?, Never>?
  @ObservationIgnored
  private var environmentRefreshTaskID: UUID?
  @ObservationIgnored
  private var hasResignedActiveSinceLastActivation = false
  @ObservationIgnored
  private weak var attachedNotifications: AppNotificationCenter?

  private static var defaultMinimumLaunchSplashDuration: Duration {
    let isTesting =
      ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
      || ProcessInfo.processInfo.arguments.contains("--ui-testing-connection")
    if isTesting || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      return .zero
    }
    return .milliseconds(520)
  }

  func attachNotifications(_ center: AppNotificationCenter) {
    attachedNotifications = center
  }

  static func resolvedBackendName(_ name: String?, fallbackURL url: URL) -> String {
    let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed?.isEmpty == false ? trimmed : nil) ?? (url.host ?? "Sub Store")
  }

  init(
    profileStore: BackendProfileStore? = nil,
    environmentService: EnvironmentService? = nil,
    apiClient: (any APIClient)? = nil,
    minimumLaunchSplashDuration: Duration? = nil,
    nowProvider: @escaping @Sendable () -> Date = { Date() }
  ) {
    let client = apiClient ?? URLSessionAPIClient()
    self.apiClient = client
    self.profileStore = profileStore ?? BackendProfileStore()
    self.environmentService = environmentService ?? EnvironmentService(client: client)
    self.minimumLaunchSplashDuration =
      minimumLaunchSplashDuration ?? Self.defaultMinimumLaunchSplashDuration
    self.nowProvider = nowProvider
    self.profiles = self.profileStore.profiles()
  }

  func bootstrap() async {
    guard phase == .booting else { return }

    if ProcessInfo.processInfo.arguments.contains("--ui-testing-connection") {
      phase = .needsConnection
      return
    }

    guard let profile = profileStore.currentProfile() else {
      phase = .needsConnection
      return
    }
    isBootstrappingConnection = true
    currentProfile = profile
    defer { isBootstrappingConnection = false }
    let startedAt = ContinuousClock.now
    await probe(
      profile: profile,
      persist: false,
      minimumSplashDuration: minimumLaunchSplashDuration,
      splashStartedAt: startedAt
    )
  }

  func connect(address: String, name: String? = nil, shareBaseAddress: String? = nil) {
    cancelSilentEnvironmentRefresh()
    connectionTask?.cancel()
    switchingProfileID = nil
    connectionTask = Task {
      do {
        let url = try BackendProfile.normalizedURL(from: address)
        let profile = BackendProfile(
          id: UUID(),
          name: Self.resolvedBackendName(name, fallbackURL: url),
          baseURL: url,
          shareBaseURL: try normalizedOptionalURL(shareBaseAddress),
          createdAt: .now
        )
        await probe(profile: profile, persist: true)
      } catch is CancellationError {
        phase = .needsConnection
      } catch {
        phase = .failed(message: error.localizedDescription)
      }
    }
  }

  func cancelConnection() {
    connectionTask?.cancel()
    connectionTask = nil
    phase = .needsConnection
  }

  func retry() {
    guard let currentProfile else {
      phase = .needsConnection
      return
    }
    cancelSilentEnvironmentRefresh()
    connectionTask?.cancel()
    connectionTask = Task {
      await probe(profile: currentProfile, persist: false)
    }
  }

  func showConnectionSetup() {
    cancelSilentEnvironmentRefresh()
    connectionTask?.cancel()
    backendMenu.close()
    backendMenu.showsBackendManagement = false
    phase = .needsConnection
  }

  func dismissConnectionSetup() {
    connectionTask?.cancel()
    connectionTask = nil
    if currentProfile != nil, environment != nil {
      phase = .connected
    } else if let fallbackProfile = profiles.first {
      switchBackend(to: fallbackProfile)
    } else {
      phase = .needsConnection
    }
  }

  /// 在已有连接状态下新增后端并探测连通性：
  /// 探测期间不修改 `phase` 与 `currentProfile`，避免底层 `RootView` 卸载当前页面或弹窗；
  /// 探测成功后持久化保存、更新 `profiles` 并切换至新后端。
  @discardableResult
  func addAndConnectBackend(
    address: String,
    name: String? = nil,
    shareBaseAddress: String? = nil
  ) async throws -> BackendProfile {
    let url = try BackendProfile.normalizedURL(from: address)
    let profile = BackendProfile(
      id: UUID(),
      name: Self.resolvedBackendName(name, fallbackURL: url),
      baseURL: url,
      shareBaseURL: try normalizedOptionalURL(shareBaseAddress),
      createdAt: .now
    )
    let probedEnvironment = try await environmentService.probe(baseURL: profile.baseURL)
    try Task.checkCancellation()
    try profileStore.save(profile)
    cancelSilentEnvironmentRefresh()
    profiles = profileStore.profiles()
    currentProfile = profile
    recordEnvironment(probedEnvironment)
    securityWarning =
      profile.usesInsecureHTTP
      ? L10n.tr("当前后端使用未加密 HTTP。请仅在可信局域网、VPN 或受保护网关中使用。")
      : nil
    switchingProfileID = nil
    connectionContextID = UUID()
    phase = .connected
    return profile
  }

  func switchBackend(
    to profile: BackendProfile,
    notifications: AppNotificationCenter? = nil,
    force: Bool = false
  ) {
    if !force, currentProfile?.id == profile.id, phase == .connected {
      if switchingProfileID != nil {
        connectionTask?.cancel()
        connectionTask = nil
        switchingProfileID = nil
      }
      return
    }

    let activeNotifications = notifications ?? attachedNotifications

    if phase == .connected {
      cancelSilentEnvironmentRefresh()
      connectionTask?.cancel()
      switchingProfileID = profile.id
      connectionTask = Task {
        await smoothSwitch(
          to: profile,
          notifications: activeNotifications,
          fallbackToFailureOnError: false
        )
      }
      return
    }

    cancelSilentEnvironmentRefresh()
    connectionTask?.cancel()
    switchingProfileID = nil
    profileStore.select(profile.id)
    connectionTask = Task {
      await probe(profile: profile, persist: false)
    }
  }

  func testBackend(_ profile: BackendProfile) async -> BackendProbeResult {
    do {
      let probedEnvironment = try await environmentService.probe(baseURL: profile.baseURL)
      if !Task.isCancelled,
        currentProfile?.id == profile.id,
        currentProfile?.baseURL == profile.baseURL,
        phase == .connected,
        !isSwitchingBackend
      {
        recordEnvironment(probedEnvironment)
      }
      return .succeeded(probedEnvironment)
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  /// 探测后端连通性并返回往返延迟（毫秒）与运行环境详情。
  func testBackendDetailed(_ profile: BackendProfile) async -> BackendProbeReport {
    let clock = ContinuousClock()
    let startedAt = clock.now
    let result = await testBackend(profile)
    let elapsed = startedAt.duration(to: clock.now)
    let millis = max(
      1,
      Int(elapsed.components.seconds * 1_000)
        + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
    )
    return BackendProbeReport(result: result, latencyMilliseconds: millis)
  }

  func refreshEnvironment() async throws -> BackendEnvironment {
    guard let profile = currentProfile else {
      throw AppStateError.missingBackend
    }
    let profileID = profile.id
    let environment = try await environmentService.probe(baseURL: profile.baseURL)
    try Task.checkCancellation()
    guard currentProfile?.id == profileID else {
      throw CancellationError()
    }
    recordEnvironment(environment)
    return environment
  }

  /// 静默重新探测当前连接后端的运行环境与版本号（`GET /api/utils/env`）。
  /// - 仅在 `.connected` 且未处于切后端过程时执行；
  /// - 并发复用进行中的探测任务，避免重复双发；
  /// - `force == false` 时受 `minimumInterval`（默认 3 秒）短防抖保护；
  /// - 探测失败静默忽略，不改变 `phase`、不覆盖现有 `environment`、不弹提示。
  @discardableResult
  func refreshEnvironmentSilently(
    force: Bool = false,
    minimumInterval: TimeInterval = AppState.defaultSilentEnvironmentRefreshMinimumInterval
  ) async -> BackendEnvironment? {
    guard phase == .connected, !isSwitchingBackend, let profile = currentProfile else {
      return nil
    }
    if let existingTask = environmentRefreshTask {
      return await existingTask.value
    }
    if !force, let lastRefreshedAt = lastEnvironmentRefreshedAt {
      let elapsed = nowProvider().timeIntervalSince(lastRefreshedAt)
      if elapsed >= 0, elapsed < minimumInterval {
        return nil
      }
    }

    let profileID = profile.id
    let baseURL = profile.baseURL
    let taskID = UUID()
    environmentRefreshTaskID = taskID
    let task = Task<BackendEnvironment?, Never> { [weak self] in
      guard let self else { return nil }
      defer {
        if self.environmentRefreshTaskID == taskID {
          self.environmentRefreshTask = nil
          self.environmentRefreshTaskID = nil
        }
      }
      do {
        let probed = try await self.environmentService.probe(baseURL: baseURL)
        guard !Task.isCancelled else { return nil }
        guard self.phase == .connected,
          !self.isSwitchingBackend,
          self.currentProfile?.id == profileID,
          self.currentProfile?.baseURL == baseURL
        else {
          return nil
        }
        self.recordEnvironment(probed)
        return probed
      } catch {
        return nil
      }
    }
    environmentRefreshTask = task
    return await task.value
  }

  /// 调用后端 `GET /api/utils/refresh` 清理缓存，并静默重新探测当前后端版本与特性。
  func refreshBackendCache() async throws {
    guard let profile = currentProfile else {
      throw AppStateError.missingBackend
    }
    let profileID = profile.id
    let baseURL = profile.baseURL
    try await environmentService.refreshCache(baseURL: baseURL)
    if currentProfile?.id == profileID, currentProfile?.baseURL == baseURL {
      _ = await refreshEnvironmentSilently(force: true)
    }
  }

  /// 应用切离前台时标记状态，以便切回前台时检查后端版本更新。
  func handleApplicationDidResignActive() {
    hasResignedActiveSinceLastActivation = true
  }

  /// 应用切回前台时触发静默环境检查：
  /// 仅当此前曾切离前台或距上次成功刷新已超过 `staleThreshold`（默认 5 分钟）时执行，
  /// 并受 `minimumInterval`（默认 3 秒）防抖保护，避免冷启动紧接首次激活重复双发。
  @discardableResult
  func handleApplicationDidBecomeActive(
    minimumInterval: TimeInterval = AppState.defaultSilentEnvironmentRefreshMinimumInterval,
    staleThreshold: TimeInterval = AppState.foregroundActivationStaleInterval
  ) async -> BackendEnvironment? {
    let shouldRefresh: Bool
    if hasResignedActiveSinceLastActivation {
      shouldRefresh = true
    } else if let lastRefreshedAt = lastEnvironmentRefreshedAt {
      shouldRefresh = nowProvider().timeIntervalSince(lastRefreshedAt) >= staleThreshold
    } else {
      shouldRefresh = phase == .connected
    }
    hasResignedActiveSinceLastActivation = false
    guard shouldRefresh else { return nil }
    return await refreshEnvironmentSilently(force: false, minimumInterval: minimumInterval)
  }

  /// 系统休眠唤醒后强制静默检查后端版本更新。
  @discardableResult
  func handleSystemDidWake() async -> BackendEnvironment? {
    hasResignedActiveSinceLastActivation = false
    return await refreshEnvironmentSilently(force: true)
  }

  /// 主窗口从关闭状态重新通过 Dock 打开且已连接后端时检查后端版本更新。
  @discardableResult
  func handleMainWindowOpened(
    minimumInterval: TimeInterval = AppState.defaultSilentEnvironmentRefreshMinimumInterval
  ) async -> BackendEnvironment? {
    guard phase == .connected else { return nil }
    return await refreshEnvironmentSilently(force: false, minimumInterval: minimumInterval)
  }

  /// 顶栏后端胶囊主显示名。
  var backendDisplayTitle: String {
    if let profile = currentProfile {
      let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? (profile.baseURL.host ?? "Sub Store") : trimmed
    }
    return L10n.tr("未连接")
  }

  /// 顶栏菜单副标题（脱敏 host）。
  var backendSummarySubtitle: String {
    if let profile = currentProfile {
      return Self.redactedHostSummary(for: profile.baseURL)
    }
    return L10n.tr("点击管理后端")
  }

  /// 顶栏菜单 Header 展示的后端运行环境信息（如 `Node v2.34.6`）。
  var backendEnvironmentSummary: String {
    if let environment {
      if let version = environment.version, !version.isEmpty {
        return "\(environment.backend) v\(version)"
      }
      return environment.backend
    }
    return "Sub Store"
  }

  /// 顶栏胶囊 8pt 连接状态圆点语义色。
  var backendStatusColor: Color {
    if isSwitchingBackend {
      return SubStorePalette.attentionDot
    }
    return switch phase {
    case .connected: SubStorePalette.online
    case .connecting, .booting: SubStorePalette.attentionDot
    case .failed, .needsConnection: SubStorePalette.dangerStrong
    }
  }

  static func redactedHostSummary(for url: URL) -> String {
    guard let host = url.host, !host.isEmpty else {
      return url.scheme ?? L10n.tr("后端")
    }
    if let port = url.port {
      return "\(host):\(port)"
    }
    return host
  }

  func removeBackend(
    _ profile: BackendProfile,
    notifications: AppNotificationCenter? = nil
  ) {
    let activeNotifications = notifications ?? attachedNotifications
    do {
      try profileStore.remove(profile.id)
      profiles = profileStore.profiles()

      if switchingProfileID == profile.id {
        connectionTask?.cancel()
        connectionTask = nil
        switchingProfileID = nil
      }

      activeNotifications?.show(
        title: L10n.tr("已删除后端“%@”", profile.name),
        kind: .success,
        channel: "backend.delete"
      )

      if currentProfile?.id == profile.id {
        if let fallbackProfile = profiles.first {
          profileStore.select(fallbackProfile.id)
          if phase == .connected {
            connectionTask?.cancel()
            switchingProfileID = fallbackProfile.id
            connectionTask = Task {
              await smoothSwitch(
                to: fallbackProfile,
                notifications: activeNotifications,
                fallbackToFailureOnError: true
              )
            }
          } else {
            switchBackend(to: fallbackProfile, notifications: activeNotifications)
          }
        } else {
          cancelSilentEnvironmentRefresh()
          connectionTask?.cancel()
          connectionTask = nil
          switchingProfileID = nil
          currentProfile = nil
          environment = nil
          lastEnvironmentRefreshedAt = nil
          securityWarning = nil
          backendMenu.close()
          backendMenu.showsBackendManagement = false
          connectionContextID = UUID()
          phase = .needsConnection
        }
      }
    } catch {
      phase = .failed(message: error.localizedDescription)
    }
  }

  func updateBackend(
    _ profile: BackendProfile,
    name: String,
    address: String,
    shareBaseAddress: String
  ) -> String? {
    do {
      let updated = BackendProfile(
        id: profile.id,
        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
        baseURL: try BackendProfile.normalizedURL(from: address),
        shareBaseURL: try normalizedOptionalURL(shareBaseAddress),
        createdAt: profile.createdAt
      )
      guard !updated.name.isEmpty else {
        return L10n.tr("后端名称不能为空")
      }
      try profileStore.save(
        updated,
        makeCurrent: currentProfile?.id == profile.id
      )
      profiles = profileStore.profiles()
      if currentProfile?.id == profile.id {
        switchBackend(to: updated, force: true)
      }
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  /// 在主界面已挂载（`.connected`）时执行无闪烁后台探测与 `WindowCrossFade` 原子切换。
  private func smoothSwitch(
    to profile: BackendProfile,
    notifications: AppNotificationCenter?,
    fallbackToFailureOnError: Bool
  ) async {
    let targetID = profile.id
    do {
      let probedEnvironment = try await environmentService.probe(baseURL: profile.baseURL)
      try Task.checkCancellation()
      profileStore.select(profile.id)
      let warning: String? =
        profile.usesInsecureHTTP
        ? L10n.tr("当前后端使用未加密 HTTP。请仅在可信局域网、VPN 或受保护网关中使用。")
        : nil

      WindowCrossFade.perform(duration: 0.24) {
        self.cancelSilentEnvironmentRefresh()
        self.currentProfile = profile
        self.recordEnvironment(probedEnvironment)
        self.securityWarning = warning
        self.connectionContextID = UUID()
        self.phase = .connected
        self.switchingProfileID = nil
      }

      notifications?.show(
        title: L10n.tr("已切换至 %@", profile.name),
        kind: .success,
        channel: "backend.switch"
      )
    } catch let error as NetworkError where error == .canceled {
      if switchingProfileID == targetID {
        switchingProfileID = nil
      }
    } catch is CancellationError {
      if switchingProfileID == targetID {
        switchingProfileID = nil
      }
    } catch {
      if switchingProfileID == targetID {
        switchingProfileID = nil
      }
      notifications?.show(
        title: L10n.tr("切换至“%@”失败：%@", profile.name, error.localizedDescription),
        kind: .error,
        channel: "backend.switch"
      )
      if fallbackToFailureOnError {
        cancelSilentEnvironmentRefresh()
        currentProfile = profile
        environment = nil
        lastEnvironmentRefreshedAt = nil
        securityWarning =
          profile.usesInsecureHTTP
          ? L10n.tr("当前后端使用未加密 HTTP。请仅在可信局域网、VPN 或受保护网关中使用。")
          : nil
        connectionContextID = UUID()
        phase = .failed(message: error.localizedDescription)
      }
    }
  }

  private func probe(
    profile: BackendProfile,
    persist: Bool,
    minimumSplashDuration: Duration = .zero,
    splashStartedAt: ContinuousClock.Instant? = nil
  ) async {
    cancelSilentEnvironmentRefresh()
    let previousProfile = currentProfile
    let previousEnvironment = environment
    let previousWarning = securityWarning
    phase = .connecting
    // 首次新增并保存后端（persist == true && previousProfile == nil）时，
    // 在连通性探测成功并落盘前绝不提前赋值 currentProfile，避免界面闪出无效的「返回工作台」。
    if !persist {
      currentProfile = profile
      securityWarning =
        profile.usesInsecureHTTP
        ? L10n.tr("当前后端使用未加密 HTTP。请仅在可信局域网、VPN 或受保护网关中使用。")
        : nil
    }

    do {
      let environment = try await environmentService.probe(baseURL: profile.baseURL)
      try Task.checkCancellation()
      if persist {
        try profileStore.save(profile)
        profiles = profileStore.profiles()
      }
      if minimumSplashDuration > .zero, let splashStartedAt {
        let elapsed = splashStartedAt.duration(to: ContinuousClock.now)
        if elapsed < minimumSplashDuration {
          try await Task.sleep(for: minimumSplashDuration - elapsed)
        }
      }
      try Task.checkCancellation()
      self.currentProfile = profile
      self.securityWarning =
        profile.usesInsecureHTTP
        ? L10n.tr("当前后端使用未加密 HTTP。请仅在可信局域网、VPN 或受保护网关中使用。")
        : nil
      self.recordEnvironment(environment)
      connectionContextID = UUID()
      phase = .connected
    } catch let error as NetworkError where error == .canceled {
      if persist {
        self.currentProfile = previousProfile
        self.environment = previousEnvironment
        self.securityWarning = previousWarning
      }
      phase = .needsConnection
    } catch is CancellationError {
      if persist {
        self.currentProfile = previousProfile
        self.environment = previousEnvironment
        self.securityWarning = previousWarning
      }
      phase = .needsConnection
    } catch {
      if persist {
        self.currentProfile = previousProfile
        self.environment = previousEnvironment
        self.securityWarning = previousWarning
      }
      phase = .failed(message: error.localizedDescription)
    }
  }

  private func cancelSilentEnvironmentRefresh() {
    environmentRefreshTask?.cancel()
    environmentRefreshTask = nil
    environmentRefreshTaskID = nil
  }

  private func recordEnvironment(_ environment: BackendEnvironment) {
    self.environment = environment
    self.lastEnvironmentRefreshedAt = nowProvider()
  }

  private func normalizedOptionalURL(_ input: String?) throws -> URL? {
    guard let input, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    return try BackendProfile.normalizedURL(from: input)
  }
}

enum BackendProbeResult: Equatable, Sendable {
  case succeeded(BackendEnvironment)
  case failed(String)
}

/// 后端连通性探测详细报告（包含延迟与运行环境）。
struct BackendProbeReport: Equatable, Sendable {
  let result: BackendProbeResult
  let latencyMilliseconds: Int
}

enum AppStateError: LocalizedError {
  case missingBackend

  var errorDescription: String? {
    switch self {
    case .missingBackend:
      L10n.tr("尚未连接后端")
    }
  }
}
