import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct SandboxContainerMigratorTests {
  private static let testHardwareID = "TEST-MIGRATION-MAC-UUID-2026"
  private static let testBundleID = "org.substore.SubStoreMac"

  @Test
  func 完整迁移_加密保险库无损解密且后端列表与偏好全部还原并过滤系统键() throws {
    let fixture = try makeFixture(tag: "full")
    defer { fixture.cleanup() }

    // 1. 在模拟旧沙盒中创建真实的加密 vault.bin 与后端配置
    let legacyVaultURL = fixture.legacyAppSupportURL.appendingPathComponent("vault.bin")
    let legacyVaultSuite = "SandboxMigratorTests.legacyVault.\(UUID().uuidString)"
    defer {
      LocalVaultSecureStore.resetProcessCache(for: legacyVaultURL)
      LocalVaultSecureStore.resetProcessCache(
        for: fixture.targetAppSupportURL.appendingPathComponent("vault.bin")
      )
      UserDefaults(suiteName: legacyVaultSuite)?.removePersistentDomain(forName: legacyVaultSuite)
    }

    let legacySecureStore = LocalVaultSecureStore(
      service: Self.testBundleID,
      vaultURL: legacyVaultURL,
      migrationDefaultsSuiteName: legacyVaultSuite,
      legacyReader: NoOpLegacyKeychainReader(),
      hardwareIdentifierProvider: { Self.testHardwareID }
    )

    let profileID = UUID()
    let backendURL = try #require(
      URL(string: "https://substore.example.com/20charsSecretMagicPath"))
    let shareBaseURL = try #require(URL(string: "https://share.example.com"))
    let gistToken = Data("ghp_legacy_sandbox_token_999".utf8)
    let agePrivateKey = Data("AGE-SECRET-KEY-1LEGACYTESTKEYEXAMPLE".utf8)

    let legacyDefaultsSuite = "SandboxMigratorTests.legacyPrefs.\(UUID().uuidString)"
    let legacyDefaults = try #require(UserDefaults(suiteName: legacyDefaultsSuite))
    defer { legacyDefaults.removePersistentDomain(forName: legacyDefaultsSuite) }

    let legacyProfileStore = BackendProfileStore(
      defaults: legacyDefaults,
      secureStore: legacySecureStore
    )
    try legacyProfileStore.save(
      BackendProfile(
        id: profileID,
        name: "主力后端",
        baseURL: backendURL,
        shareBaseURL: shareBaseURL,
        createdAt: Date(timeIntervalSince1970: 1_760_000_000)
      ),
      makeCurrent: true
    )
    try legacySecureStore.set(gistToken, for: "settings.gistToken")
    try legacySecureStore.set(agePrivateKey, for: "settings.agePrivateKey")

    // 写入界面偏好、更新偏好、自定义图标源以及系统噪声键到旧沙盒 plist
    let customIcons = [
      IconCollectionOption(name: "自建图标源", url: "https://icons.example.com/custom.json")
    ]
    let customIconsData = try JSONEncoder().encode(customIcons)
    let backendProfilesData = try #require(legacyDefaults.data(forKey: "backendProfiles"))
    let legacyPlistDict: [String: Any] = [
      "backendProfiles": backendProfilesData,
      "currentBackendProfileID": profileID.uuidString,
      "app.appearance": AppPreferences.Appearance.dark.rawValue,
      "app.theme-palette": SubStoreThemePalette.lake.rawValue,
      "app.backdrop-mode": SubStoreBackdropMode.flowing.rawValue,
      "app.card-material": SubStoreCardMaterial.acrylic.rawValue,
      "app.language": AppPreferences.Language.english.rawValue,
      "app.update.auto-mode": AppAutoUpdateMode.manualOnly.rawValue,
      "iconLibrary.selectedCollection": "https://icons.example.com/custom.json",
      "iconLibrary.customCollections": customIconsData,
      "SubStoreMac.vault.legacyOptOut.org.substore.SubStoreMac": true,
      // 系统内部键（应全部被过滤，不写入目标 UserDefaults）
      "NSWindow Frame Main": "0 0 1200 800 0 0 1920 1080 ",
      "NSNavLastRootDirectory": "~/Desktop",
      "_NSSplitViewPosition": 240,
      "AppleLanguages": ["zh-Hans-CN"],
      "com.apple.trackpad.scaling": 1.5,
      "WebKitCacheModelPreferenceKey": 1,
      "AKLastIDMSEnvironment": 1,
      "PKLogNotificationServiceResponsesKey": false,
      "CFBundleIdentifier": Self.testBundleID,
    ]
    try fixture.writeLegacyPlist(legacyPlistDict)

    // 2. 执行迁移
    let report = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: fixture.legacyContainerDataURL,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )

    // 3. 验证迁移报告与文件权限
    #expect(report.outcome == .migrated)
    #expect(report.errors.isEmpty)
    #expect(report.copiedApplicationSupportFiles.contains("vault.bin"))
    #expect(report.filteredSystemPreferenceKeyCount == 9)
    #expect(fixture.targetDefaults.bool(forKey: SandboxContainerMigrator.completionDefaultsKey))

    let targetVaultURL = fixture.targetAppSupportURL.appendingPathComponent("vault.bin")
    #expect(FileManager.default.fileExists(atPath: targetVaultURL.path))
    let targetVaultAttrs = try FileManager.default.attributesOfItem(atPath: targetVaultURL.path)
    #expect((targetVaultAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)

    let targetDirAttrs = try FileManager.default.attributesOfItem(
      atPath: fixture.targetAppSupportURL.path
    )
    #expect((targetDirAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o700)

    // 旧沙盒容器文件必须完整保留（只读兜底，严禁删除）
    #expect(FileManager.default.fileExists(atPath: legacyVaultURL.path))
    #expect(FileManager.default.fileExists(atPath: fixture.legacyPlistURL.path))

    // 4. 验证目标 vault.bin 可直接通过同硬件 UUID 无损解密
    LocalVaultSecureStore.resetProcessCache(for: targetVaultURL)
    let migratedVault = LocalVaultSecureStore(
      service: Self.testBundleID,
      vaultURL: targetVaultURL,
      migrationDefaultsSuiteName: fixture.targetDefaultsSuiteName,
      legacyReader: NoOpLegacyKeychainReader(),
      hardwareIdentifierProvider: { Self.testHardwareID }
    )
    #expect(try migratedVault.data(for: "settings.gistToken") == gistToken)
    #expect(try migratedVault.data(for: "settings.agePrivateKey") == agePrivateKey)

    // 5. 验证 BackendProfileStore / AppPreferences / AppUpdateService / IconLibraryStore 完整还原
    let migratedProfiles = BackendProfileStore(
      defaults: fixture.targetDefaults,
      secureStore: migratedVault
    )
    let restoredCurrent = try #require(migratedProfiles.currentProfile())
    #expect(restoredCurrent.id == profileID)
    #expect(restoredCurrent.name == "主力后端")
    #expect(restoredCurrent.baseURL == backendURL)
    #expect(restoredCurrent.shareBaseURL == shareBaseURL)

    let migratedPrefs = AppPreferences(
      defaults: fixture.targetDefaults,
      syncsGlobalLocalization: false
    )
    #expect(migratedPrefs.appearance == .dark)
    #expect(migratedPrefs.themePalette == .lake)
    #expect(migratedPrefs.backdropMode == .flowing)
    #expect(migratedPrefs.cardMaterial == .acrylic)
    #expect(migratedPrefs.language == .english)

    let migratedUpdate = AppUpdateService(
      defaults: fixture.targetDefaults,
      isRunningUnitTests: true
    )
    #expect(migratedUpdate.autoUpdateMode == .manualOnly)

    let migratedIcons = IconLibraryStore(defaults: fixture.targetDefaults)
    #expect(migratedIcons.selectedCollectionURL == "https://icons.example.com/custom.json")
    #expect(migratedIcons.options.contains { $0.url == "https://icons.example.com/custom.json" })

    // 6. 验证系统内部键一个都未写入目标持久化域（用 persistentDomain 避免穿透到 macOS NSGlobalDomain）
    let persistedDomain =
      fixture.targetDefaults.persistentDomain(forName: fixture.targetDefaultsSuiteName) ?? [:]
    for blockedKey in [
      "NSWindow Frame Main",
      "NSNavLastRootDirectory",
      "_NSSplitViewPosition",
      "AppleLanguages",
      "com.apple.trackpad.scaling",
      "WebKitCacheModelPreferenceKey",
      "AKLastIDMSEnvironment",
      "PKLogNotificationServiceResponsesKey",
      "CFBundleIdentifier",
    ] {
      #expect(persistedDomain[blockedKey] == nil, "不应迁移系统键 \(blockedKey)")
    }
  }

  @Test
  func 幂等性_二次运行直接跳过且绝不覆盖迁移后新写入的数据() throws {
    let fixture = try makeFixture(tag: "idempotent")
    defer { fixture.cleanup() }

    let legacyVaultURL = fixture.legacyAppSupportURL.appendingPathComponent("vault.bin")
    let targetVaultURL = fixture.targetAppSupportURL.appendingPathComponent("vault.bin")
    defer {
      LocalVaultSecureStore.resetProcessCache(for: legacyVaultURL)
      LocalVaultSecureStore.resetProcessCache(for: targetVaultURL)
    }

    try FileManager.default.createDirectory(
      at: fixture.legacyAppSupportURL,
      withIntermediateDirectories: true
    )
    try Data("old-vault-bytes".utf8).write(to: legacyVaultURL)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: legacyVaultURL.path)
    try fixture.writeLegacyPlist(["app.appearance": "light"])

    let firstReport = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: fixture.legacyContainerDataURL,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )
    #expect(firstReport.outcome == .migrated)

    // 用户升级后写入新数据
    let freshVaultData = Data("new-vault-bytes-after-upgrade".utf8)
    try freshVaultData.write(to: targetVaultURL)
    fixture.targetDefaults.set("dark", forKey: "app.appearance")
    fixture.targetDefaults.set("english", forKey: "app.language")

    // 二次运行迁移
    let secondReport = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: fixture.legacyContainerDataURL,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )
    #expect(secondReport.outcome == .skippedAlreadyCompleted)
    #expect(try Data(contentsOf: targetVaultURL) == freshVaultData)
    #expect(fixture.targetDefaults.string(forKey: "app.appearance") == "dark")
    #expect(fixture.targetDefaults.string(forKey: "app.language") == "english")
  }

  @Test
  func 目标已有数据时绝不误覆盖并仅补齐缺失文件与偏好键() throws {
    let fixture = try makeFixture(tag: "no-overwrite")
    defer { fixture.cleanup() }

    try FileManager.default.createDirectory(
      at: fixture.legacyAppSupportURL,
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: fixture.targetAppSupportURL,
      withIntermediateDirectories: true
    )

    // 旧沙盒有 vault.bin + 另一个补充文件
    let legacyVaultURL = fixture.legacyAppSupportURL.appendingPathComponent("vault.bin")
    let legacyExtraURL = fixture.legacyAppSupportURL.appendingPathComponent("extra.dat")
    try Data("legacy-vault".utf8).write(to: legacyVaultURL)
    try Data("legacy-extra".utf8).write(to: legacyExtraURL)

    // 目标已有 vault.bin 与 app.appearance，绝不可被旧沙盒覆盖
    let targetVaultURL = fixture.targetAppSupportURL.appendingPathComponent("vault.bin")
    let targetExtraURL = fixture.targetAppSupportURL.appendingPathComponent("extra.dat")
    let existingVaultData = Data("existing-target-vault".utf8)
    try existingVaultData.write(to: targetVaultURL)
    fixture.targetDefaults.set("dark", forKey: "app.appearance")

    try fixture.writeLegacyPlist([
      "app.appearance": "light",
      "app.language": "simplifiedChinese",
    ])

    let report = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: fixture.legacyContainerDataURL,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )

    #expect(report.outcome == .migrated)
    #expect(report.skippedExistingApplicationSupportFiles == ["vault.bin"])
    #expect(report.copiedApplicationSupportFiles == ["extra.dat"])
    #expect(report.skippedExistingPreferenceKeys == ["app.appearance"])
    #expect(report.migratedPreferenceKeys == ["app.language"])

    // 验证目标已有数据原封不动，缺失数据已补齐
    #expect(try Data(contentsOf: targetVaultURL) == existingVaultData)
    #expect(try Data(contentsOf: targetExtraURL) == Data("legacy-extra".utf8))
    #expect(fixture.targetDefaults.string(forKey: "app.appearance") == "dark")
    #expect(fixture.targetDefaults.string(forKey: "app.language") == "simplifiedChinese")
  }

  @Test
  func 旧沙盒不存在时静默跳过并记录完成标记() throws {
    let fixture = try makeFixture(tag: "missing")
    defer { fixture.cleanup() }

    let missingContainer = fixture.rootDir.appendingPathComponent("DoesNotExist", isDirectory: true)
    let report = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: missingContainer,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )

    #expect(report.outcome == .skippedLegacyContainerMissing)
    #expect(report.errors.isEmpty)
    #expect(fixture.targetDefaults.bool(forKey: SandboxContainerMigrator.completionDefaultsKey))

    let secondReport = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: missingContainer,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )
    #expect(secondReport.outcome == .skippedAlreadyCompleted)
  }

  @Test
  func 环境守卫与异常损坏Plist容错_绝不崩溃且不影响保险库迁移() throws {
    let fixture = try makeFixture(tag: "guards")
    defer { fixture.cleanup() }

    // 1. 单元测试环境直接跳过
    let testEnvReport = SandboxContainerMigrator.migrateIfNeeded(
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults,
      environment: ["XCTestConfigurationFilePath": "/tmp/fake.xctestconfiguration"],
      homeDirectoryURL: fixture.rootDir,
      targetApplicationSupportURL: fixture.targetAppSupportURL
    )
    #expect(testEnvReport.outcome == .skippedRunningTests)

    // 2. 沙盒环境直接跳过
    let sandboxEnvReport = SandboxContainerMigrator.migrateIfNeeded(
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults,
      environment: ["APP_SANDBOX_CONTAINER_ID": Self.testBundleID],
      homeDirectoryURL: fixture.rootDir,
      targetApplicationSupportURL: fixture.targetAppSupportURL
    )
    #expect(sandboxEnvReport.outcome == .skippedSandboxed)

    // 3. 损坏 plist 容错：不崩溃，同时 vault.bin 依然成功拷贝
    try FileManager.default.createDirectory(
      at: fixture.legacyAppSupportURL,
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: fixture.legacyPlistURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    let legacyVaultURL = fixture.legacyAppSupportURL.appendingPathComponent("vault.bin")
    try Data("valid-vault-data".utf8).write(to: legacyVaultURL)
    try Data("<<<corrupted-not-a-plist>>>".utf8).write(to: fixture.legacyPlistURL)

    let corruptedReport = SandboxContainerMigrator.migrate(
      legacyContainerDataURL: fixture.legacyContainerDataURL,
      targetApplicationSupportURL: fixture.targetAppSupportURL,
      bundleIdentifier: Self.testBundleID,
      defaults: fixture.targetDefaults
    )
    #expect(corruptedReport.outcome == .completedWithErrors)
    #expect(!corruptedReport.errors.isEmpty)
    #expect(corruptedReport.copiedApplicationSupportFiles == ["vault.bin"])
    #expect(
      FileManager.default.fileExists(
        atPath: fixture.targetAppSupportURL.appendingPathComponent("vault.bin").path
      )
    )
  }

  // MARK: - 测试夹具

  private struct MigrationFixture {
    let rootDir: URL
    let legacyContainerDataURL: URL
    let legacyAppSupportURL: URL
    let legacyPlistURL: URL
    let targetAppSupportURL: URL
    let targetDefaultsSuiteName: String
    let targetDefaults: UserDefaults

    func writeLegacyPlist(_ dict: [String: Any]) throws {
      try FileManager.default.createDirectory(
        at: legacyPlistURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      let data = try PropertyListSerialization.data(
        fromPropertyList: dict,
        format: .binary,
        options: 0
      )
      try data.write(to: legacyPlistURL)
    }

    func cleanup() {
      targetDefaults.removePersistentDomain(forName: targetDefaultsSuiteName)
      try? FileManager.default.removeItem(at: rootDir)
    }
  }

  private func makeFixture(tag: String) throws -> MigrationFixture {
    let rootDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("SandboxMigratorTests-\(tag)-\(UUID().uuidString)", isDirectory: true)
    let legacyContainerDataURL =
      rootDir
      .appendingPathComponent("Library/Containers/\(Self.testBundleID)/Data", isDirectory: true)
    let legacyAppSupportURL =
      legacyContainerDataURL
      .appendingPathComponent("Library/Application Support/SubStoreMac", isDirectory: true)
    let legacyPlistURL =
      legacyContainerDataURL
      .appendingPathComponent("Library/Preferences/\(Self.testBundleID).plist", isDirectory: false)
    let targetAppSupportURL =
      rootDir
      .appendingPathComponent("TargetLibrary/Application Support/SubStoreMac", isDirectory: true)
    let suiteName = "SandboxMigratorTests.target.\(tag).\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defaults.removePersistentDomain(forName: suiteName)

    return MigrationFixture(
      rootDir: rootDir,
      legacyContainerDataURL: legacyContainerDataURL,
      legacyAppSupportURL: legacyAppSupportURL,
      legacyPlistURL: legacyPlistURL,
      targetAppSupportURL: targetAppSupportURL,
      targetDefaultsSuiteName: suiteName,
      targetDefaults: defaults
    )
  }
}
