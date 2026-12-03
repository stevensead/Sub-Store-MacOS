import CryptoKit
import Foundation
import IOKit
import Security

protocol SecureStoring: Sendable {
  func set(_ data: Data, for key: String) throws
  func data(for key: String) throws -> Data?
  func removeValue(for key: String) throws
}

/// 传统登录钥匙串只读迁移结果。
nonisolated enum LegacyKeychainReadResult: Sendable, Equatable {
  case found(Data)
  case notFound
  case deniedOrUnavailable(OSStatus)
}

/// 传统登录钥匙串只读迁移抽象（仅用于一次性平滑迁移旧凭据，单元测试可注入 Mock 避免触发系统弹窗）。
nonisolated protocol LegacyKeychainReading: Sendable {
  func readLegacyData(service: String, key: String) -> LegacyKeychainReadResult
}

/// 真实系统传统登录钥匙串只读实现（严禁执行写入或删除，避免重置旧 ACL）。
nonisolated struct SystemLegacyKeychainReader: LegacyKeychainReading {
  func readLegacyData(service: String, key: String) -> LegacyKeychainReadResult {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data {
      return .found(data)
    }
    if status == errSecItemNotFound {
      return .notFound
    }
    return .deniedOrUnavailable(status)
  }
}

/// 禁用旧钥匙串读取的空实现（用于测试环境隔离）。
nonisolated struct NoOpLegacyKeychainReader: LegacyKeychainReading {
  func readLegacyData(service: String, key: String) -> LegacyKeychainReadResult {
    .notFound
  }
}

