import Foundation
import Observation

/// 会话级主 Tab Store 容器：
/// 统一持有五个长期存活的业务 Store，在 `RootView` 通过 `.environment(...)` 注入，
/// 彻底消除切换主 Tab 或切换分发子分段（分享 / 同步）时重建 Store 与重复全量拉取。
@MainActor
@Observable
final class AppTabStores {
  let subscriptions = SubscriptionsStore()
  let files = FilesStore()
  let shares = SharesStore()
  let artifacts = ArtifactsStore()
  let settings = SettingsStore()

  /// 切换或初始化后端连接上下文时统一隔离全部业务 Store 缓存，防止多后端串数据。
  func bindContext(
    _ contextID: String,
    client: any APIClient,
    profile: BackendProfile?
  ) {
    let baseURL = profile?.baseURL
    subscriptions.bindContext(contextID, client: client, baseURL: baseURL)
    files.bindContext(contextID, client: client, baseURL: baseURL)
    shares.bindContext(contextID, client: client, baseURL: baseURL)
    artifacts.bindContext(contextID, client: client, baseURL: baseURL)
    settings.bindContext(
      contextID,
      client: client,
      baseURL: baseURL,
      profileID: profile?.id
    )
  }

  /// 响应 `ResourceSyncBus` 变更：仅按依赖关系标脏，待用户切回对应 Tab 时静默刷新。
  func handleSubscriptionsChanged(source: ResourceSyncSource?) {
    if source != .subscriptions {
      subscriptions.markNeedsReload()
    }
    files.markNeedsReload()
    shares.markNeedsReload()
    artifacts.markNeedsReload()
    settings.markArchiveCountNeedsReload()
  }

  func handleFilesChanged(source: ResourceSyncSource?) {
    if source != .files {
      files.markNeedsReload()
    }
    shares.markNeedsReload()
    artifacts.markNeedsReload()
    settings.markArchiveCountNeedsReload()
  }

  func handleArtifactsChanged(source: ResourceSyncSource?) {
    if source != .artifacts {
      artifacts.markNeedsReload()
    }
    settings.markArchiveCountNeedsReload()
  }

  func handleSharesChanged(source: ResourceSyncSource?) {
    if source != .shares {
      shares.markNeedsReload()
    }
    settings.markArchiveCountNeedsReload()
  }
}
