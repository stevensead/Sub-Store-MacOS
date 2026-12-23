import Foundation
import os

/// 从旧 App Sandbox 容器向非沙盒标准路径执行一次性、幂等、无损的数据迁移。
///
/// 迁移范围：
/// 1. `~/Library/Containers/<bundleID>/Data/Library/Application Support/SubStoreMac/`
///    -> `~/Library/Application Support/SubStoreMac/`（核心为 `vault.bin`，保留原 POSIX 权限）；
/// 2. `~/Library/Containers/<bundleID>/Data/Library/Preferences/<bundleID>.plist`
///    -> 非沙盒 `UserDefaults.standard`（过滤系统内部键，仅补齐目标尚不存在的业务键）。
///
/// 设计原则：
/// - 必须在 `SubStoreMacApp` 初始化任何读取 `UserDefaults.standard` 或 `vault.bin` 的对象前同步执行；
/// - 不删除旧沙盒容器中的任何文件（保留只读兜底）；
/// - 绝不覆盖目标侧已有文件或已有偏好键；
/// - 吞并所有文件系统与 plist 解析异常并记录诊断报告，绝不导致应用启动崩溃。
nonisolated enum SandboxContainerMigrator {
  static let completionDefaultsKey = "app.sandboxContainerMigration.v1.completed"
  static let defaultBundleIdentifier = "org.substore.SubStoreMac"
  static let applicationSupportSubdirectoryName = "SubStoreMac"

  private static let logger = Logger(
    subsystem: defaultBundleIdentifier,
    category: "SandboxContainerMigrator"
  )

  /// 系统内部与框架自动写入的 plist 键前缀（严禁迁入非沙盒偏好域）。
  private static let excludedPreferencePrefixes: [String] = [
    "NS",
    "_NS",
    "Apple",
    "com.apple.",
    "WebKit",
    "AK",
    "PK",
    "CF",
    "kCF",
    "QL",
    "IK",
    "CK",
    "HI",
    "AX",
    "TIS",
    "TSM",
    "SU",
    "Metal",
    "NavPanel",
    "OS_",
    "MultipleSessionDocument",
  ]

  /// 系统内部精确键名黑名单。
  private static let excludedExactPreferenceKeys: Set<String> = [
    completionDefaultsKey,
    "AddingEmojiKeybordHandled",
    "Country",
    "Language",
    "INNextStepWidget",
  ]

  enum Outcome: String, Equatable, Sendable {
    case migrated
    case skippedAlreadyCompleted
    case skippedRunningTests
    case skippedSandboxed
    case skippedLegacyContainerMissing
    case completedWithErrors
  }

  struct Report: Equatable, Sendable {
    let outcome: Outcome
    let copiedApplicationSupportFiles: [String]
    let skippedExistingApplicationSupportFiles: [String]
    let migratedPreferenceKeys: [String]
    let skippedExistingPreferenceKeys: [String]
    let filteredSystemPreferenceKeyCount: Int
    let errors: [String]

    static func skipped(_ outcome: Outcome) -> Report {
      Report(
        outcome: outcome,
        copiedApplicationSupportFiles: [],
        skippedExistingApplicationSupportFiles: [],
        migratedPreferenceKeys: [],
        skippedExistingPreferenceKeys: [],
        filteredSystemPreferenceKeyCount: 0,
        errors: []
      )
    }
  }

  /// 判断当前是否处于单元测试运行环境。
  static func isRunningUnitTests(
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> Bool {
    environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
  }

  /// 判断当前进程是否运行在 macOS App Sandbox 中。
  static func isCurrentProcessSandboxed(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    homeDirectoryPath: String = FileManager.default.homeDirectoryForCurrentUser.path
  ) -> Bool {
    if let containerID = environment["APP_SANDBOX_CONTAINER_ID"], !containerID.isEmpty {
      return true
    }
    return homeDirectoryPath.contains("/Library/Containers/")
  }

  /// 判断某个旧沙盒偏好键是否属于应用自身持久化数据（过滤系统内部键与完成标记）。
  static func shouldMigratePreferenceKey(_ key: String) -> Bool {
    guard !key.isEmpty else { return false }
    if excludedExactPreferenceKeys.contains(key) {
      return false
    }
    for prefix in excludedPreferencePrefixes where key.hasPrefix(prefix) {
      return false
    }
    return true
  }

  /// 应用启动入口：仅在非单元测试、非沙盒环境下执行一次性数据迁移。
  @discardableResult
  static func migrateIfNeeded(
    bundleIdentifier: String = Bundle.main.bundleIdentifier ?? defaultBundleIdentifier,
    defaults: UserDefaults = .standard,
    fileManager: FileManager = .default,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    homeDirectoryURL: URL? = nil,
    targetApplicationSupportURL: URL? = nil
  ) -> Report {
    if isRunningUnitTests(environment: environment) {
      return .skipped(.skippedRunningTests)
    }

    let resolvedHome = (homeDirectoryURL ?? fileManager.homeDirectoryForCurrentUser)
      .standardizedFileURL
    if isCurrentProcessSandboxed(
      environment: environment,
      homeDirectoryPath: resolvedHome.path
    ) {
      return .skipped(.skippedSandboxed)
    }

    let legacyContainerDataURL =
      resolvedHome
      .appendingPathComponent("Library/Containers", isDirectory: true)
      .appendingPathComponent(bundleIdentifier, isDirectory: true)
      .appendingPathComponent("Data", isDirectory: true)

    let resolvedTargetAppSupport: URL
    if let explicitTarget = targetApplicationSupportURL {
      resolvedTargetAppSupport = explicitTarget.standardizedFileURL
    } else {
      let baseAppSupport =
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? resolvedHome.appendingPathComponent("Library/Application Support", isDirectory: true)
      resolvedTargetAppSupport =
        baseAppSupport
        .appendingPathComponent(applicationSupportSubdirectoryName, isDirectory: true)
        .standardizedFileURL
    }

    return migrate(
      legacyContainerDataURL: legacyContainerDataURL,
      targetApplicationSupportURL: resolvedTargetAppSupport,
      bundleIdentifier: bundleIdentifier,
      defaults: defaults,
      fileManager: fileManager
    )
  }

  /// 核心迁移执行引擎（支持通过临时目录与独立 `UserDefaults` suite 进行完整单元测试）。
  @discardableResult
  static func migrate(
    legacyContainerDataURL: URL,
    targetApplicationSupportURL: URL,
    bundleIdentifier: String = defaultBundleIdentifier,
    defaults: UserDefaults,
    fileManager: FileManager = .default
  ) -> Report {
    if defaults.bool(forKey: completionDefaultsKey) {
      return .skipped(.skippedAlreadyCompleted)
    }

    let legacyAppSupportURL =
      legacyContainerDataURL
      .appendingPathComponent("Library/Application Support", isDirectory: true)
      .appendingPathComponent(applicationSupportSubdirectoryName, isDirectory: true)
      .standardizedFileURL
    let legacyPlistURL =
      legacyContainerDataURL
      .appendingPathComponent("Library/Preferences", isDirectory: true)
      .appendingPathComponent("\(bundleIdentifier).plist", isDirectory: false)
      .standardizedFileURL

    let hasLegacyContainer = fileManager.fileExists(atPath: legacyContainerDataURL.path)
    let hasLegacyAppSupport = fileManager.fileExists(atPath: legacyAppSupportURL.path)
    let hasLegacyPlist = fileManager.fileExists(atPath: legacyPlistURL.path)

    guard hasLegacyContainer, hasLegacyAppSupport || hasLegacyPlist else {
      defaults.set(true, forKey: completionDefaultsKey)
      defaults.synchronize()
      return .skipped(.skippedLegacyContainerMissing)
    }

    var copiedFiles: [String] = []
    var skippedExistingFiles: [String] = []
    var migratedKeys: [String] = []
    var skippedExistingKeys: [String] = []
    var filteredSystemCount = 0
    var errors: [String] = []

    // 1. 迁移 Application Support/SubStoreMac/（包含 vault.bin 等全部持久化文件）
    if hasLegacyAppSupport {
      migrateApplicationSupportDirectory(
        from: legacyAppSupportURL,
        to: targetApplicationSupportURL.standardizedFileURL,
        fileManager: fileManager,
        copiedFiles: &copiedFiles,
        skippedExistingFiles: &skippedExistingFiles,
        errors: &errors
      )
    }

    // 2. 迁移 Preferences/<bundleID>.plist 到非沙盒 UserDefaults
    if hasLegacyPlist {
      migratePreferencesPlist(
        from: legacyPlistURL,
        into: defaults,
        migratedKeys: &migratedKeys,
        skippedExistingKeys: &skippedExistingKeys,
        filteredSystemCount: &filteredSystemCount,
        errors: &errors
      )
    }

    if errors.isEmpty {
      defaults.set(true, forKey: completionDefaultsKey)
      defaults.synchronize()
    }

    let outcome: Outcome = errors.isEmpty ? .migrated : .completedWithErrors
    logger.info(
      "Sandbox container migration finished: outcome=\(outcome.rawValue, privacy: .public), copiedFiles=\(copiedFiles.count, privacy: .public), migratedKeys=\(migratedKeys.count, privacy: .public), errors=\(errors.count, privacy: .public)"
    )

    return Report(
      outcome: outcome,
      copiedApplicationSupportFiles: copiedFiles,
      skippedExistingApplicationSupportFiles: skippedExistingFiles,
      migratedPreferenceKeys: migratedKeys,
      skippedExistingPreferenceKeys: skippedExistingKeys,
      filteredSystemPreferenceKeyCount: filteredSystemCount,
      errors: errors
    )
  }

  // MARK: - 内部迁移实现

  private static func migrateApplicationSupportDirectory(
    from sourceDir: URL,
    to targetDir: URL,
    fileManager: FileManager,
    copiedFiles: inout [String],
    skippedExistingFiles: inout [String],
    errors: inout [String]
  ) {
    do {
      if !fileManager.fileExists(atPath: targetDir.path) {
        try fileManager.createDirectory(
          at: targetDir,
          withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700]
        )
      }
    } catch {
      errors.append("createTargetDirFailed:\(error.localizedDescription)")
      return
    }

    guard
      let enumerator = fileManager.enumerator(
        at: sourceDir,
        includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
        options: []
      )
    else {
      errors.append("enumerateLegacyAppSupportFailed")
      return
    }

    let sourceRootPath = sourceDir.path.hasSuffix("/") ? sourceDir.path : sourceDir.path + "/"

    while let nextObject = enumerator.nextObject() {
      guard let itemURL = nextObject as? URL else { continue }
      let standardizedItem = itemURL.standardizedFileURL
      let name = standardizedItem.lastPathComponent

      // 跳过 Finder 元数据及未完成的临时文件
      if name == ".DS_Store" || (name.hasPrefix(".vault-") && name.hasSuffix(".tmp")) {
        continue
      }

      let itemPath = standardizedItem.path
      guard itemPath.hasPrefix(sourceRootPath) else { continue }
      let relativePath = String(itemPath.dropFirst(sourceRootPath.count))
      guard !relativePath.isEmpty else { continue }

      let destinationURL = targetDir.appendingPathComponent(relativePath)

      do {
        let resourceValues = try standardizedItem.resourceValues(
          forKeys: [.isDirectoryKey, .isRegularFileKey]
        )
        if resourceValues.isDirectory == true {
          if !fileManager.fileExists(atPath: destinationURL.path) {
            let sourcePermissions = posixPermissions(at: standardizedItem, fileManager: fileManager)
            var attributes: [FileAttributeKey: Any] = [:]
            if let sourcePermissions {
              attributes[.posixPermissions] = sourcePermissions
            }
            try fileManager.createDirectory(
              at: destinationURL,
              withIntermediateDirectories: true,
              attributes: attributes.isEmpty ? nil : attributes
            )
          }
          continue
        }

        guard resourceValues.isRegularFile == true else { continue }

        if fileManager.fileExists(atPath: destinationURL.path) {
          skippedExistingFiles.append(relativePath)
          continue
        }

        let destinationParent = destinationURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: destinationParent.path) {
          try fileManager.createDirectory(
            at: destinationParent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
          )
        }

        try copyFileAtomicallyPreservingPermissions(
          from: standardizedItem,
          to: destinationURL,
          fileManager: fileManager
        )

        if destinationURL.lastPathComponent == "vault.bin" {
          LocalVaultSecureStore.resetProcessCache(for: destinationURL)
        }
        copiedFiles.append(relativePath)
      } catch {
        errors.append("copyFileFailed(\(relativePath)):\(error.localizedDescription)")
      }
    }
  }

  private static func copyFileAtomicallyPreservingPermissions(
    from sourceURL: URL,
    to destinationURL: URL,
    fileManager: FileManager
  ) throws {
    let sourcePermissions = posixPermissions(at: sourceURL, fileManager: fileManager)
    let resolvedPermissions: Int?
    if destinationURL.lastPathComponent == "vault.bin" {
      resolvedPermissions = sourcePermissions ?? 0o600
    } else {
      resolvedPermissions = sourcePermissions
    }

    let parentDir = destinationURL.deletingLastPathComponent()
    let tempURL = parentDir.appendingPathComponent(".migrate-\(UUID().uuidString).tmp")
    do {
      try fileManager.copyItem(at: sourceURL, to: tempURL)
      if let resolvedPermissions {
        try fileManager.setAttributes(
          [.posixPermissions: resolvedPermissions],
          ofItemAtPath: tempURL.path
        )
      }
      try fileManager.moveItem(at: tempURL, to: destinationURL)
      if let resolvedPermissions {
        try fileManager.setAttributes(
          [.posixPermissions: resolvedPermissions],
          ofItemAtPath: destinationURL.path
        )
      }
    } catch {
      try? fileManager.removeItem(at: tempURL)
      throw error
    }
  }

  private static func posixPermissions(at url: URL, fileManager: FileManager) -> Int? {
    guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
      let mode = attributes[.posixPermissions] as? NSNumber
    else {
      return nil
    }
    return mode.intValue
  }

  private static func migratePreferencesPlist(
    from plistURL: URL,
    into defaults: UserDefaults,
    migratedKeys: inout [String],
    skippedExistingKeys: inout [String],
    filteredSystemCount: inout Int,
    errors: inout [String]
  ) {
    do {
      let data = try Data(contentsOf: plistURL)
      guard !data.isEmpty else { return }
      let rawPlist = try PropertyListSerialization.propertyList(
        from: data,
        options: [],
        format: nil
      )
      guard let dictionary = rawPlist as? [String: Any] else {
        errors.append("invalidPreferencesPlistRoot")
        return
      }

      for key in dictionary.keys.sorted() {
        guard shouldMigratePreferenceKey(key) else {
          filteredSystemCount += 1
          continue
        }
        if defaults.object(forKey: key) != nil {
          skippedExistingKeys.append(key)
          continue
        }
        if let value = dictionary[key] {
          defaults.set(value, forKey: key)
          migratedKeys.append(key)
        }
      }

      if !migratedKeys.isEmpty {
        defaults.synchronize()
      }
    } catch {
      errors.append("readPreferencesPlistFailed:\(error.localizedDescription)")
    }
  }
}