/// 基于 `CryptoKit` AES-GCM 256 位加密的单文件本地凭据保险库：
/// - 全部凭据统一加密存放在 `~/Library/Application Support/SubStoreMac/vault.bin`（目录 `0700`、文件 `0600`、原子替换写入）；
/// - 加密密钥由应用固定标识 + 本机硬件 `IOPlatformUUID` + 固定盐经 `SHA256` 稳定派生，
///   不依赖无签名/ad-hoc 打包变动的代码签名 CDHash，确保 App 重启与升级覆盖新 DMG 均 100% 稳定解密且 0 钥匙串弹窗；
/// - 首次遇到 `vault.bin` 缺失的旧 key 时支持一次性从旧登录钥匙串平滑迁移入库，迁移或被用户拒绝后永久记录，绝不再重复打扰。
nonisolated final class LocalVaultSecureStore: SecureStoring, @unchecked Sendable {
  private static let fileMagic = Data("SSV1".utf8)
  private static let keyDerivationSalt = "org.substore.SubStoreMac.local-vault.v1.salt.2026"
  private static let sharedStorage = ProcessVaultStorage()

  private struct VaultCacheEntry {
    var payload: [String: [String: Data]]
    var loadedFromDisk: Bool
  }

  private final class ProcessVaultStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var caches: [URL: VaultCacheEntry] = [:]

    func withLock<T>(_ body: (inout [URL: VaultCacheEntry]) throws -> T) rethrows -> T {
      lock.lock()
      defer { lock.unlock() }
      return try body(&caches)
    }
  }

  let service: String
  let vaultURL: URL
  private let migrationDefaultsSuiteName: String?
  private let legacyReader: any LegacyKeychainReading
  private let symmetricKey: SymmetricKey

  init(
    service: String = "org.substore.SubStoreMac",
    vaultURL: URL? = nil,
    migrationDefaultsSuiteName: String? = nil,
    legacyReader: (any LegacyKeychainReading)? = nil,
    hardwareIdentifierProvider: (() -> String)? = nil
  ) {
    self.service = service
    let isTestRuntime = Self.isRunningUnderTests
    let useIsolatedTestVault =
      vaultURL == nil && (isTestRuntime || service.contains(".tests."))

    if let explicitURL = vaultURL {
      self.vaultURL = explicitURL.standardizedFileURL
    } else if useIsolatedTestVault {
      self.vaultURL = Self.isolatedTestVaultURL(for: service)
    } else {
      self.vaultURL = Self.defaultProductionVaultURL()
    }

    if let migrationDefaultsSuiteName {
      self.migrationDefaultsSuiteName = migrationDefaultsSuiteName
    } else if useIsolatedTestVault {
      self.migrationDefaultsSuiteName =
        "org.substore.SubStoreMac.vault-tests.\(Self.sanitizedName(service))"
    } else {
      self.migrationDefaultsSuiteName = nil
    }

    if let legacyReader {
      self.legacyReader = legacyReader
    } else if useIsolatedTestVault {
      // 单元测试与 CI 中绝不触碰真实系统登录钥匙串
      self.legacyReader = NoOpLegacyKeychainReader()
    } else {
      self.legacyReader = SystemLegacyKeychainReader()
    }

    let hardwareID = hardwareIdentifierProvider?() ?? Self.platformHardwareUUID()
    self.symmetricKey = Self.deriveSymmetricKey(hardwareID: hardwareID)
  }

  func set(_ data: Data, for key: String) throws {
    try Self.sharedStorage.withLock { caches in
      var payload = try loadPayloadLocked(caches: &caches)
      var bucket = payload[service] ?? [:]
      bucket[key] = data
      payload[service] = bucket
      try persistPayloadLocked(payload, caches: &caches)
      markKeyMigratedLocked(key)
    }
  }

  func data(for key: String) throws -> Data? {
    let cachedResult: (found: Bool, value: Data?, shouldAttemptLegacy: Bool) =
      try Self.sharedStorage.withLock { caches in
        let payload = try loadPayloadLocked(caches: &caches)
        if let existing = payload[service]?[key] {
          return (true, existing, false)
        }
        let shouldAttempt = !isLegacyOptedOutLocked() && !isKeyMigratedLocked(key)
        return (false, nil, shouldAttempt)
      }

    if cachedResult.found {
      return cachedResult.value
    }
    guard cachedResult.shouldAttemptLegacy else {
      return nil
    }

    // 仅在首次未迁移时于锁外尝试一次旧钥匙串读取，防止系统弹窗期间长期持锁
    let legacyResult = legacyReader.readLegacyData(service: service, key: key)

    return try Self.sharedStorage.withLock { caches in
      switch legacyResult {
      case .found(let legacyData):
        var payload = try loadPayloadLocked(caches: &caches)
        var bucket = payload[service] ?? [:]
        bucket[key] = legacyData
        payload[service] = bucket
        try persistPayloadLocked(payload, caches: &caches)
        markKeyMigratedLocked(key)
        return legacyData

      case .notFound:
        markKeyMigratedLocked(key)
        return nil

      case .deniedOrUnavailable:
        // 用户点取消/拒绝或系统钥匙串不可用：永久标记不再打扰
        markLegacyOptedOutLocked()
        markKeyMigratedLocked(key)
        return nil
      }
    }
  }

  func removeValue(for key: String) throws {
    try Self.sharedStorage.withLock { caches in
      var payload = try loadPayloadLocked(caches: &caches)
      if var bucket = payload[service] {
        bucket.removeValue(forKey: key)
        if bucket.isEmpty {
          payload.removeValue(forKey: service)
        } else {
          payload[service] = bucket
        }
        try persistPayloadLocked(payload, caches: &caches)
      }
      markKeyMigratedLocked(key)
    }
  }

  /// 清空指定保险库文件的进程内内存缓存（供测试模拟 App 重启后冷读取磁盘密文）。
  static func resetProcessCache(for vaultURL: URL) {
    sharedStorage.withLock { caches in
      _ = caches.removeValue(forKey: vaultURL.standardizedFileURL)
    }
  }

  // MARK: - 加解密与原子落盘（必须在 sharedStorage 锁内调用）

  private func loadPayloadLocked(
    caches: inout [URL: VaultCacheEntry]
  ) throws -> [String: [String: Data]] {
    if let cached = caches[vaultURL], cached.loadedFromDisk {
      return cached.payload
    }

    let fm = FileManager.default
    guard fm.fileExists(atPath: vaultURL.path) else {
      caches[vaultURL] = VaultCacheEntry(payload: [:], loadedFromDisk: true)
      return [:]
    }

    let rawData = try Data(contentsOf: vaultURL)
    guard !rawData.isEmpty else {
      caches[vaultURL] = VaultCacheEntry(payload: [:], loadedFromDisk: true)
      return [:]
    }

    let decoded = try decryptPayload(from: rawData)
    caches[vaultURL] = VaultCacheEntry(payload: decoded, loadedFromDisk: true)
    return decoded
  }

  private func persistPayloadLocked(
    _ payload: [String: [String: Data]],
    caches: inout [URL: VaultCacheEntry]
  ) throws {
    let encrypted = try encryptPayload(payload)
    let fm = FileManager.default
    let directory = vaultURL.deletingLastPathComponent()

    if !fm.fileExists(atPath: directory.path) {
      try fm.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
    } else {
      try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    // 先写同目录临时文件 -> 立即设置 0600 权限 -> 原子替换目标文件，保证磁盘上永不暴露宽权限
    let tempURL = directory.appendingPathComponent(".vault-\(UUID().uuidString).tmp")
    let created = fm.createFile(
      atPath: tempURL.path,
      contents: encrypted,
      attributes: [.posixPermissions: 0o600]
    )
    if !created {
      try encrypted.write(to: tempURL, options: [.atomic])
      try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
    }

    do {
      if fm.fileExists(atPath: vaultURL.path) {
        _ = try fm.replaceItemAt(vaultURL, withItemAt: tempURL)
      } else {
        try fm.moveItem(at: tempURL, to: vaultURL)
      }
      try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: vaultURL.path)
    } catch {
      try? fm.removeItem(at: tempURL)
      throw KeychainError.vaultStorageFailed(error.localizedDescription)
    }

    caches[vaultURL] = VaultCacheEntry(payload: payload, loadedFromDisk: true)
  }

  private func encryptPayload(_ payload: [String: [String: Data]]) throws -> Data {
    let plaintext = try JSONEncoder().encode(payload)
    let sealedBox = try AES.GCM.seal(plaintext, using: symmetricKey)
    guard let combined = sealedBox.combined else {
      throw KeychainError.vaultCryptoFailed
    }
    var output = Data(capacity: Self.fileMagic.count + combined.count)
    output.append(Self.fileMagic)
    output.append(combined)
    return output
  }

  private func decryptPayload(from data: Data) throws -> [String: [String: Data]] {
    guard data.count > Self.fileMagic.count, data.prefix(Self.fileMagic.count) == Self.fileMagic
    else {
      throw KeychainError.vaultCorrupted
    }
    let combined = data.dropFirst(Self.fileMagic.count)
    do {
      let sealedBox = try AES.GCM.SealedBox(combined: combined)
      let plaintext = try AES.GCM.open(sealedBox, using: symmetricKey)
      return try JSONDecoder().decode([String: [String: Data]].self, from: plaintext)
    } catch {
      throw KeychainError.vaultCorrupted
    }
  }

  // MARK: - 一次性旧钥匙串迁移标记

  private func migrationDefaults() -> UserDefaults {
    if let suite = migrationDefaultsSuiteName, let custom = UserDefaults(suiteName: suite) {
      return custom
    }
    return .standard
  }

  private var migratedKeysDefaultsKey: String {
    "SubStoreMac.vault.migratedKeys.\(service)"
  }

  private var legacyOptOutDefaultsKey: String {
    "SubStoreMac.vault.legacyOptOut.\(service)"
  }

  private func isKeyMigratedLocked(_ key: String) -> Bool {
    let list = migrationDefaults().stringArray(forKey: migratedKeysDefaultsKey) ?? []
    return list.contains(key)
  }

  private func markKeyMigratedLocked(_ key: String) {
    let defaults = migrationDefaults()
    var list = defaults.stringArray(forKey: migratedKeysDefaultsKey) ?? []
    if !list.contains(key) {
      list.append(key)
      defaults.set(list, forKey: migratedKeysDefaultsKey)
    }
  }

  private func isLegacyOptedOutLocked() -> Bool {
    migrationDefaults().bool(forKey: legacyOptOutDefaultsKey)
  }

  private func markLegacyOptedOutLocked() {
    migrationDefaults().set(true, forKey: legacyOptOutDefaultsKey)
  }

  // MARK: - 稳定密钥派生与默认路径

  private static func deriveSymmetricKey(hardwareID: String) -> SymmetricKey {
    let material = "\(keyDerivationSalt)|\(hardwareID)"
    let digest = SHA256.hash(data: Data(material.utf8))
    return SymmetricKey(data: digest)
  }

  static func platformHardwareUUID() -> String {
    let service = IOServiceGetMatchingService(
      kIOMainPortDefault,
      IOServiceMatching("IOPlatformExpertDevice")
    )
    if service != 0 {
      defer { IOObjectRelease(service) }
      if let cfValue = IORegistryEntryCreateCFProperty(
        service,
        kIOPlatformUUIDKey as CFString,
        kCFAllocatorDefault,
        0
      )?.takeRetainedValue(),
        let uuid = cfValue as? String,
        !uuid.isEmpty
      {
        return uuid
      }
    }
    return "\(ProcessInfo.processInfo.hostName)-\(NSUserName())"
  }

  static func defaultProductionVaultURL() -> URL {
    let appSupport =
      FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
      ?? FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support", isDirectory: true)
    return
      appSupport
      .appendingPathComponent("SubStoreMac", isDirectory: true)
      .appendingPathComponent("vault.bin", isDirectory: false)
      .standardizedFileURL
  }

  private static func isolatedTestVaultURL(for service: String) -> URL {
    let base = FileManager.default.temporaryDirectory
      .appendingPathComponent("SubStoreMacVaultTests", isDirectory: true)
    return
      base
      .appendingPathComponent("\(sanitizedName(service)).bin", isDirectory: false)
      .standardizedFileURL
  }

  private static func sanitizedName(_ raw: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
    let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
    let text = String(mapped)
    return text.isEmpty ? "default" : text
  }

  private static var isRunningUnderTests: Bool {
    let env = ProcessInfo.processInfo.environment
    return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
  }
}

