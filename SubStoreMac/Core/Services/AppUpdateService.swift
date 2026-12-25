import AppKit
import CryptoKit
import Darwin
import Foundation
import Observation

// MARK: - 语义化版本比对

/// 语义化版本号解析与比对模型（支持 `v1.0.1`、`1.0.1`、`1.2.3-beta.1` 等格式）。
nonisolated struct AppSemanticVersion: Equatable, Hashable, Comparable, Sendable {
  let major: Int
  let minor: Int
  let patch: Int
  let prerelease: [String]

  init?(parsing raw: String) {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
      trimmed.removeFirst()
    }
    // 去掉构建元数据 `+...`
    if let plusIndex = trimmed.firstIndex(of: "+") {
      trimmed = String(trimmed[..<plusIndex])
    }
    let parts = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
    let coreComponents = parts[0].split(separator: ".")
    guard !coreComponents.isEmpty, coreComponents.count <= 4 else { return nil }

    var numbers: [Int] = []
    for component in coreComponents {
      guard let value = Int(component), value >= 0 else { return nil }
      numbers.append(value)
    }

    self.major = numbers[0]
    self.minor = numbers.count > 1 ? numbers[1] : 0
    self.patch = numbers.count > 2 ? numbers[2] : 0
    if parts.count == 2, !parts[1].isEmpty {
      self.prerelease = parts[1].split(separator: ".").map(String.init)
    } else {
      self.prerelease = []
    }
  }

  static func < (lhs: AppSemanticVersion, rhs: AppSemanticVersion) -> Bool {
    if lhs.major != rhs.major { return lhs.major < rhs.major }
    if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
    if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

    // 正式版 > 预发布版
    if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
    if lhs.prerelease.isEmpty { return false }
    if rhs.prerelease.isEmpty { return true }

    let count = min(lhs.prerelease.count, rhs.prerelease.count)
    for idx in 0..<count {
      let left = lhs.prerelease[idx]
      let right = rhs.prerelease[idx]
      if left == right { continue }
      if let lNum = Int(left), let rNum = Int(right) {
        return lNum < rNum
      }
      return left < right
    }
    return lhs.prerelease.count < rhs.prerelease.count
  }

  /// 判断远端版本号是否严格高于本地版本号。
  static func isNewer(_ remote: String, than local: String) -> Bool {
    guard let remoteVersion = AppSemanticVersion(parsing: remote),
      let localVersion = AppSemanticVersion(parsing: local)
    else {
      return false
    }
    return remoteVersion > localVersion
  }
}

// MARK: - GitHub Release 模型与解析

nonisolated struct GitHubReleaseAsset: Equatable, Sendable, Decodable {
  let name: String
  let browserDownloadURL: URL
  let size: Int64

  enum CodingKeys: String, CodingKey {
    case name
    case browserDownloadURL = "browser_download_url"
    case size
  }
}

nonisolated struct GitHubLatestReleasePayload: Equatable, Sendable, Decodable {
  let tagName: String
  let name: String?
  let body: String?
  let htmlURL: URL
  let publishedAt: String?
  let draft: Bool?
  let prerelease: Bool?
  let assets: [GitHubReleaseAsset]

  enum CodingKeys: String, CodingKey {
    case tagName = "tag_name"
    case name
    case body
    case htmlURL = "html_url"
    case publishedAt = "published_at"
    case draft
    case prerelease
    case assets
  }
}

/// 标准化后的应用更新发布信息。
nonisolated struct AppReleaseInfo: Equatable, Sendable, Codable, Identifiable {
  let tagName: String
  let version: String
  let title: String
  let releaseNotes: String
  let publishedAt: Date?
  let htmlURL: URL
  let downloadURL: URL?
  let assetName: String?
  let assetSize: Int64?
  let sha256AssetURL: URL?

  var id: String { tagName }
}

/// 自动检查更新策略。
nonisolated enum AppAutoUpdateMode: String, CaseIterable, Identifiable, Sendable {
  case onLaunch
  case manualOnly

  var id: Self { self }

  var title: String {
    switch self {
    case .onLaunch: L10n.tr("启动时自动检查")
    case .manualOnly: L10n.tr("仅手动检查")
    }
  }
}

/// 更新检查使用的 GitHub API 令牌来源模式。
nonisolated enum AppUpdateGitHubTokenSource: String, CaseIterable, Identifiable, Sendable {
  case none
  case reuseGistToken
  case custom

  var id: Self { self }

  var title: String {
    switch self {
    case .none: L10n.tr("不使用（匿名）")
    case .reuseGistToken: L10n.tr("复用 Gist 令牌")
    case .custom: L10n.tr("独立个人令牌")
    }
  }

  var detailDescription: String {
    switch self {
    case .none:
      L10n.tr("按网络 IP 每小时共享 60 次 GitHub API 请求")
    case .reuseGistToken:
      L10n.tr("直接复用当前激活后端的 GitHub Gist 令牌（自动屏蔽 GitLab 令牌）")
    case .custom:
      L10n.tr("使用独立配置的 GitHub 个人访问令牌，AES-GCM 加密保存在本机保险库")
    }
  }
}

/// 当前激活后端的 Gist 令牌上下文快照。
nonisolated struct AppUpdateGistTokenSnapshot: Equatable, Sendable {
  let profileID: UUID?
  let profileName: String?
  let syncPlatform: String?
  let token: String?
}

/// 当前激活后端 Gist 令牌的复用可用性状态。
nonisolated enum AppUpdateGistTokenAvailability: Equatable, Sendable {
  case available(token: String, profileName: String?)
  case noActiveBackend
  case unsupportedPlatform(platform: String, profileName: String?)
  case missingToken(profileName: String?)

  var usableToken: String? {
    if case .available(let token, _) = self {
      return token
    }
    return nil
  }

  var isAvailable: Bool {
    usableToken != nil
  }
}

/// GitHub Core API 配额快照。
nonisolated struct AppUpdateRateLimitInfo: Equatable, Sendable, Codable {
  let limit: Int
  let remaining: Int
  let resetAt: Date?
  let usedToken: Bool
  let authenticatedLogin: String?
  let updatedAt: Date
}

/// 结构化更新检查失败原因。
nonisolated enum AppUpdateFailureDetail: Equatable, Sendable {
  case rateLimited(resetAt: Date?, usedToken: Bool)
  case invalidToken
  case network(String)
  case httpStatus(Int)

  var isRateLimited: Bool {
    if case .rateLimited = self { return true }
    return false
  }

  var isInvalidToken: Bool {
    self == .invalidToken
  }

  var isActionableAuthOrRateLimit: Bool {
    isRateLimited || isInvalidToken
  }

  func shortSummary(
    locale: Locale = AppLocalization.currentLocale,
    timeZone: TimeZone = .current
  ) -> String {
    switch self {
    case .rateLimited(let resetAt, _):
      if let resetAt {
        return L10n.tr(
          "GitHub API 访问频率受限，预计 %@ 重置",
          AppUpdateService.formattedResetTime(resetAt, locale: locale, timeZone: timeZone)
        )
      }
      return L10n.tr("GitHub API 访问频率受限，请稍后再试")
    case .invalidToken:
      return L10n.tr("GitHub 令牌无效或已过期，请检查或重新配置")
    case .network(let message):
      return L10n.tr("无法连接 GitHub：%@", message)
    case .httpStatus(let code):
      return L10n.tr("检查更新失败（HTTP %lld）", code)
    }
  }

  func detailedMessage(
    tokenSource: AppUpdateGitHubTokenSource,
    locale: Locale = AppLocalization.currentLocale,
    timeZone: TimeZone = .current
  ) -> String {
    switch self {
    case .rateLimited(let resetAt, let usedToken):
      if usedToken {
        if let resetAt {
          return L10n.tr(
            "当前 GitHub 令牌的 API 配额已用尽，预计 %@ 重置，请稍后再试或更换其他令牌。",
            AppUpdateService.formattedResetTime(resetAt, locale: locale, timeZone: timeZone)
          )
        }
        return L10n.tr("当前 GitHub 令牌的 API 配额已用尽，请稍后再试或更换其他令牌。")
      } else {
        if let resetAt {
          return L10n.tr(
            "GitHub API 匿名配额已用尽（同网络每小时共享 60 次），预计 %@ 重置，配置 GitHub 令牌可提升至每小时 5,000 次。",
            AppUpdateService.formattedResetTime(resetAt, locale: locale, timeZone: timeZone)
          )
        }
        return L10n.tr(
          "GitHub API 匿名配额已用尽（同网络每小时共享 60 次），配置 GitHub 令牌可提升至每小时 5,000 次。"
        )
      }

    case .invalidToken:
      switch tokenSource {
      case .reuseGistToken:
        return L10n.tr("当前复用的 GitHub Gist 令牌无效或已过期（HTTP 401），请前往同步设置更新，或改用独立 GitHub 令牌。")
      case .custom:
        return L10n.tr("当前配置的独立 GitHub 令牌无效或已过期（HTTP 401），请检查更新或移除后重试。")
      case .none:
        return L10n.tr("GitHub API 身份验证失败（HTTP 401），请检查令牌配置或稍后重试。")
      }

    case .network(let message):
      return L10n.tr("无法连接 GitHub：%@", message)

    case .httpStatus(let code):
      return L10n.tr("检查更新失败（HTTP %lld），请稍后重试或前往 GitHub Releases 查看。", code)
    }
  }
}

/// 令牌验证与配额查询结果。
nonisolated struct AppUpdateTokenValidationResult: Equatable, Sendable {
  let rateLimit: AppUpdateRateLimitInfo
  let login: String?
  let usedToken: Bool
}

