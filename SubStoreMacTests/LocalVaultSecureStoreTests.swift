import Foundation
import Security
import Testing

@testable import SubStoreMac

struct LocalVaultSecureStoreTests {
  @Test
  func 加密保险库支持跨实例重启持久化且磁盘为密文并严格锁定0600权限() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LocalVaultTests-\(UUID().uuidString)", isDirectory: true)
    let vaultURL = tempDir.appendingPathComponent("vault.bin", isDirectory: false)
    let suiteName = "LocalVaultSecureStoreTests.persist.\(UUID().uuidString)"
    defer {
      LocalVaultSecureStore.resetProcessCache(for: vaultURL)
      try? FileManager.default.removeItem(at: tempDir)
      UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    let secretToken = "https://substore.example.com/secret-magic-path-987654321"
    let secretData = Data(secretToken.utf8)
    let gistToken = Data("ghp_super_secret_token_abc123".utf8)

    // 实例 1 写入两条凭据
    let store1 = LocalVaultSecureStore(
      service: "org.substore.SubStoreMac.unit",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: NoOpLegacyKeychainReader(),
      hardwareIdentifierProvider: { "TEST-MAC-UUID-0001" }
    )
    try store1.set(secretData, for: "backend.primary")
    try store1.set(gistToken, for: "gist.token")

    // 验证目录权限 0700 与文件权限 0600
    let dirAttrs = try FileManager.default.attributesOfItem(atPath: tempDir.path)
    let dirMode = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
    #expect(dirMode == 0o700, "保险库目录权限应为 0700，实测 \(String(format: "%o", dirMode ?? 0))")

    let fileAttrs = try FileManager.default.attributesOfItem(atPath: vaultURL.path)
    let fileMode = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
    #expect(fileMode == 0o600, "vault.bin 文件权限应为 0600，实测 \(String(format: "%o", fileMode ?? 0))")

    // 验证磁盘文件内容确为密文（带 SSV1 魔数头且不含任何明文凭据）
    let rawDiskBytes = try Data(contentsOf: vaultURL)
    #expect(rawDiskBytes.prefix(4) == Data("SSV1".utf8))
    #expect(rawDiskBytes.range(of: Data("secret-magic-path-987654321".utf8)) == nil)
    #expect(rawDiskBytes.range(of: Data("ghp_super_secret_token_abc123".utf8)) == nil)
    #expect(rawDiskBytes.range(of: Data("backend.primary".utf8)) == nil)

    // 模拟 App 重启：清空进程内存缓存并构造全新实例冷读磁盘解密
    LocalVaultSecureStore.resetProcessCache(for: vaultURL)
    let store2 = LocalVaultSecureStore(
      service: "org.substore.SubStoreMac.unit",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: NoOpLegacyKeychainReader(),
      hardwareIdentifierProvider: { "TEST-MAC-UUID-0001" }
    )
    #expect(try store2.data(for: "backend.primary") == secretData)
    #expect(try store2.data(for: "gist.token") == gistToken)

    // 验证 removeValue 落盘持久生效
    try store2.removeValue(for: "backend.primary")
    #expect(try store2.data(for: "backend.primary") == nil)

    LocalVaultSecureStore.resetProcessCache(for: vaultURL)
    let store3 = LocalVaultSecureStore(
      service: "org.substore.SubStoreMac.unit",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: NoOpLegacyKeychainReader(),
      hardwareIdentifierProvider: { "TEST-MAC-UUID-0001" }
    )
    #expect(try store3.data(for: "backend.primary") == nil)
    #expect(try store3.data(for: "gist.token") == gistToken)
  }

