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
