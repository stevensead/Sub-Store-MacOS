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
    shares.bindContext(
      contextID,
      client: client,
      baseURL: baseURL,
      shareBaseURL: profile?.shareBaseURL
    )
    artifacts.bindContext(contextID, client: client, baseURL: baseURL)
    settings.bindContext(
      contextID,
      client: client,
      baseURL: baseURL,
      profileID: profile?.id
    )
  }

  /// 汇总全量已加载模块的标签统计摘要（按全局 `tagOrder` 排序）。
  func buildGlobalTagSummaries(includeShares: Bool) -> [TagSummaryItem] {
    ResourceTags.buildSummaries(
      subs: subscriptions.subscriptions,
      collections: subscriptions.collections,
      shares: shares.shares,
      files: files.files,
      artifacts: artifacts.artifacts,
      tagOrder: settings.tagOrder,
      customTags: settings.customTags,
      includeShares: includeShares
    )
  }

  /// 收集某模块编辑器的当前模块标签与跨模块可复用标签。
  func collectCrossModuleTags(
    for module: TagModuleKey,
    includeShares: Bool,
    includeOtherModules: Bool = true
  ) -> CrossModuleTagCollection {
    ResourceTags.collectCrossModuleTags(
      currentModule: module,
      subs: subscriptions.subscriptions,
      collections: subscriptions.collections,
      shares: shares.shares,
      files: files.files,
      artifacts: artifacts.artifacts,
      tagOrder: settings.tagOrder,
      customTags: settings.customTags,
      includeShares: includeShares,
      includeOtherModules: includeOtherModules
    )
  }

  /// 打开全局标签管理前静默补齐尚未加载的业务模块数据，确保各模块计数徽章准确。
  func ensureLoadedForTagManagement(includeShares: Bool) async {
    async let settingsTask: Void = settings.loadIfNeeded()
    async let subsTask: Void = subscriptions.loadIfNeeded()
    async let filesTask: Void = files.loadIfNeeded()
    async let artifactsTask: Void = artifacts.loadIfNeeded()
    if includeShares {
      await shares.loadIfNeeded()
    }
    _ = await (settingsTask, subsTask, filesTask, artifactsTask)
  }

  /// 全局标签变更后立即更新全部本地内存状态与筛选器（后续刷新失败绝不回滚）。
  func applyTagMutationLocally(_ event: TagMutationEvent) {
    if event.modules.contains(.subCol) {
      subscriptions.applyTagMutationLocally(event.mutation)
    }
    if event.modules.contains(.file) {
      files.applyTagMutationLocally(event.mutation)
    }
    if event.modules.contains(.artifact) {
      artifacts.applyTagMutationLocally(event.mutation)
    }
    if event.modules.contains(.share) {
      shares.applyTagMutationLocally(event.mutation)
    }
  }

  /// 全局标签变更后并行静默刷新所有已加载模块；未加载的模块标记脏位。
  /// 返回 `true` 表示全部需要刷新的模块均刷新成功；任意模块失败仅返回 `false` 而不回滚本地状态。
  func refreshAfterTagMutation(includeShares: Bool) async -> Bool {
    let shouldReloadSubs = subscriptions.loadState != .idle
    if !shouldReloadSubs {
      subscriptions.markNeedsReload()
    }

    let shouldReloadFiles = files.loadState != .idle
    if !shouldReloadFiles {
      files.markNeedsReload()
    }

    let shouldReloadArtifacts = artifacts.loadState != .idle
    if !shouldReloadArtifacts {
      artifacts.markNeedsReload()
    }

    let shouldHandleShares = includeShares || !shares.shares.isEmpty
    let shouldReloadShares = shouldHandleShares && shares.loadState != .idle
    if shouldHandleShares && !shouldReloadShares {
      shares.markNeedsReload()
    }

    async let subsOK: Bool = reloadSubscriptionsIfNeeded(shouldReloadSubs)
    async let filesOK: Bool = reloadFilesIfNeeded(shouldReloadFiles)
    async let artifactsOK: Bool = reloadArtifactsIfNeeded(shouldReloadArtifacts)
    async let sharesOK: Bool = reloadSharesIfNeeded(shouldReloadShares)

    let results = await (subsOK, filesOK, artifactsOK, sharesOK)
    return results.0 && results.1 && results.2 && results.3
  }

  private func reloadSubscriptionsIfNeeded(_ shouldReload: Bool) async -> Bool {
    guard shouldReload else { return true }
    return await subscriptions.reloadQuietly()
  }

  private func reloadFilesIfNeeded(_ shouldReload: Bool) async -> Bool {
    guard shouldReload else { return true }
    return await files.reloadQuietly()
  }

  private func reloadArtifactsIfNeeded(_ shouldReload: Bool) async -> Bool {
    guard shouldReload else { return true }
    return await artifacts.reloadQuietly()
  }

  private func reloadSharesIfNeeded(_ shouldReload: Bool) async -> Bool {
    guard shouldReload else { return true }
    return await shares.reloadQuietly()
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
