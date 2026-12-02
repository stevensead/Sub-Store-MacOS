import Foundation
import Security

protocol SecureStoring: Sendable {
  func set(_ data: Data, for key: String) throws
  func data(for key: String) throws -> Data?
  func removeValue(for key: String) throws
}

struct KeychainStore: SecureStoring {
  let service: String

  init(service: String = "org.substore.SubStoreMac") {
    self.service = service
  }

  func set(_ data: Data, for key: String) throws {
    try removeValue(for: key)

    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecValueData as String: data,
    ]
    let status = SecItemAdd(query as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw KeychainError.unhandled(status)
    }
  }

  func data(for key: String) throws -> Data? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)

    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess, let data = item as? Data else {
      throw KeychainError.unhandled(status)
    }
    return data
  }

  func removeValue(for key: String) throws {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
    ]
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw KeychainError.unhandled(status)
    }
  }
}

enum KeychainError: Error, Sendable, Equatable {
  case unhandled(OSStatus)
}