  @Test
  func 从旧钥匙串一次性迁移后永不再调用旧钥匙串读取接口() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LocalVaultMigrate-\(UUID().uuidString)", isDirectory: true)
    let vaultURL = tempDir.appendingPathComponent("vault.bin", isDirectory: false)
    let suiteName = "LocalVaultSecureStoreTests.migrate.\(UUID().uuidString)"
    defer {
      LocalVaultSecureStore.resetProcessCache(for: vaultURL)
      try? FileManager.default.removeItem(at: tempDir)
      UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    let legacySecret = Data("https://legacy.substore.local/20charsSecretPath".utf8)
    let mockLegacy = MockLegacyKeychainReader(results: [
      "profile-1": .found(legacySecret),
      "missing-key": .notFound,
    ])

    let store1 = LocalVaultSecureStore(
      service: "org.substore.SubStoreMac.migrate",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: mockLegacy,
      hardwareIdentifierProvider: { "TEST-MAC-UUID-0002" }
    )

    // 首次读取：触发一次旧钥匙串读取并自动迁移写入 vault.bin
    #expect(try store1.data(for: "profile-1") == legacySecret)
    #expect(mockLegacy.callCount(for: "profile-1") == 1)

    // 同实例第二次读取：直接命中本地保险库，绝不再调用旧钥匙串
    #expect(try store1.data(for: "profile-1") == legacySecret)
    #expect(mockLegacy.callCount(for: "profile-1") == 1)

    // 模拟 App 重启 / 覆盖升级新无签名 DMG：清缓存 + 新实例读取仍 0 次旧钥匙串调用
    LocalVaultSecureStore.resetProcessCache(for: vaultURL)
    let store2 = LocalVaultSecureStore(
      service: "org.substore.SubStoreMac.migrate",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: mockLegacy,
      hardwareIdentifierProvider: { "TEST-MAC-UUID-0002" }
    )
    #expect(try store2.data(for: "profile-1") == legacySecret)
    #expect(mockLegacy.callCount(for: "profile-1") == 1)

    // 不存在的旧 key 也只探测一次并记住，不再重复打扰
    #expect(try store2.data(for: "missing-key") == nil)
    #expect(try store2.data(for: "missing-key") == nil)
    #expect(mockLegacy.callCount(for: "missing-key") == 1)
  }

  @Test
  func 旧钥匙串被用户拒绝授权时立刻静默止损不再反复弹窗() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LocalVaultDeny-\(UUID().uuidString)", isDirectory: true)
    let vaultURL = tempDir.appendingPathComponent("vault.bin", isDirectory: false)
    let suiteName = "LocalVaultSecureStoreTests.deny.\(UUID().uuidString)"
    defer {
      LocalVaultSecureStore.resetProcessCache(for: vaultURL)
      try? FileManager.default.removeItem(at: tempDir)
      UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    let mockLegacy = MockLegacyKeychainReader(results: [
      "profile-a": .deniedOrUnavailable(errSecUserCanceled),
      "profile-b": .found(Data("should-not-be-queried".utf8)),
    ])

    let store = KeychainStore(
      service: "org.substore.SubStoreMac.deny",
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: suiteName,
      legacyReader: mockLegacy
    )

    // 首个 key 遭遇用户点“取消”
    #expect(try store.data(for: "profile-a") == nil)
    #expect(mockLegacy.totalCalls == 1)

    // 同一 service 后续其他 key 直接静默跳过旧钥匙串，0 额外弹窗
    #expect(try store.data(for: "profile-b") == nil)
    #expect(mockLegacy.totalCalls == 1)

    // 但新写入本地 vault.bin 的凭据仍完全可用
    let freshData = Data("fresh-local-vault-credential".utf8)
    try store.set(freshData, for: "profile-b")
    #expect(try store.data(for: "profile-b") == freshData)
    #expect(mockLegacy.totalCalls == 1)
  }
}

private final class MockLegacyKeychainReader: LegacyKeychainReading, @unchecked Sendable {
  private let lock = NSLock()
  private let results: [String: LegacyKeychainReadResult]
  private var counts: [String: Int] = [:]

  init(results: [String: LegacyKeychainReadResult]) {
    self.results = results
  }

  func readLegacyData(service: String, key: String) -> LegacyKeychainReadResult {
    lock.withLock {
      counts[key, default: 0] += 1
      return results[key] ?? .notFound
    }
  }

  func callCount(for key: String) -> Int {
    lock.withLock { counts[key, default: 0] }
  }

  var totalCalls: Int {
    lock.withLock { counts.values.reduce(0, +) }
  }
}
