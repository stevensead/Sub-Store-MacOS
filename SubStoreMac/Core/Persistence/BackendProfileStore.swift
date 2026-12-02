import Foundation

@MainActor
final class BackendProfileStore {
  private struct Metadata: Codable {
    let id: UUID
    var name: String
    let createdAt: Date
  }

  private let defaults: UserDefaults
  private let secureStore: any SecureStoring
  private let profilesKey = "backendProfiles"
  private let currentProfileKey = "currentBackendProfileID"

  init(
    defaults: UserDefaults = .standard,
    secureStore: any SecureStoring = KeychainStore()
  ) {
    self.defaults = defaults
    self.secureStore = secureStore
  }

  func profiles() -> [BackendProfile] {
    guard let data = defaults.data(forKey: profilesKey),
      let metadata = try? JSONDecoder().decode([Metadata].self, from: data)
    else {
      return []
    }

    return metadata.compactMap { item in
      guard
        let urlData = try? secureStore.data(for: secretKey(for: item.id)),
        let urlString = String(data: urlData, encoding: .utf8),
        let url = URL(string: urlString)
      else {
        return nil
      }
      return BackendProfile(
        id: item.id,
        name: item.name,
        baseURL: url,
        shareBaseURL: shareBaseURL(for: item.id),
        createdAt: item.createdAt
      )
    }
  }

  func currentProfile() -> BackendProfile? {
    guard let idString = defaults.string(forKey: currentProfileKey),
      let id = UUID(uuidString: idString)
    else {
      return nil
    }
    return profiles().first { $0.id == id }
  }

  func save(_ profile: BackendProfile, makeCurrent: Bool = true) throws {
    var metadata = loadMetadata()
    let item = Metadata(id: profile.id, name: profile.name, createdAt: profile.createdAt)

    if let index = metadata.firstIndex(where: { $0.id == profile.id }) {
      metadata[index] = item
    } else {
      metadata.append(item)
    }

    guard let encoded = try? JSONEncoder().encode(metadata),
      let urlData = profile.baseURL.absoluteString.data(using: .utf8)
    else {
      throw BackendProfileError.persistenceFailed
    }

    do {
      try secureStore.set(urlData, for: secretKey(for: profile.id))
      if let shareBaseURL = profile.shareBaseURL,
        let shareData = shareBaseURL.absoluteString.data(using: .utf8)
      {
        try secureStore.set(shareData, for: shareSecretKey(for: profile.id))
      } else {
        try secureStore.removeValue(for: shareSecretKey(for: profile.id))
      }
      defaults.set(encoded, forKey: profilesKey)
      if makeCurrent {
        defaults.set(profile.id.uuidString, forKey: currentProfileKey)
      }
    } catch {
      throw BackendProfileError.persistenceFailed
    }
  }

  func select(_ id: UUID) {
    defaults.set(id.uuidString, forKey: currentProfileKey)
  }

  func remove(_ id: UUID) throws {
    let metadata = loadMetadata().filter { $0.id != id }
    guard let encoded = try? JSONEncoder().encode(metadata) else {
      throw BackendProfileError.persistenceFailed
    }

    do {
      try secureStore.removeValue(for: secretKey(for: id))
      try secureStore.removeValue(for: shareSecretKey(for: id))
      defaults.set(encoded, forKey: profilesKey)
      if defaults.string(forKey: currentProfileKey) == id.uuidString {
        defaults.removeObject(forKey: currentProfileKey)
      }
    } catch {
      throw BackendProfileError.persistenceFailed
    }
  }

  private func loadMetadata() -> [Metadata] {
    guard let data = defaults.data(forKey: profilesKey),
      let metadata = try? JSONDecoder().decode([Metadata].self, from: data)
    else {
      return []
    }
    return metadata
  }

  private func secretKey(for id: UUID) -> String {
    "backend-profile-\(id.uuidString)-base-url"
  }

  private func shareSecretKey(for id: UUID) -> String {
    "backend-profile-\(id.uuidString)-share-base-url"
  }

  private func shareBaseURL(for id: UUID) -> URL? {
    guard
      let data = try? secureStore.data(for: shareSecretKey(for: id)),
      let value = String(data: data, encoding: .utf8)
    else {
      return nil
    }
    return URL(string: value)
  }
}