/// 令牌验证与配额查询状态。
nonisolated enum AppUpdateTokenValidationState: Equatable, Sendable {
  case idle
  case checking
  case verified(AppUpdateTokenValidationResult)
  case failed(String)
}

private nonisolated struct GitHubRateLimitResponsePayload: Decodable, Sendable {
  struct Resources: Decodable, Sendable {
    let core: Bucket
  }

  struct Bucket: Decodable, Sendable {
    let limit: Int
    let remaining: Int
    let reset: TimeInterval
  }

  let resources: Resources
}

private nonisolated struct GitHubUserResponsePayload: Decodable, Sendable {
  let login: String
}

// MARK: - 可注入网络拉取协议（支持 100% 离线单测）

nonisolated protocol AppUpdateFetching: Sendable {
  func fetchData(from request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

nonisolated struct URLSessionUpdateFetcher: AppUpdateFetching {
  private let session: URLSession

  init(timeoutInterval: TimeInterval = 15) {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = timeoutInterval
    config.timeoutIntervalForResource = max(timeoutInterval, 30)
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    self.session = URLSession(configuration: config)
  }

  func fetchData(from request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else {
      throw AppUpdateError.invalidResponse
    }
    return (data, http)
  }
}

nonisolated enum AppUpdateError: LocalizedError, Equatable, Sendable {
  case invalidResponse
  case rateLimited
  case httpStatus(Int)
  case missingAsset
  case sha256Mismatch(expected: String, actual: String)
  case invalidAppBundle
  case extractFailed(String)
  case authorizationDenied

  var errorDescription: String? {
    switch self {
    case .invalidResponse:
      L10n.tr("无法解析服务器响应")
    case .rateLimited:
      L10n.tr("GitHub API 访问频率受限，请稍后再试")
    case .httpStatus(let code):
      L10n.tr("检查更新失败（HTTP %lld）", code)
    case .missingAsset:
      L10n.tr("当前版本未提供可下载的 macOS 安装包")
    case .sha256Mismatch:
      L10n.tr("安装包 SHA-256 完整性校验未通过，已自动中止安装")
    case .invalidAppBundle:
      L10n.tr("解压后的安装包结构不完整，缺少有效的应用程序包")
    case .extractFailed(let message):
      L10n.tr("解压安装包失败：%@", message)
    case .authorizationDenied:
      L10n.tr("未获得管理员授权，可改用手动打开安装包进行覆盖更新")
    }
  }
}

/// 更新完成后退出应用的执行驱动（默认对接真实 AppKit / Darwin；单元测试可注入桩函数安全验证全链路）。
@MainActor
struct AppUpdateTerminationDriver {
  var dismissModalPresentations: @MainActor () -> Int
  var scheduleOnMainNextTick: @MainActor (@escaping @MainActor () -> Void) -> Void
  var requestGracefulTermination: @MainActor () -> Void
  var scheduleForceExit: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void
  var forceExit: @MainActor () -> Void

  static let live = AppUpdateTerminationDriver(
    dismissModalPresentations: {
      AppUpdateService.dismissAllAppKitModalPresentations()
    },
    scheduleOnMainNextTick: { work in
      DispatchQueue.main.async {
        Task { @MainActor in
          work()
        }
      }
    },
    requestGracefulTermination: {
      guard !AppUpdateService.isXCTestProcess else { return }
      NSApp?.terminate(nil)
    },
    scheduleForceExit: { delay, work in
      DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay)) {
        Task { @MainActor in
          work()
        }
      }
    },
    forceExit: {
      guard !AppUpdateService.isXCTestProcess else { return }
      Darwin.exit(0)
    }
  )
}

// MARK: - 原生零依赖更新服务

@MainActor
@Observable
final class AppUpdateService {
  nonisolated static let repositorySlug = "stevensead/Sub-Store-MacOS"
  nonisolated static let repositoryURL = URL(
    string: "https://github.com/stevensead/Sub-Store-MacOS"
  )!
  nonisolated static let releasesPageURL = URL(
    string: "https://github.com/stevensead/Sub-Store-MacOS/releases"
  )!
  nonisolated static let latestReleaseAPIURL = URL(
    string: "https://api.github.com/repos/stevensead/Sub-Store-MacOS/releases/latest"
  )!
  nonisolated static let rateLimitAPIURL = URL(
    string: "https://api.github.com/rate_limit"
  )!
  nonisolated static let userAPIURL = URL(
    string: "https://api.github.com/user"
  )!
  nonisolated static let createTokenPageURL = URL(
    string: "https://github.com/settings/tokens/new?description=Sub-Store%20macOS%20Updates"
  )!
  nonisolated static let githubAPIVersion = "2022-11-28"
  nonisolated static let defaultForceExitDelay: TimeInterval = 0.6

