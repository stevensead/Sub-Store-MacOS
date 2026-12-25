import Foundation
import Observation

/// 触发跨 Tab 同步信号的发起模块标识：用于避免模块自身已完成本地内存更新后再自我标脏。
enum ResourceSyncSource: Equatable, Sendable {
  case subscriptions
  case files
  case artifacts
  case shares
}

/// 跨 Tab 轻量级资源修订号总线：
/// 任一模块完成创建、编辑、重命名、克隆、删除或恢复后递增对应 revision，
/// 其他模块（如「分发」页的 Artifact / Share 来源列表）自动标脏并在切回时静默刷新。
@MainActor
@Observable
final class ResourceSyncBus {
  private(set) var subscriptionsRevision: Int = 0
  private(set) var filesRevision: Int = 0
  private(set) var artifactsRevision: Int = 0
  private(set) var sharesRevision: Int = 0
  private(set) var tagMutationRevision: Int = 0

  private(set) var lastSubscriptionsSource: ResourceSyncSource?
  private(set) var lastFilesSource: ResourceSyncSource?
  private(set) var lastArtifactsSource: ResourceSyncSource?
  private(set) var lastSharesSource: ResourceSyncSource?
  private(set) var lastTagMutationEvent: TagMutationEvent?

  func notifySubscriptionsChanged(source: ResourceSyncSource? = nil) {
    lastSubscriptionsSource = source
    subscriptionsRevision &+= 1
  }

  func notifyFilesChanged(source: ResourceSyncSource? = nil) {
    lastFilesSource = source
    filesRevision &+= 1
  }

  func notifyArtifactsChanged(source: ResourceSyncSource? = nil) {
    lastArtifactsSource = source
    artifactsRevision &+= 1
  }

  func notifySharesChanged(source: ResourceSyncSource? = nil) {
    lastSharesSource = source
    sharesRevision &+= 1
  }

  func notifyTagsMutated(_ event: TagMutationEvent) {
    lastTagMutationEvent = event
    tagMutationRevision &+= 1
  }

  func notifyAllChanged() {
    lastSubscriptionsSource = nil
    lastFilesSource = nil
    lastArtifactsSource = nil
    lastSharesSource = nil
    subscriptionsRevision &+= 1
    filesRevision &+= 1
    artifactsRevision &+= 1
    sharesRevision &+= 1
  }
}