/// 兼容现有业务层调用的安全凭据存储门面：
/// 底层默认直接委托给 `LocalVaultSecureStore`（AES-GCM 256 单文件本地保险库），
/// 彻底消除无签名/ad-hoc 打包每次启动或升级覆盖 DMG 时系统反复弹出「钥匙串授权」密码框的问题。
nonisolated struct KeychainStore: SecureStoring {
  let service: String
  private let backingStore: LocalVaultSecureStore

  init(
    service: String = "org.substore.SubStoreMac",
    vaultURL: URL? = nil,
    migrationDefaultsSuiteName: String? = nil,
    legacyReader: (any LegacyKeychainReading)? = nil
  ) {
    self.service = service
    self.backingStore = LocalVaultSecureStore(
      service: service,
      vaultURL: vaultURL,
      migrationDefaultsSuiteName: migrationDefaultsSuiteName,
      legacyReader: legacyReader
    )
  }

  func set(_ data: Data, for key: String) throws {
    try backingStore.set(data, for: key)
  }

  func data(for key: String) throws -> Data? {
    try backingStore.data(for: key)
  }

  func removeValue(for key: String) throws {
    try backingStore.removeValue(for: key)
  }
}

nonisolated enum KeychainError: Error, Sendable, Equatable {
  case unhandled(OSStatus)
  case vaultCryptoFailed
  case vaultCorrupted
  case vaultStorageFailed(String)
}