  nonisolated static var isXCTestProcess: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  enum CheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(AppReleaseInfo?)
    case updateAvailable(AppReleaseInfo)
    case noReleasePublished
    case failed(String)
  }

  enum InstallState: Equatable, Sendable {
    case idle
    case downloading(progress: Double, receivedBytes: Int64, totalBytes: Int64)
    case verifying
    case extracting
    case installing
    case readyForManualInstall(fileURL: URL, message: String)
    case failed(String)

    var isBusy: Bool {
      switch self {
      case .downloading, .verifying, .extracting, .installing:
        true
      case .idle, .readyForManualInstall, .failed:
        false
      }
    }
  }

  private(set) var checkState: CheckState = .idle
  private(set) var installState: InstallState = .idle
  private(set) var lastCheckedAt: Date?
  private(set) var latestRelease: AppReleaseInfo?
  private(set) var lastFailureDetail: AppUpdateFailureDetail?
  private(set) var lastRateLimit: AppUpdateRateLimitInfo?
  private(set) var tokenValidationState: AppUpdateTokenValidationState = .idle
  private(set) var hasCustomGitHubToken = false
  private(set) var customTokenLogin: String?
  private(set) var gistContextRevision = 0
  var showsUpdateSheet = false

  var autoUpdateMode: AppAutoUpdateMode {
    didSet {
      defaults.set(autoUpdateMode.rawValue, forKey: Keys.autoUpdateMode)
    }
  }

  var githubTokenSource: AppUpdateGitHubTokenSource {
    didSet {
      defaults.set(githubTokenSource.rawValue, forKey: Keys.githubTokenSource)
      if oldValue != githubTokenSource {
        tokenValidationState = .idle
      }
    }
  }

  var autoCheckUpdates: Bool {
    get { autoUpdateMode == .onLaunch }
    set { autoUpdateMode = newValue ? .onLaunch : .manualOnly }
  }

  let currentVersion: String
  let currentBuild: String

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let secureStore: any SecureStoring
  @ObservationIgnored private let fetcher: any AppUpdateFetching
  @ObservationIgnored private let hostArchitecture: String
  @ObservationIgnored private let isRunningUnitTests: Bool
  @ObservationIgnored private let terminationDriver: AppUpdateTerminationDriver
  @ObservationIgnored private let hasCustomTerminationDriver: Bool
  @ObservationIgnored private let forceExitDelay: TimeInterval
  @ObservationIgnored private var gistContextProvider:
    (@MainActor () -> AppUpdateGistTokenSnapshot)?
  @ObservationIgnored private var cachedReleaseETag: String?
  @ObservationIgnored private var hasCheckedOnLaunch = false
  @ObservationIgnored private var activeDownloadController: AppUpdateDownloadController?
  @ObservationIgnored private var activeInstallTask: Task<Void, Never>?

  init(
    defaults: UserDefaults = .standard,
    secureStore: (any SecureStoring)? = nil,
    fetcher: (any AppUpdateFetching)? = nil,
    currentVersion: String? = nil,
    currentBuild: String? = nil,
    hostArchitecture: String? = nil,
    isRunningUnitTests: Bool? = nil,
    gistContextProvider: (@MainActor () -> AppUpdateGistTokenSnapshot)? = nil,
    terminationDriver: AppUpdateTerminationDriver? = nil,
    forceExitDelay: TimeInterval = AppUpdateService.defaultForceExitDelay
  ) {
    self.defaults = defaults
    self.secureStore = secureStore ?? KeychainStore()
    self.fetcher = fetcher ?? URLSessionUpdateFetcher(timeoutInterval: 15)
    self.currentVersion =
      currentVersion
      ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
      ?? "1.0.0"
    self.currentBuild =
      currentBuild
      ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
      ?? "1"
    self.hostArchitecture = hostArchitecture ?? Self.currentArchitectureName
    self.isRunningUnitTests = isRunningUnitTests ?? Self.isXCTestProcess
    self.terminationDriver = terminationDriver ?? .live
    self.hasCustomTerminationDriver = terminationDriver != nil
    self.forceExitDelay = forceExitDelay
    self.gistContextProvider = gistContextProvider

    self.autoUpdateMode =
      AppAutoUpdateMode(rawValue: defaults.string(forKey: Keys.autoUpdateMode) ?? "") ?? .onLaunch
    self.githubTokenSource =
      AppUpdateGitHubTokenSource(rawValue: defaults.string(forKey: Keys.githubTokenSource) ?? "")
      ?? .none

    if let timestamp = defaults.object(forKey: Keys.lastCheckedAt) as? Double {
      self.lastCheckedAt = Date(timeIntervalSince1970: timestamp)
    }
    if let data = defaults.data(forKey: Keys.cachedLatestRelease),
      let cached = try? JSONDecoder().decode(AppReleaseInfo.self, from: data)
    {
      self.latestRelease = cached
      if let etag = defaults.string(forKey: Keys.cachedReleaseETag),
        !etag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        self.cachedReleaseETag = etag
      }
      if AppSemanticVersion.isNewer(cached.version, than: self.currentVersion) {
        self.checkState = .updateAvailable(cached)
      }
    }

    let storedCustomToken = Self.readStoredCustomToken(from: self.secureStore)
    self.hasCustomGitHubToken = storedCustomToken != nil
    if storedCustomToken != nil {
      let cachedLogin = defaults.string(forKey: Keys.customTokenUsername)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      self.customTokenLogin = cachedLogin?.isEmpty == false ? cachedLogin : nil
    } else {
      self.customTokenLogin = nil
      defaults.removeObject(forKey: Keys.customTokenUsername)
    }
  }

  /// 绑定当前应用的后端状态与设置存储，供复用当前后端 GitHub Gist 令牌时动态解析上下文。
  func bindGistTokenContext(
    appState: AppState,
    settingsStore: SettingsStore? = nil
  ) {
    let localDefaults = defaults
    let localSecureStore = secureStore
    gistContextProvider = { [weak appState, weak settingsStore] in
      guard let profile = appState?.currentProfile else {
        return AppUpdateGistTokenSnapshot(
          profileID: nil,
          profileName: nil,
          syncPlatform: nil,
          token: nil
        )
      }

      if let settingsStore,
        settingsStore.boundProfileID == profile.id,
        settingsStore.hasLoadedRemoteSettings
      {
        let token = settingsStore.draft.gistToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateGistTokenSnapshot(
          profileID: profile.id,
          profileName: profile.name,
          syncPlatform: settingsStore.draft.syncPlatform,
          token: token.isEmpty ? nil : token
        )
      }

      let cachedPlatform = SettingsStore.cachedSyncPlatform(
        for: profile.id,
        defaults: localDefaults
      )
      let cachedToken = SettingsStore.cachedGistToken(
        for: profile.id,
        secureStore: localSecureStore
      )
      return AppUpdateGistTokenSnapshot(
        profileID: profile.id,
        profileName: profile.name,
        syncPlatform: cachedPlatform,
        token: cachedToken
      )
    }
    notifyGistTokenContextChanged()
  }

  /// 自定义 Gist 令牌上下文提供者（供测试或特殊环境注入）。
  func setGistContextProvider(
    _ provider: (@MainActor () -> AppUpdateGistTokenSnapshot)?
  ) {
    gistContextProvider = provider
    notifyGistTokenContextChanged()
  }

  /// 通知依赖当前后端 Gist 令牌状态的视图刷新。
  func notifyGistTokenContextChanged() {
    gistContextRevision &+= 1
  }

  /// 当前激活后端的 GitHub Gist 令牌复用可用性。
  func currentGistTokenAvailability() -> AppUpdateGistTokenAvailability {
    _ = gistContextRevision
    guard let snapshot = gistContextProvider?() else {
      return .noActiveBackend
    }
    return Self.resolveGistTokenAvailability(from: snapshot)
  }

  /// 按当前来源模式解析可用于 `api.github.com` 的有效令牌（经 GitLab 防误发守卫）。
  func resolveEffectiveGitHubToken() -> String? {
    let candidate: String? =
      switch githubTokenSource {
      case .none:
        nil
      case .reuseGistToken:
        currentGistTokenAvailability().usableToken
      case .custom:
        Self.readStoredCustomToken(from: secureStore)
      }
    guard let token = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
      !token.isEmpty,
      !Self.isLikelyGitLabToken(token)
    else {
      return nil
    }
    return token
  }

  /// 关于页与配置页共用的令牌当前状态摘要。
  var tokenStatusSummary: String {
    _ = gistContextRevision
    switch githubTokenSource {
    case .none:
      return L10n.tr("未配置（匿名 60 次/小时）")

    case .reuseGistToken:
      switch currentGistTokenAvailability() {
      case .available(_, let profileName):
        if let profileName, !profileName.isEmpty {
          return L10n.tr("已复用 GitHub Gist 令牌 · %@", profileName)
        }
        return L10n.tr("已复用 GitHub Gist 令牌")
      case .unsupportedPlatform:
        return L10n.tr("当前后端使用 GitLab 同步，无法复用为 GitHub 令牌")
      case .missingToken:
        return L10n.tr("当前后端尚未配置 Gist 令牌")
      case .noActiveBackend:
        return L10n.tr("尚未连接后端，无法复用 Gist 令牌")
      }

    case .custom:
      if hasCustomGitHubToken {
        if let login = customTokenLogin, !login.isEmpty {
          return L10n.tr("已配置独立令牌 · @%@", login)
        }
        return L10n.tr("已配置独立令牌（5,000 次/小时）")
      }
      return L10n.tr("未保存独立令牌（将按匿名方式检查）")
    }
  }

  /// 当前检测到的可用新版本（若无则返回 nil）。
  var availableRelease: AppReleaseInfo? {
    if case .updateAvailable(let release) = checkState {
      return release
    }
    return nil
  }

  var hasAvailableUpdate: Bool {
    availableRelease != nil
  }

  var isChecking: Bool {
    checkState == .checking
  }

  /// 关于页主状态标题。
  var statusHeadline: String {
    switch checkState {
    case .idle:
      L10n.tr("当前版本 v%@", currentVersion)
    case .checking:
      L10n.tr("正在检查更新…")
    case .upToDate:
      L10n.tr("已是最新版本")
    case .updateAvailable(let release):
      L10n.tr("发现新版本 v%@", release.version)
    case .noReleasePublished:
      L10n.tr("已是最新版本")
    case .failed:
      if lastFailureDetail?.isRateLimited == true {
        L10n.tr("GitHub API 访问受限")
      } else if lastFailureDetail?.isInvalidToken == true {
        L10n.tr("GitHub 令牌无效")
      } else {
        L10n.tr("检查更新失败")
      }
    }
  }

  /// 关于页副标题（上次检查时间或简要错误原因）。
  func statusSubtitle(now: Date = .now) -> String {
    switch checkState {
    case .checking:
      L10n.tr("正在连接 GitHub Releases 获取版本信息")
    case .noReleasePublished:
      L10n.tr("仓库暂未发布正式 Release · %@", Self.relativeLastCheckedText(for: lastCheckedAt, now: now))
    case .failed(let message):
      lastFailureDetail?.shortSummary() ?? message
    case .idle, .upToDate, .updateAvailable:
      Self.relativeLastCheckedText(for: lastCheckedAt, now: now)
    }
  }

  /// 启动自动检查更新（受自动检查偏好保护，且在单元测试环境下默认跳过真实外网请求）。
  func checkOnLaunchIfNeeded() {
    guard autoCheckUpdates, !hasCheckedOnLaunch, !isRunningUnitTests else { return }
    hasCheckedOnLaunch = true
    Task { @MainActor [weak self] in
      await self?.checkForUpdates(manual: false)
    }
  }

  /// 执行 GitHub Releases 最新版本检查（支持 ETag 304 零配额命中、令牌鉴权与限流详情解析）。
  @discardableResult
  func checkForUpdates(manual: Bool) async -> CheckState {
    if checkState == .checking { return checkState }
    let previousState = checkState
    let previousFailure = lastFailureDetail
    checkState = .checking

    let resolvedToken = resolveEffectiveGitHubToken()
    let usedToken = resolvedToken != nil

    do {
      let allowETag = latestRelease != nil && cachedReleaseETag != nil
      let (data, response) = try await fetchLatestReleaseResponse(
        token: resolvedToken,
        etag: allowETag ? cachedReleaseETag : nil
      )
      return try await handleLatestReleaseResponse(
        data: data,
        response: response,
        token: resolvedToken,
        usedToken: usedToken,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure,
        canRetryWithoutETag: allowETag
      )
    } catch is CancellationError {
      checkState = previousState == .checking ? .idle : previousState
      lastFailureDetail = previousFailure
      return checkState
    } catch {
      let detail = AppUpdateFailureDetail.network(error.localizedDescription)
      applyFailure(
        detail,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure
      )
      return checkState
    }
  }

  /// 保存并验证独立 GitHub 个人访问令牌（仅验证通过后加密落盘至本地保险库）。
  @discardableResult
  func saveAndVerifyCustomToken(_ rawToken: String) async -> AppUpdateTokenValidationState {
    let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      let failed = AppUpdateTokenValidationState.failed(L10n.tr("请输入 GitHub 个人访问令牌"))
      tokenValidationState = failed
      return failed
    }
    guard !Self.isLikelyGitLabToken(trimmed) else {
      let failed = AppUpdateTokenValidationState.failed(
        L10n.tr("检测到 GitLab 令牌格式，请输入有效的 GitHub 个人访问令牌")
      )
      tokenValidationState = failed
      return failed
    }

    tokenValidationState = .checking
    let result = await verifyAndFetchRateLimit(token: trimmed)

    switch result {
    case .verified(let verified):
      do {
        try secureStore.set(Data(trimmed.utf8), for: Keys.customGitHubTokenVaultKey)
      } catch {
        let failed = AppUpdateTokenValidationState.failed(
          L10n.tr("保存独立令牌至本地保险库失败：%@", error.localizedDescription)
        )
        tokenValidationState = failed
        return failed
      }

      hasCustomGitHubToken = true
      customTokenLogin = verified.login
      if let login = verified.login, !login.isEmpty {
        defaults.set(login, forKey: Keys.customTokenUsername)
      } else {
        defaults.removeObject(forKey: Keys.customTokenUsername)
      }
      githubTokenSource = .custom
      lastRateLimit = verified.rateLimit
      tokenValidationState = .verified(verified)
      return tokenValidationState

    case .failed, .idle, .checking:
      tokenValidationState = result
      return result
    }
  }

  /// 移除已保存的独立 GitHub 个人访问令牌。
  @discardableResult
  func removeCustomGitHubToken() -> Bool {
    do {
      try secureStore.removeValue(for: Keys.customGitHubTokenVaultKey)
    } catch {
      tokenValidationState = .failed(
        L10n.tr("移除独立令牌失败：%@", error.localizedDescription)
      )
      return false
    }
    hasCustomGitHubToken = false
    customTokenLogin = nil
    defaults.removeObject(forKey: Keys.customTokenUsername)
    if githubTokenSource == .custom {
      githubTokenSource = .none
    }
    lastRateLimit = nil
    tokenValidationState = .idle
    return true
  }

  /// 按当前生效的令牌来源查询 GitHub API 实时配额（调用 `/rate_limit`，不消耗核心配额）。
  @discardableResult
  func fetchCurrentRateLimit() async -> AppUpdateTokenValidationState {
    let token: String?
    switch githubTokenSource {
    case .none:
      token = nil

    case .reuseGistToken:
      switch currentGistTokenAvailability() {
      case .available(let gistToken, _):
        token = gistToken
      case .unsupportedPlatform:
        let failed = AppUpdateTokenValidationState.failed(
          L10n.tr("当前后端使用 GitLab 同步，无法复用为 GitHub 令牌")
        )
        tokenValidationState = failed
        return failed
      case .missingToken:
        let failed = AppUpdateTokenValidationState.failed(
          L10n.tr("当前后端尚未配置 Gist 令牌，请前往同步与备份填写或改用独立令牌")
        )
        tokenValidationState = failed
        return failed
      case .noActiveBackend:
        let failed = AppUpdateTokenValidationState.failed(
          L10n.tr("当前尚未连接后端，无法复用 Gist 令牌")
        )
        tokenValidationState = failed
        return failed
      }

    case .custom:
      guard let stored = Self.readStoredCustomToken(from: secureStore) else {
        let failed = AppUpdateTokenValidationState.failed(
          L10n.tr("尚未保存独立 GitHub 令牌，请先输入并点击保存验证")
        )
        tokenValidationState = failed
        return failed
      }
      token = stored
    }

    tokenValidationState = .checking
    let result = await verifyAndFetchRateLimit(token: token)
    if case .verified(let verified) = result {
      lastRateLimit = verified.rateLimit
      if githubTokenSource == .custom, let login = verified.login, !login.isEmpty {
        customTokenLogin = login
        defaults.set(login, forKey: Keys.customTokenUsername)
      }
    }
    tokenValidationState = result
    return result
  }

  private func fetchLatestReleaseResponse(
    token: String?,
    etag: String?
  ) async throws -> (Data, HTTPURLResponse) {
    let request = Self.makeGitHubAPIRequest(
      url: Self.latestReleaseAPIURL,
      token: token,
      etag: etag,
      userAgent: "SubStoreMac/\(currentVersion)"
    )
    return try await fetcher.fetchData(from: request)
  }

  private func handleLatestReleaseResponse(
    data: Data,
    response: HTTPURLResponse,
    token: String?,
    usedToken: Bool,
    manual: Bool,
    previousState: CheckState,
    previousFailure: AppUpdateFailureDetail?,
    canRetryWithoutETag: Bool
  ) async throws -> CheckState {
    let now = Date()
    let parsedRateLimit = Self.parseRateLimitHeaders(
      from: response,
      usedToken: usedToken,
      authenticatedLogin: usedToken && githubTokenSource == .custom ? customTokenLogin : nil,
      now: now
    )
    if let parsedRateLimit {
      lastRateLimit = parsedRateLimit
    }

    switch response.statusCode {
    case 200:
      let release = try Self.parseRelease(from: data, hostArch: hostArchitecture)
      recordLastCheckedAt(now)
      latestRelease = release
      if let encoded = try? JSONEncoder().encode(release) {
        defaults.set(encoded, forKey: Keys.cachedLatestRelease)
      }
      updateCachedETag(response.value(forHTTPHeaderField: "ETag"))
      lastFailureDetail = nil
      if AppSemanticVersion.isNewer(release.version, than: currentVersion) {
        checkState = .updateAvailable(release)
      } else {
        checkState = .upToDate(release)
      }
      return checkState

    case 304:
      if let cached = latestRelease {
        recordLastCheckedAt(now)
        lastFailureDetail = nil
        if AppSemanticVersion.isNewer(cached.version, than: currentVersion) {
          checkState = .updateAvailable(cached)
        } else {
          checkState = .upToDate(cached)
        }
        return checkState
      }
      // 异常状态：无本地缓存却收到 304，清除 ETag 后降级重新请求一次
      updateCachedETag(nil)
      if canRetryWithoutETag {
        let (retryData, retryResponse) = try await fetchLatestReleaseResponse(
          token: token,
          etag: nil
        )
        return try await handleLatestReleaseResponse(
          data: retryData,
          response: retryResponse,
          token: token,
          usedToken: usedToken,
          manual: manual,
          previousState: previousState,
          previousFailure: previousFailure,
          canRetryWithoutETag: false
        )
      }
      let detail = AppUpdateFailureDetail.httpStatus(304)
      applyFailure(
        detail,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure
      )
      return checkState

    case 404:
      recordLastCheckedAt(now)
      updateCachedETag(nil)
      lastFailureDetail = nil
      checkState = .noReleasePublished
      return checkState

    case 401:
      let detail = AppUpdateFailureDetail.invalidToken
      applyFailure(
        detail,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure
      )
      return checkState

    case 403, 429:
      let detail: AppUpdateFailureDetail
      if Self.isRateLimitResponse(statusCode: response.statusCode, response: response, data: data) {
        detail = .rateLimited(resetAt: parsedRateLimit?.resetAt, usedToken: usedToken)
      } else {
        detail = .httpStatus(response.statusCode)
      }
      applyFailure(
        detail,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure
      )
      return checkState

    default:
      let detail = AppUpdateFailureDetail.httpStatus(response.statusCode)
      applyFailure(
        detail,
        manual: manual,
        previousState: previousState,
        previousFailure: previousFailure
      )
      return checkState
    }
  }

  private func verifyAndFetchRateLimit(token: String?) async -> AppUpdateTokenValidationState {
    let sanitizedToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let sanitizedToken, Self.isLikelyGitLabToken(sanitizedToken) {
      return .failed(L10n.tr("检测到 GitLab 令牌格式，请输入有效的 GitHub 个人访问令牌"))
    }
    let usedToken = sanitizedToken?.isEmpty == false

    let rateRequest = Self.makeGitHubAPIRequest(
      url: Self.rateLimitAPIURL,
      token: sanitizedToken,
      etag: nil,
      userAgent: "SubStoreMac/\(currentVersion)"
    )

    do {
      let (data, response) = try await fetcher.fetchData(from: rateRequest)
      let now = Date()

      switch response.statusCode {
      case 200:
        let coreBucket = try? JSONDecoder().decode(GitHubRateLimitResponsePayload.self, from: data)
          .resources.core
        let headerRateLimit = Self.parseRateLimitHeaders(
          from: response,
          usedToken: usedToken,
          authenticatedLogin: nil,
          now: now
        )
        let limit = coreBucket?.limit ?? headerRateLimit?.limit ?? (usedToken ? 5_000 : 60)
        let remaining = coreBucket?.remaining ?? headerRateLimit?.remaining ?? 0
        let resetAt =
          coreBucket.map { Date(timeIntervalSince1970: $0.reset) } ?? headerRateLimit?.resetAt

        var login: String?
        if usedToken, let sanitizedToken {
          login = await fetchAuthenticatedUserLogin(token: sanitizedToken)
        }

        let rateLimitInfo = AppUpdateRateLimitInfo(
          limit: limit,
          remaining: remaining,
          resetAt: resetAt,
          usedToken: usedToken,
          authenticatedLogin: login,
          updatedAt: now
        )
        return .verified(
          AppUpdateTokenValidationResult(
            rateLimit: rateLimitInfo,
            login: login,
            usedToken: usedToken
          )
        )

      case 401:
        return .failed(L10n.tr("GitHub 令牌无效或已过期，请检查后重试"))

      case 403, 429:
        let headerRate = Self.parseRateLimitHeaders(
          from: response,
          usedToken: usedToken,
          now: now
        )
        if Self.isRateLimitResponse(statusCode: response.statusCode, response: response, data: data)
        {
          let detail = AppUpdateFailureDetail.rateLimited(
            resetAt: headerRate?.resetAt,
            usedToken: usedToken
          )
          return .failed(detail.shortSummary())
        }
        return .failed(L10n.tr("验证失败（HTTP %lld）", response.statusCode))

      default:
        return .failed(L10n.tr("验证失败（HTTP %lld）", response.statusCode))
      }
    } catch is CancellationError {
      return .idle
    } catch {
      return .failed(L10n.tr("无法连接 GitHub：%@", error.localizedDescription))
    }
  }

  /// 尝试读取令牌所属 GitHub 登录名；若 Fine-grained PAT 无 user 权限（如 403/404）优雅降级为 nil，不视为失败。
  private func fetchAuthenticatedUserLogin(token: String) async -> String? {
    guard !Self.isLikelyGitLabToken(token) else { return nil }
    let userRequest = Self.makeGitHubAPIRequest(
      url: Self.userAPIURL,
      token: token,
      etag: nil,
      userAgent: "SubStoreMac/\(currentVersion)"
    )
    do {
      let (data, response) = try await fetcher.fetchData(from: userRequest)
      guard response.statusCode == 200 else { return nil }
      let payload = try JSONDecoder().decode(GitHubUserResponsePayload.self, from: data)
      let trimmed = payload.login.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    } catch {
      return nil
    }
  }

  private func recordLastCheckedAt(_ date: Date) {
    lastCheckedAt = date
    defaults.set(date.timeIntervalSince1970, forKey: Keys.lastCheckedAt)
  }

  private func updateCachedETag(_ etag: String?) {
    let trimmed = etag?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let trimmed, !trimmed.isEmpty {
      cachedReleaseETag = trimmed
      defaults.set(trimmed, forKey: Keys.cachedReleaseETag)
    } else {
      cachedReleaseETag = nil
      defaults.removeObject(forKey: Keys.cachedReleaseETag)
    }
  }

  private func applyFailure(
    _ detail: AppUpdateFailureDetail,
    manual: Bool,
    previousState: CheckState,
    previousFailure: AppUpdateFailureDetail?
  ) {
    if manual {
      lastFailureDetail = detail
      checkState = .failed(detail.shortSummary())
    } else {
      checkState = previousState == .checking ? .idle : previousState
      lastFailureDetail = previousFailure
    }
  }

  /// 打开更新详情弹窗。
  func presentUpdateSheet() {
    showsUpdateSheet = true
  }

  /// 取消正在进行的下载或安装准备流程。
  func cancelInstall() {
    activeDownloadController?.cancel()
    activeDownloadController = nil
    activeInstallTask?.cancel()
    activeInstallTask = nil
    installState = .idle
  }

  /// 下载指定版本并执行校验、提取与自动重启替换安装。
  func downloadAndInstall(_ release: AppReleaseInfo) {
    guard !installState.isBusy else { return }
    guard let downloadURL = release.downloadURL else {
      installState = .failed(AppUpdateError.missingAsset.localizedDescription)
      return
    }

    activeInstallTask?.cancel()
    installState = .downloading(progress: 0, receivedBytes: 0, totalBytes: release.assetSize ?? 0)

    activeInstallTask = Task { @MainActor [weak self] in
      guard let self else { return }
      await self.runDownloadAndInstallPipeline(release: release, downloadURL: downloadURL)
    }
  }

  /// 在 Finder 中展示下载的安装包。
  func revealDownloadedFile(_ fileURL: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
  }

  /// 直接使用系统默认方式打开已下载的 DMG/ZIP 安装包。
  func openDownloadedFile(_ fileURL: URL) {
    NSWorkspace.shared.open(fileURL)
  }

  // MARK: - 下载与自动重启安装流水线

  private func runDownloadAndInstallPipeline(release: AppReleaseInfo, downloadURL: URL) async {
    let fileManager = FileManager.default
    let workDir = fileManager.temporaryDirectory
      .appendingPathComponent("SubStoreMacUpdate-\(UUID().uuidString)", isDirectory: true)

    do {
      try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
      let assetFilename = release.assetName ?? downloadURL.lastPathComponent
      let destinationURL = workDir.appendingPathComponent(assetFilename)

      let controller = AppUpdateDownloadController(
        userAgent: "SubStoreMac/\(currentVersion)"
      ) { [weak self] progress, received, total in
        Task { @MainActor [weak self] in
          guard let self, case .downloading = self.installState else { return }
          self.installState = .downloading(
            progress: progress,
            receivedBytes: received,
            totalBytes: total
          )
        }
      }
      activeDownloadController = controller
      defer { activeDownloadController = nil }

      try await controller.download(from: downloadURL, to: destinationURL)
      try Task.checkCancellation()

      // 若附带 SHA-256 校验文件，强制校验完整性
      if let shaURL = release.sha256AssetURL {
        installState = .verifying
        var shaRequest = URLRequest(url: shaURL)
        shaRequest.timeoutInterval = 15
        shaRequest.setValue("SubStoreMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (shaData, shaResponse) = try await fetcher.fetchData(from: shaRequest)
        if shaResponse.statusCode == 200,
          let shaText = String(data: shaData, encoding: .utf8),
          let expected = Self.parseSHA256Digest(from: shaText, expectedFilename: assetFilename)
        {
          let actual = try await Task.detached(priority: .userInitiated) {
            try Self.sha256Hex(of: destinationURL)
          }.value
          guard actual.lowercased() == expected.lowercased() else {
            try? fileManager.removeItem(at: workDir)
            installState = .failed(
              AppUpdateError.sha256Mismatch(expected: expected, actual: actual).localizedDescription
            )
            return
          }
        }
      }

      try Task.checkCancellation()

      // 开发构建（Xcode DerivedData）或非 .app 环境保护：绝不误替换工程目录
      let currentBundleURL = Bundle.main.bundleURL
      if Self.isDevelopmentBuildLocation(currentBundleURL) {
        let manualURL = Self.copyPackageForManualInstall(from: destinationURL) ?? destinationURL
        installState = .readyForManualInstall(
          fileURL: manualURL,
          message: L10n.tr("当前运行于 Xcode 开发目录，已为您安全下载并校验安装包，可点击下方按钮打开或手动安装。")
        )
        return
      }

      // 解压提取 .app
      installState = .extracting
      let extractedAppURL: URL
      do {
        extractedAppURL = try await Task.detached(priority: .userInitiated) {
          try Self.extractAppBundle(from: destinationURL, workDirectory: workDir)
        }.value
      } catch {
        let manualURL = Self.copyPackageForManualInstall(from: destinationURL) ?? destinationURL
        installState = .readyForManualInstall(
          fileURL: manualURL,
          message: L10n.tr("系统安全策略限制了自动挂载安装包，已完成下载与校验，请点击下方「打开安装包」手动拖入应用程序。")
        )
        return
      }

      try Task.checkCancellation()
      guard Self.validateExtractedAppBundle(at: extractedAppURL) else {
        try? fileManager.removeItem(at: workDir)
        installState = .failed(AppUpdateError.invalidAppBundle.localizedDescription)
        return
      }

      // 准备脱离父进程的重启替换脚本
      installState = .installing
      let scriptURL = workDir.appendingPathComponent("install-update.sh")
      let scriptContent = Self.buildRestartReplaceScript(
        pid: ProcessInfo.processInfo.processIdentifier,
        sourceAppURL: extractedAppURL,
        targetAppURL: currentBundleURL,
        cleanupDirectoryURL: workDir
      )
      try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
      try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

      let parentDir = currentBundleURL.deletingLastPathComponent()
      let launched: Bool
      if fileManager.isWritableFile(atPath: parentDir.path)
        && fileManager.isWritableFile(atPath: currentBundleURL.path)
      {
        launched = Self.launchDetachedShellScript(at: scriptURL)
      } else {
        launched = Self.launchScriptWithAdministratorPrivileges(at: scriptURL)
      }

      handleRestartReplaceScriptLaunchResult(
        launched: launched,
        fallbackPackageURL: destinationURL
      )
    } catch is CancellationError {
      try? fileManager.removeItem(at: workDir)
      installState = .idle
    } catch let urlError as URLError where urlError.code == .cancelled {
      try? fileManager.removeItem(at: workDir)
      installState = .idle
    } catch {
      try? fileManager.removeItem(at: workDir)
      installState = .failed(L10n.tr("更新失败：%@", error.localizedDescription))
    }
  }

  /// 处理替换脚本拉起结果：拉起成功后解除模态阻塞并退出以让脚本完成替换；失败则降级为手动安装提示。
  func handleRestartReplaceScriptLaunchResult(
    launched: Bool,
    fallbackPackageURL: URL,
    driver: AppUpdateTerminationDriver? = nil,
    forceExitDelay: TimeInterval? = nil
  ) {
    if launched {
      triggerTerminationForUpdateRestart(
        driver: driver,
        forceExitDelay: forceExitDelay ?? self.forceExitDelay
      )
    } else {
      let manualURL =
        Self.copyPackageForManualInstall(from: fallbackPackageURL) ?? fallbackPackageURL
      installState = .readyForManualInstall(
        fileURL: manualURL,
        message: L10n.tr("未能自动替换当前应用程序（可能未授予管理员权限或受沙盒限制），请点击下方按钮打开安装包手动拖入「应用程序」。")
      )
    }
  }

  /// 更新替换脚本拉起成功后的退出编排：
  /// 1. 关闭更新弹窗绑定状态；
  /// 2. 主动解除所有已附着 AppKit 模态 Sheet（含嵌套 Sheet）与模态窗口会话；
  /// 3. 下一主线程微拍触发 `NSApp.terminate(nil)` 标准优雅退出；
  /// 4. 安排短延迟兜底强退（默认 `0.6s`），非单元测试环境下执行 `Darwin.exit(0)`。
  func triggerTerminationForUpdateRestart(
    driver: AppUpdateTerminationDriver? = nil,
    forceExitDelay: TimeInterval? = nil
  ) {
    // 第 1 步：立即关闭 SwiftUI 更新弹窗状态
    showsUpdateSheet = false

    let activeDriver = driver ?? terminationDriver
    let usesInjectedDriver = (driver != nil) || hasCustomTerminationDriver
    let allowLiveProcessExit = !isRunningUnitTests && !Self.isXCTestProcess
    let resolvedDelay = max(0, forceExitDelay ?? self.forceExitDelay)

    // 第 2 步：主动解除所有已附着的 AppKit 模态 Sheet 与模态窗口阻塞
    _ = activeDriver.dismissModalPresentations()

    // 单元测试环境且未使用注入测试桩时，严禁触发真实 NSApp.terminate 或 Darwin.exit(0)
    guard allowLiveProcessExit || usesInjectedDriver else {
      return
    }

    // 第 3 步：在解除模态后的下一主线程微拍发起标准优雅退出，并在退出前再做一次模态清理兜底
    activeDriver.scheduleOnMainNextTick {
      _ = activeDriver.dismissModalPresentations()
      activeDriver.requestGracefulTermination()
    }

    // 第 4 步：设置短延迟兜底强退，彻底杜绝任何弹窗/未保存编辑/系统面板卡死替换脚本
    activeDriver.scheduleForceExit(resolvedDelay) {
      activeDriver.forceExit()
    }
  }

  /// 遍历并主动结束所有窗口上的附着模态 Sheet（含多层嵌套 Sheet），若存在活动模态窗口则中止模态循环。
  @discardableResult
  static func dismissAllAppKitModalPresentations(
    windows: [NSWindow]? = nil,
    modalWindow: NSWindow? = nil,
    inspectLiveModalWindow: Bool = true,
    abortModal: (() -> Void)? = nil
  ) -> Int {
    let targetWindows = windows ?? (NSApp?.windows ?? [])
    var dismissedCount = 0
    var endedSheetIDs = Set<ObjectIdentifier>()

    for rootWindow in targetWindows {
      var chain: [(parent: NSWindow, sheet: NSWindow)] = []
      var visitedInChain: Set<ObjectIdentifier> = [ObjectIdentifier(rootWindow)]
      var currentParent = rootWindow

      while let sheet = currentParent.attachedSheet {
        let sheetID = ObjectIdentifier(sheet)
        guard visitedInChain.insert(sheetID).inserted else { break }
        chain.append((parent: currentParent, sheet: sheet))
        currentParent = sheet
      }

      // 由最内层嵌套 Sheet 向外逐层关闭，避免外层先关闭导致嵌套阻塞残留
      for pair in chain.reversed() {
        let sheetID = ObjectIdentifier(pair.sheet)
        guard endedSheetIDs.insert(sheetID).inserted else { continue }
        pair.parent.endSheet(pair.sheet)
        dismissedCount += 1
      }
    }

    // 兜底处理仅持有 sheetParent 引用但未在父窗口 attachedSheet 链中命中的 Sheet
    for window in targetWindows {
      guard let parent = window.sheetParent else { continue }
      let sheetID = ObjectIdentifier(window)
      guard endedSheetIDs.insert(sheetID).inserted else { continue }
      parent.endSheet(window)
      dismissedCount += 1
    }

    let resolvedModalWindow = modalWindow ?? (inspectLiveModalWindow ? NSApp?.modalWindow : nil)
    if resolvedModalWindow != nil {
      if let abortModal {
        abortModal()
      } else {
        NSApp?.abortModal()
      }
    }

    return dismissedCount
  }

  // MARK: - 纯函数解析、校验与构建工具（全覆盖单元测试）

  /// 检测令牌是否明显属于 GitLab（严禁发送至 `api.github.com`）。
  nonisolated static func isLikelyGitLabToken(_ token: String) -> Bool {
    let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !lower.isEmpty else { return false }
    let gitLabPrefixes = ["glpat-", "gldt-", "glrt-", "glcbt-", "glsoat-", "glim-"]
    return gitLabPrefixes.contains { lower.hasPrefix($0) }
  }

  /// 解析当前后端 Gist 令牌是否可安全复用于 GitHub API。
  nonisolated static func resolveGistTokenAvailability(
    from snapshot: AppUpdateGistTokenSnapshot
  ) -> AppUpdateGistTokenAvailability {
    guard snapshot.profileID != nil else {
      return .noActiveBackend
    }

    let normalizedPlatform =
      snapshot.syncPlatform?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased() ?? ""

    if normalizedPlatform == "gitlab" {
      return .unsupportedPlatform(platform: "gitlab", profileName: snapshot.profileName)
    }

    if !normalizedPlatform.isEmpty && normalizedPlatform != "github" {
      return .unsupportedPlatform(
        platform: normalizedPlatform,
        profileName: snapshot.profileName
      )
    }

    guard let rawToken = snapshot.token?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawToken.isEmpty
    else {
      return .missingToken(profileName: snapshot.profileName)
    }

    if isLikelyGitLabToken(rawToken) {
      return .unsupportedPlatform(platform: "gitlab", profileName: snapshot.profileName)
    }

    return .available(token: rawToken, profileName: snapshot.profileName)
  }

  /// 构造标准 GitHub REST API 请求（按需附加 Bearer 鉴权与 `If-None-Match` ETag）。
  nonisolated static func makeGitHubAPIRequest(
    url: URL,
    token: String?,
    etag: String?,
    userAgent: String
  ) -> URLRequest {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue(githubAPIVersion, forHTTPHeaderField: "X-GitHub-Api-Version")
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines),
      !token.isEmpty,
      !isLikelyGitLabToken(token)
    {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let etag = etag?.trimmingCharacters(in: .whitespacesAndNewlines), !etag.isEmpty {
      request.setValue(etag, forHTTPHeaderField: "If-None-Match")
    }
    return request
  }

  /// 从 HTTP 响应头解析 GitHub Rate Limit 信息。
  nonisolated static func parseRateLimitHeaders(
    from response: HTTPURLResponse,
    usedToken: Bool,
    authenticatedLogin: String? = nil,
    now: Date = .now
  ) -> AppUpdateRateLimitInfo? {
    let limit = response.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap(Int.init)
    let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init)
    let resetTimestamp = response.value(forHTTPHeaderField: "X-RateLimit-Reset")
      .flatMap(TimeInterval.init)

    guard limit != nil || remaining != nil || resetTimestamp != nil else {
      return nil
    }

    return AppUpdateRateLimitInfo(
      limit: limit ?? (usedToken ? 5_000 : 60),
      remaining: remaining ?? 0,
      resetAt: resetTimestamp.map { Date(timeIntervalSince1970: $0) },
      usedToken: usedToken,
      authenticatedLogin: authenticatedLogin,
      updatedAt: now
    )
  }

  /// 精准区分真正的 GitHub API 限流（429、或 403 且 Remaining == 0 / Retry-After / 响应体含 rate limit）与普通 403。
  nonisolated static func isRateLimitResponse(
    statusCode: Int,
    response: HTTPURLResponse,
    data: Data
  ) -> Bool {
    if statusCode == 429 {
      return true
    }
    guard statusCode == 403 else {
      return false
    }
    if let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining")
      .flatMap(Int.init),
      remaining == 0
    {
      return true
    }
    if let retryAfter = response.value(forHTTPHeaderField: "Retry-After"),
      !retryAfter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return true
    }
    if let body = String(data: data, encoding: .utf8)?.lowercased(),
      body.contains("rate limit")
    {
      return true
    }
    return false
  }

  /// 按当前应用语言环境将配额重置时间格式化为 `HH:mm`。
  nonisolated static func formattedResetTime(
    _ date: Date,
    locale: Locale = AppLocalization.currentLocale,
    timeZone: TimeZone = .current
  ) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
  }

  private nonisolated static func readStoredCustomToken(
    from secureStore: any SecureStoring
  ) -> String? {
    guard let data = try? secureStore.data(for: Keys.customGitHubTokenVaultKey),
      let token = String(data: data, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !token.isEmpty
    else {
      return nil
    }
    return token
  }

  /// 当前运行架构标识（`arm64` / `x86_64`）。
  nonisolated static var currentArchitectureName: String {
    #if arch(arm64)
      "arm64"
    #elseif arch(x86_64)
      "x86_64"
    #else
      "unknown"
    #endif
  }

  /// 当前 macOS 系统版本与架构简明字符串（用于关于页顶部品牌卡）。
  nonisolated static var systemPlatformSummary: String {
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let version =
      os.patchVersion > 0
      ? "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
      : "\(os.majorVersion).\(os.minorVersion)"
    return "macOS \(version) (\(currentArchitectureName))"
  }

  /// 解析 GitHub Latest Release JSON 响应。
  nonisolated static func parseRelease(
    from data: Data,
    hostArch: String = currentArchitectureName
  ) throws -> AppReleaseInfo {
    let payload = try JSONDecoder().decode(GitHubLatestReleasePayload.self, from: data)
    let normalizedVersion =
      payload.tagName.hasPrefix("v") || payload.tagName.hasPrefix("V")
      ? String(payload.tagName.dropFirst())
      : payload.tagName

    let selectedAsset = selectBestAsset(from: payload.assets, hostArch: hostArch)
    let shaAsset = selectedAsset.flatMap { selectSHA256Asset(for: $0, in: payload.assets) }

    let publishedDate: Date? = payload.publishedAt.flatMap { raw in
      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      if let date = iso.date(from: raw) { return date }
      iso.formatOptions = [.withInternetDateTime]
      return iso.date(from: raw)
    }

    let trimmedTitle = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let title = trimmedTitle.isEmpty ? "Sub-Store v\(normalizedVersion)" : trimmedTitle

    return AppReleaseInfo(
      tagName: payload.tagName,
      version: normalizedVersion,
      title: title,
      releaseNotes: payload.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      publishedAt: publishedDate,
      htmlURL: payload.htmlURL,
      downloadURL: selectedAsset?.browserDownloadURL,
      assetName: selectedAsset?.name,
      assetSize: selectedAsset?.size,
      sha256AssetURL: shaAsset?.browserDownloadURL
    )
  }

  /// 优先挑选当前架构或 universal 的 `.dmg`，其次 `.zip`。
  nonisolated static func selectBestAsset(
    from assets: [GitHubReleaseAsset],
    hostArch: String = currentArchitectureName
  ) -> GitHubReleaseAsset? {
    let normalizedArch = hostArch.lowercased()

    func rank(_ asset: GitHubReleaseAsset) -> Int? {
      let lower = asset.name.lowercased()
      if lower.hasSuffix(".sha256") || lower.hasSuffix(".sha256sum") || lower.hasSuffix(".sig") {
        return nil
      }
      let isDMG = lower.hasSuffix(".dmg")
      let isZIP = lower.hasSuffix(".zip")
      guard isDMG || isZIP else { return nil }

      let base = isDMG ? 0 : 10
      if lower.contains(normalizedArch) {
        return base + 0
      }
      if lower.contains("universal") {
        return base + 1
      }
      // 明确标记其他架构的资产排在后面
      let otherArch = normalizedArch == "arm64" ? "x86_64" : "arm64"
      if lower.contains(otherArch) || lower.contains("intel") && normalizedArch == "arm64" {
        return base + 5
      }
      return base + 2
    }

    return
      assets
      .compactMap { asset -> (asset: GitHubReleaseAsset, score: Int)? in
        guard let score = rank(asset) else { return nil }
        return (asset, score)
      }
      .min { $0.score < $1.score }?
      .asset
  }

  /// 为选定安装包匹配同源 `.sha256` 校验文件。
  nonisolated static func selectSHA256Asset(
    for selectedAsset: GitHubReleaseAsset,
    in assets: [GitHubReleaseAsset]
  ) -> GitHubReleaseAsset? {
    let exactLower = "\(selectedAsset.name.lowercased()).sha256"
    if let exact = assets.first(where: { $0.name.lowercased() == exactLower }) {
      return exact
    }
    let stem = (selectedAsset.name as NSString).deletingPathExtension.lowercased()
    return assets.first { asset in
      let lower = asset.name.lowercased()
      return lower.contains("sha256") && lower.contains(stem)
    }
  }

  /// 从标准 `shasum -a 256` 文本中解析 64 位十六进制 SHA-256 摘要。
  nonisolated static func parseSHA256Digest(
    from text: String,
    expectedFilename: String? = nil
  ) -> String? {
    let lines =
      text
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }

    func extractHex(from line: String) -> String? {
      let token = line.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
      guard token.count == 64,
        token.allSatisfy({ $0.isHexDigit })
      else {
        return nil
      }
      return token.lowercased()
    }

    if let expectedFilename, !expectedFilename.isEmpty {
      let lowerName = expectedFilename.lowercased()
      for line in lines where line.lowercased().contains(lowerName) {
        if let hex = extractHex(from: line) {
          return hex
        }
      }
    }
    for line in lines {
      if let hex = extractHex(from: line) {
        return hex
      }
    }
    return nil
  }

  /// 流式计算文件 SHA-256 十六进制摘要（64KB 分块，零第三方依赖）。
  nonisolated static func sha256Hex(of fileURL: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: fileURL)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
      let chunk = try handle.read(upToCount: 65_536)
      guard let chunk, !chunk.isEmpty else { break }
      hasher.update(data: chunk)
    }
    let digest = hasher.finalize()
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  /// 格式化「上次检查」相对时间文案。
  nonisolated static func relativeLastCheckedText(for date: Date?, now: Date = .now) -> String {
    guard let date else { return L10n.tr("尚未检查更新") }
    let elapsed = max(0, now.timeIntervalSince(date))
    if elapsed < 60 {
      return L10n.tr("上次检查：刚刚")
    }
    if elapsed < 3_600 {
      let minutes = max(1, Int(elapsed / 60))
      return L10n.tr("上次检查：%lld 分钟前", minutes)
    }
    if elapsed < 86_400 {
      let hours = max(1, Int(elapsed / 3_600))
      return L10n.tr("上次检查：%lld 小时前", hours)
    }
    let formattedDate = date.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened)
        .locale(AppLocalization.currentLocale)
    )
    return L10n.tr("上次检查：%@", formattedDate)
  }

  /// 判断当前 `.app` 是否处于 Xcode DerivedData 等开发构建目录（防止误覆盖工程构建产物）。
  nonisolated static func isDevelopmentBuildLocation(_ bundleURL: URL) -> Bool {
    let path = bundleURL.path
    if !path.hasSuffix(".app") { return true }
    if path.contains("/DerivedData/") || path.contains("/.derived-data") { return true }
    if path.contains("/Xcode/Products/") { return true }
    return false
  }

  /// 生成等待当前进程退出、暂存拷贝、原子替换、清除 quarantine 并重启新版的 Shell 脚本。
  nonisolated static func buildRestartReplaceScript(
    pid: Int32,
    sourceAppURL: URL,
    targetAppURL: URL,
    cleanupDirectoryURL: URL,
    launchUID: uid_t = getuid()
  ) -> String {
    let quotedSrc = shellQuote(sourceAppURL.path)
    let quotedDst = shellQuote(targetAppURL.path)
    let quotedStaged = shellQuote("\(targetAppURL.path).substore-new.\(pid)")
    let quotedBackup = shellQuote("\(targetAppURL.path).substore-old.\(pid)")
    let quotedCleanup = shellQuote(cleanupDirectoryURL.path)
    return """
      #!/bin/sh
      set -e
      trap '' HUP

      PID=\(pid)
      LAUNCH_UID=\(launchUID)
      SRC=\(quotedSrc)
      DST=\(quotedDst)
      STAGED=\(quotedStaged)
      BAK=\(quotedBackup)
      TMP=\(quotedCleanup)

      cleanup_staging() {
        /bin/rm -rf "$STAGED" "$TMP" 2>/dev/null || true
      }

      # 等待旧版本进程退出（最多 30 秒）
      i=0
      while /bin/kill -0 "$PID" 2>/dev/null; do
        /bin/sleep 0.2
        i=$((i + 1))
        if [ "$i" -ge 150 ]; then
          cleanup_staging
          exit 1
        fi
      done

      # 先通过 ditto 拷贝至目标同级暂存路径，兼容跨文件系统并保留权限与符号链接
      /bin/rm -rf "$STAGED" "$BAK"
      if ! /usr/bin/ditto "$SRC" "$STAGED"; then
        cleanup_staging
        exit 1
      fi
      /usr/bin/xattr -dr com.apple.quarantine "$STAGED" 2>/dev/null || true

      # 在同一父目录下执行原子备份与替换
      if [ -d "$DST" ]; then
        if ! /bin/mv "$DST" "$BAK"; then
          cleanup_staging
          exit 1
        fi
      fi

      if /bin/mv "$STAGED" "$DST"; then
        /usr/bin/xattr -dr com.apple.quarantine "$DST" 2>/dev/null || true
        /bin/rm -rf "$BAK" "$TMP" 2>/dev/null || true
        if [ "$(/usr/bin/id -u)" -eq 0 ] && [ "$LAUNCH_UID" -ne 0 ]; then
          /bin/launchctl asuser "$LAUNCH_UID" /usr/bin/open -n "$DST" || /usr/bin/open -n "$DST"
        else
          /usr/bin/open -n "$DST"
        fi
      else
        if [ -d "$BAK" ]; then
          /bin/mv "$BAK" "$DST" || true
        fi
        cleanup_staging
        exit 1
      fi
      """
  }

  nonisolated static func validateExtractedAppBundle(at appURL: URL) -> Bool {
    let fm = FileManager.default
    let infoPlist = appURL.appendingPathComponent("Contents/Info.plist")
    let macOSDir = appURL.appendingPathComponent("Contents/MacOS")
    guard fm.fileExists(atPath: infoPlist.path),
      let executables = try? fm.contentsOfDirectory(atPath: macOSDir.path),
      !executables.isEmpty
    else {
      return false
    }
    return executables.contains { name in
      fm.isExecutableFile(atPath: macOSDir.appendingPathComponent(name).path)
    }
  }

  // MARK: - 内部解压与拉起工具

  nonisolated static func extractAppBundle(
    from packageURL: URL,
    workDirectory: URL
  ) throws -> URL {
    let lower = packageURL.lastPathComponent.lowercased()
    let extractedDir = workDirectory.appendingPathComponent("extracted", isDirectory: true)
    try FileManager.default.createDirectory(at: extractedDir, withIntermediateDirectories: true)

    if lower.hasSuffix(".dmg") {
      let mountDir = workDirectory.appendingPathComponent("mount", isDirectory: true)
      try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)

      // 注意：不可同时传 `-quiet` 与 `-plist`，否则 hdiutil 会抑制 plist 输出导致无法解析挂载点。
      let attach = try runProcess(
        executable: "/usr/bin/hdiutil",
        arguments: [
          "attach",
          packageURL.path,
          "-readonly",
          "-nobrowse",
          "-noautoopen",
          "-noverify",
          "-mountpoint",
          mountDir.path,
          "-plist",
        ]
      )
      guard attach.exitCode == 0 else {
        throw AppUpdateError.extractFailed(
          attach.stderr.isEmpty ? L10n.tr("hdiutil attach 失败") : attach.stderr)
      }
      let mountPoint = parseMountPoint(fromHdiutilPlistData: attach.stdoutData) ?? mountDir.path
      defer {
        let normalDetach = try? runProcess(
          executable: "/usr/bin/hdiutil",
          arguments: ["detach", mountPoint, "-quiet"]
        )
        if normalDetach?.exitCode != 0 {
          _ = try? runProcess(
            executable: "/usr/bin/hdiutil",
            arguments: ["detach", mountPoint, "-force", "-quiet"]
          )
        }
      }
      guard FileManager.default.fileExists(atPath: mountPoint) else {
        throw AppUpdateError.extractFailed(L10n.tr("未解析到 DMG 挂载点"))
      }
      guard let mountedApp = findFirstAppBundle(in: URL(fileURLWithPath: mountPoint)) else {
        throw AppUpdateError.invalidAppBundle
      }
      let copiedApp = extractedDir.appendingPathComponent(mountedApp.lastPathComponent)
      let ditto = try runProcess(
        executable: "/usr/bin/ditto",
        arguments: [mountedApp.path, copiedApp.path]
      )
      guard ditto.exitCode == 0 else {
        throw AppUpdateError.extractFailed(
          ditto.stderr.isEmpty ? L10n.tr("ditto 拷贝失败") : ditto.stderr)
      }
      return copiedApp
    }

    if lower.hasSuffix(".zip") {
      let unzip = try runProcess(
        executable: "/usr/bin/ditto",
        arguments: ["-xk", packageURL.path, extractedDir.path]
      )
      guard unzip.exitCode == 0 else {
        throw AppUpdateError.extractFailed(
          unzip.stderr.isEmpty ? L10n.tr("ditto 解压失败") : unzip.stderr)
      }
      guard let foundApp = findFirstAppBundle(in: extractedDir) else {
        throw AppUpdateError.invalidAppBundle
      }
      return foundApp
    }

    throw AppUpdateError.extractFailed(L10n.tr("不支持的安装包格式"))
  }

  nonisolated static func parseMountPoint(fromHdiutilPlistData data: Data) -> String? {
    let xmlMarker = Data("<?xml".utf8)
    let candidateData: Data
    if let range = data.range(of: xmlMarker), range.lowerBound > data.startIndex {
      candidateData = Data(data[range.lowerBound...])
    } else {
      candidateData = data
    }
    guard
      let plist = try? PropertyListSerialization.propertyList(
        from: candidateData,
        options: [],
        format: nil
      ) as? [String: Any],
      let entities = plist["system-entities"] as? [[String: Any]]
    else {
      return nil
    }
    for entity in entities {
      if let point = entity["mount-point"] as? String, !point.isEmpty {
        return point
      }
    }
    return nil
  }

  private nonisolated static func findFirstAppBundle(in directory: URL) -> URL? {
    guard
      let contents = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      )
    else {
      return nil
    }
    if let exact = contents.first(where: {
      $0.lastPathComponent == "Sub Store.app" || $0.lastPathComponent == "SubStoreMac.app"
    }) {
      return exact
    }
    if let topLevel = contents.first(where: { $0.pathExtension.lowercased() == "app" }) {
      return topLevel
    }
    for subdir in contents {
      let isDir = (try? subdir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
      if isDir, let nested = findFirstAppBundle(in: subdir) {
        return nested
      }
    }
    return nil
  }

  private nonisolated static func copyPackageForManualInstall(from sourceURL: URL) -> URL? {
    let fm = FileManager.default
    guard let downloadsDir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
      return nil
    }
    let destination = downloadsDir.appendingPathComponent(sourceURL.lastPathComponent)
    do {
      if fm.fileExists(atPath: destination.path) {
        try fm.removeItem(at: destination)
      }
      try fm.copyItem(at: sourceURL, to: destination)
      return destination
    } catch {
      return nil
    }
  }

  /// 使用 `posix_spawn` + `POSIX_SPAWN_SETSID` 创建独立会话并断开标准 IO，
  /// 确保脚本在 `NSApp.terminate(nil)` 退出原进程后不会被进程组信号一并终止。
  nonisolated static func launchDetachedShellScript(at scriptURL: URL) -> Bool {
    var fileActions: posix_spawn_file_actions_t?
    guard posix_spawn_file_actions_init(&fileActions) == 0 else {
      return false
    }
    defer { posix_spawn_file_actions_destroy(&fileActions) }

    posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)

    var attributes: posix_spawnattr_t?
    guard posix_spawnattr_init(&attributes) == 0 else {
      return false
    }
    defer { posix_spawnattr_destroy(&attributes) }

    guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID)) == 0 else {
      return false
    }

    let argvStrings = ["/bin/sh", scriptURL.path]
    var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
    cArgs.append(nil)
    defer {
      for ptr in cArgs where ptr != nil {
        free(ptr)
      }
    }

    let envStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
    var cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
    cEnv.append(nil)
    defer {
      for ptr in cEnv where ptr != nil {
        free(ptr)
      }
    }

    var childPID: pid_t = 0
    let spawnResult = posix_spawn(
      &childPID,
      "/bin/sh",
      &fileActions,
      &attributes,
      &cArgs,
      &cEnv
    )
    return spawnResult == 0 && childPID > 0
  }

  private static func launchScriptWithAdministratorPrivileges(at scriptURL: URL) -> Bool {
    // 严格先按 shell 单引号转义再按 AppleScript 字符串转义，
    // 同时重定向 stdin/stdout/stderr（</dev/null >/dev/null 2>&1 &）避免 do shell script 阻塞死锁。
    let shellCommand =
      "/usr/bin/nohup /bin/sh \(shellQuote(scriptURL.path)) </dev/null >/dev/null 2>&1 &"
    let escapedForAppleScript =
      shellCommand
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    let appleScriptSource =
      "do shell script \"\(escapedForAppleScript)\" with administrator privileges"
    guard let script = NSAppleScript(source: appleScriptSource) else { return false }
    var errorInfo: NSDictionary?
    _ = script.executeAndReturnError(&errorInfo)
    return errorInfo == nil
  }

  private nonisolated static func runProcess(
    executable: String,
    arguments: [String]
  ) throws -> (exitCode: Int32, stdoutData: Data, stderr: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    try process.run()

    final class DataBox: @unchecked Sendable {
      var data = Data()
    }
    let outBox = DataBox()
    let errBox = DataBox()
    let readGroup = DispatchGroup()

    readGroup.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
      readGroup.leave()
    }

    readGroup.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
      readGroup.leave()
    }

    process.waitUntilExit()
    readGroup.wait()

    let errText =
      String(data: errBox.data, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return (process.terminationStatus, outBox.data, errText)
  }

  private nonisolated static func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
  }

  private enum Keys {
    static let autoUpdateMode = "app.update.auto-mode"
    static let lastCheckedAt = "app.update.last-checked-at"
    static let cachedLatestRelease = "app.update.cached-latest-release"
    static let cachedReleaseETag = "app.update.cached-release-etag"
    static let githubTokenSource = "app.update.github-token-source"
    static let customTokenUsername = "app.update.custom-github-username"
    static let customGitHubTokenVaultKey = "app.update.custom-github-token"
  }
}

