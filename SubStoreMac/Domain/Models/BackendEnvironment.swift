import Foundation

struct BackendEnvironment: Decodable, Sendable, Equatable {
  let backend: String
  let version: String?
  let feature: [String: JSONValue]
  let meta: JSONValue?

  var capabilities: BackendCapabilities {
    BackendCapabilities(
      archive: feature["archive"]?.boolValue ?? false,
      share: feature["share"]?.boolValue ?? false,
      tags: feature["tags"]?.boolValue ?? false
    )
  }

  /// 当前后端是否启用了分享能力。
  var supportsShare: Bool {
    capabilities.share
  }

  /// 当前后端是否启用了归档回收站能力。
  var supportsArchive: Bool {
    capabilities.archive
  }

  /// 当前后端是否支持 `/api/tags*` 标签集中管理原子接口（Sub-Store >= 2.46.0）。
  var supportsTags: Bool {
    capabilities.tags
  }

  /// 后端是否检测到新版本可供升级。
  var hasNewVersion: Bool {
    if feature["hasNewVersion"]?.boolValue == true {
      return true
    }
    if case .object(let dict) = meta {
      if dict["hasNewVersion"]?.boolValue == true {
        return true
      }
      if case .string(let latest) = dict["latestVersion"],
        let current = version,
        !latest.isEmpty,
        latest != current
      {
        return true
      }
    }
    return false
  }
}

struct BackendCapabilities: Sendable, Equatable {
  let archive: Bool
  let share: Bool
  let tags: Bool

  init(archive: Bool, share: Bool, tags: Bool = false) {
    self.archive = archive
    self.share = share
    self.tags = tags
  }
}
