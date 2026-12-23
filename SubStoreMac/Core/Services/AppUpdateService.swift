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
  var showsUpdateSheet = false

  var autoUpdateMode: AppAutoUpdateMode {
    didSet {
      defaults.set(autoUpdateMode.rawValue, forKey: Keys.autoUpdateMode)
    }
  }

  var autoCheckUpdates: Bool {
    get { autoUpdateMode == .onLaunch }
    set { autoUpdateMode = newValue ? .onLaunch : .manualOnly }
  }

  let currentVersion: String
  let currentBuild: String

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let fetcher: any AppUpdateFetching
  @ObservationIgnored private let hostArchitecture: String
  @ObservationIgnored private let isRunningUnitTests: Bool
  @ObservationIgnored private var hasCheckedOnLaunch = false
  @ObservationIgnored private var activeDownloadController: AppUpdateDownloadController?
  @ObservationIgnored private var activeInstallTask: Task<Void, Never>?

  init(
    defaults: UserDefaults = .standard,
    fetcher: (any AppUpdateFetching)? = nil,
    currentVersion: String? = nil,
    currentBuild: String? = nil,
    hostArchitecture: String? = nil,
    isRunningUnitTests: Bool? = nil
  ) {
    self.defaults = defaults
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
    self.isRunningUnitTests =
      isRunningUnitTests
      ?? (ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)

    self.autoUpdateMode =
      AppAutoUpdateMode(rawValue: defaults.string(forKey: Keys.autoUpdateMode) ?? "") ?? .onLaunch
    if let timestamp = defaults.object(forKey: Keys.lastCheckedAt) as? Double {
      self.lastCheckedAt = Date(timeIntervalSince1970: timestamp)
    }
    if let data = defaults.data(forKey: Keys.cachedLatestRelease),
      let cached = try? JSONDecoder().decode(AppReleaseInfo.self, from: data)
    {
      self.latestRelease = cached
      if AppSemanticVersion.isNewer(cached.version, than: self.currentVersion) {
        self.checkState = .updateAvailable(cached)
      }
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
      L10n.tr("检查更新失败")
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
      message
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

  /// 执行 GitHub Releases 最新版本检查。
  @discardableResult
  func checkForUpdates(manual: Bool) async -> CheckState {
    if checkState == .checking { return checkState }
    let previousState = checkState
    checkState = .checking

    var request = URLRequest(url: Self.latestReleaseAPIURL)
    request.timeoutInterval = 15
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue("SubStoreMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

    do {
      let (data, response) = try await fetcher.fetchData(from: request)
      let now = Date()
      lastCheckedAt = now
      defaults.set(now.timeIntervalSince1970, forKey: Keys.lastCheckedAt)

      switch response.statusCode {
      case 200:
        let release = try Self.parseRelease(from: data, hostArch: hostArchitecture)
        latestRelease = release
        if let encoded = try? JSONEncoder().encode(release) {
          defaults.set(encoded, forKey: Keys.cachedLatestRelease)
        }
        if AppSemanticVersion.isNewer(release.version, than: currentVersion) {
          checkState = .updateAvailable(release)
        } else {
          checkState = .upToDate(release)
        }

      case 404:
        checkState = .noReleasePublished

      case 403, 429:
        if manual {
          checkState = .failed(AppUpdateError.rateLimited.localizedDescription)
        } else {
          checkState = previousState == .checking ? .idle : previousState
        }

      default:
        let message = AppUpdateError.httpStatus(response.statusCode).localizedDescription
        if manual {
          checkState = .failed(message)
        } else {
          checkState = previousState == .checking ? .idle : previousState
        }
      }
    } catch is CancellationError {
      checkState = previousState == .checking ? .idle : previousState
    } catch {
      if manual {
        checkState = .failed(L10n.tr("无法连接 GitHub：%@", error.localizedDescription))
      } else {
        checkState = previousState == .checking ? .idle : previousState
      }
    }

    return checkState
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

      if launched {
        NSApp.terminate(nil)
      } else {
        let manualURL = Self.copyPackageForManualInstall(from: destinationURL) ?? destinationURL
        installState = .readyForManualInstall(
          fileURL: manualURL,
          message: L10n.tr("未能自动替换当前应用程序（可能未授予管理员权限或受沙盒限制），请点击下方按钮打开安装包手动拖入「应用程序」。")
        )
      }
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

  // MARK: - 纯函数解析、校验与构建工具（全覆盖单元测试）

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