// MARK: - 带实时进度的 URLSessionDownloadDelegate 封装

private final class AppUpdateDownloadController: NSObject, URLSessionDownloadDelegate,
  @unchecked Sendable
{
  private let userAgent: String
  private let onProgress: @Sendable (Double, Int64, Int64) -> Void
  private let lock = NSLock()
  private var session: URLSession?
  private var task: URLSessionDownloadTask?
  private var destinationURL: URL?
  private var continuation: CheckedContinuation<Void, any Error>?
  private var isCompleted = false

  init(
    userAgent: String,
    onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
  ) {
    self.userAgent = userAgent
    self.onProgress = onProgress
  }

  func download(from url: URL, to destination: URL) async throws {
    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      let config = URLSessionConfiguration.ephemeral
      config.timeoutIntervalForRequest = 30
      config.timeoutIntervalForResource = 600
      let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
      var request = URLRequest(url: url)
      request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
      let task = session.downloadTask(with: request)

      lock.withLock {
        self.session = session
        self.task = task
        self.destinationURL = destination
        self.continuation = continuation
        self.isCompleted = false
      }
      task.resume()
    }
  }

  func cancel() {
    let activeTask = lock.withLock { task }
    activeTask?.cancel()
  }

  func urlSession(
    _: URLSession,
    downloadTask _: URLSessionDownloadTask,
    didWriteData _: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    let progress: Double
    if totalBytesExpectedToWrite > 0 {
      progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
    } else {
      progress = 0
    }
    onProgress(progress, totalBytesWritten, totalBytesExpectedToWrite)
  }

  func urlSession(
    _: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode)
    {
      finish(with: .failure(AppUpdateError.httpStatus(http.statusCode)))
      return
    }
    guard let destination = lock.withLock({ destinationURL }) else {
      finish(with: .failure(AppUpdateError.invalidResponse))
      return
    }
    do {
      let fm = FileManager.default
      if fm.fileExists(atPath: destination.path) {
        try fm.removeItem(at: destination)
      }
      try fm.moveItem(at: location, to: destination)
      finish(with: .success(()))
    } catch {
      finish(with: .failure(error))
    }
  }

  func urlSession(
    _: URLSession,
    task _: URLSessionTask,
    didCompleteWithError error: (any Error)?
  ) {
    if let error {
      finish(with: .failure(error))
    }
  }

  private func finish(with result: Result<Void, any Error>) {
    let (cont, activeSession): (CheckedContinuation<Void, any Error>?, URLSession?) = lock.withLock
    {
      guard !isCompleted else { return (nil, nil) }
      isCompleted = true
      let c = continuation
      continuation = nil
      let s = session
      session = nil
      task = nil
      return (c, s)
    }
    activeSession?.finishTasksAndInvalidate()
    cont?.resume(with: result)
  }
}
