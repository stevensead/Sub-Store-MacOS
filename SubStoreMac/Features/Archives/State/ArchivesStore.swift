import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class ArchivesStore {
  enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case refreshing
    case failed(String)
  }

  enum WriteState: Equatable {
    case ready
    case submitting
    case succeeded(String)
    case failed(String)
  }

  private(set) var loadState: LoadState = .idle
  private(set) var writeState: WriteState = .ready
  private(set) var entries: [ArchiveEntry] = []
  var searchText = ""
  var selectedTag: String?
  var selectedIDs = Set<String>()
  var isSelectionMode = false

  @ObservationIgnored private var service: ArchiveService?
  @ObservationIgnored private var baseURL: URL?

  var filteredEntries: [ArchiveEntry] {
    entries.filter { entry in
      let matchesSearch =
        searchText.isEmpty
        || entry.displayTitle.localizedCaseInsensitiveContains(searchText)
        || (entry.name?.localizedCaseInsensitiveContains(searchText) == true)
        || (entry.remark?.localizedCaseInsensitiveContains(searchText) == true)
      let matchesTag =
        selectedTag == nil
        || (entry.tag ?? []).contains(selectedTag ?? "")
      return matchesSearch && matchesTag
    }
  }

  var tags: [String] {
    orderedUniqueTags(entries.map { $0.tag ?? [] })
  }

  /// 按全局 `tagOrder` 排序归档条目中的标签（对齐 Web `2.35.0` 归档标签全局排序）。
  func tags(orderedBy tagOrder: [String]) -> [String] {
    sortTagsByGlobalOrder(tags, tagOrder: tagOrder)
  }

  var isFiltering: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedTag != nil
  }

  func clearFilters() {
    searchText = ""
    selectedTag = nil
  }

  /// 获取归档条目的完整详情（含完整 `snapshot` JSON）。
  func detail(for entry: ArchiveEntry) async throws -> ArchiveEntry {
    guard let baseURL, let service else {
      throw SubscriptionStoreError.missingConnection
    }
    return try await service.detail(id: entry.id, baseURL: baseURL)
  }

  /// 将归档条目的 `snapshot` 格式化为高亮友好的漂亮 JSON 字符串。
  nonisolated static func formattedSnapshotJSON(for entry: ArchiveEntry) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let snapshot = entry.snapshot,
      let data = try? encoder.encode(snapshot),
      let text = String(data: data, encoding: .utf8)
    {
      return text
    }
    if let data = try? encoder.encode(entry),
      let text = String(data: data, encoding: .utf8)
    {
      return text
    }
    return "{}"
  }

  /// 归档恢复成功后通知 `ResourceSyncBus` 联动刷新对应资源列表。
  static func notifySyncBus(_ syncBus: ResourceSyncBus, for itemType: ArchiveItemType) {
    switch itemType {
    case .subscription, .collection:
      syncBus.notifySubscriptionsChanged()
    case .file:
      syncBus.notifyFilesChanged()
    case .artifact:
      syncBus.notifyArtifactsChanged()
    case .share:
      syncBus.notifySharesChanged()
    case .unknown:
      syncBus.notifyAllChanged()
    }
  }

  func configure(client: any APIClient, baseURL: URL?) {
    entries = []
    selectedIDs = []
    isSelectionMode = false
    loadState = .idle
    writeState = .ready
    self.baseURL = baseURL
    service = ArchiveService(client: client)
  }

  func load(force: Bool = false) async {
    guard force || loadState == .idle || isFailed else { return }
    guard let baseURL, let service else {
      loadState = .failed(L10n.tr("尚未连接后端"))
      return
    }
    loadState = entries.isEmpty ? .loading : .refreshing
    do {
      entries = try await service.list(baseURL: baseURL)
      updateEmptyState()
    } catch is CancellationError {
      return
    } catch {
      loadState = .failed(error.localizedDescription)
    }
  }

  func restore(_ entry: ArchiveEntry) async -> Bool {
    writeState = .submitting
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      _ = try await service.restore(id: entry.id, baseURL: baseURL)
      withAnimation(.snappy(duration: 0.22)) {
        entries.removeAll { $0.id == entry.id }
      }
      selectedIDs.remove(entry.id)
      updateEmptyState()
      writeState = .succeeded(L10n.tr("已恢复“%@”", entry.displayTitle))
      return true
    } catch {
      writeState = .failed(L10n.tr("恢复失败，归档条目已保留：%@", error.localizedDescription))
      return false
    }
  }

  func delete(_ entry: ArchiveEntry) async -> Bool {
    writeState = .submitting
    guard let baseURL, let service else {
      writeState = .failed(L10n.tr("尚未连接后端"))
      return false
    }
    do {
      _ = try await service.delete(id: entry.id, baseURL: baseURL)
      withAnimation(.snappy(duration: 0.22)) {
        entries.removeAll { $0.id == entry.id }
      }
      selectedIDs.remove(entry.id)
      updateEmptyState()
      writeState = .succeeded(L10n.tr("已永久删除“%@”", entry.displayTitle))
      return true
    } catch {
      writeState = .failed(error.localizedDescription)
      return false
    }
  }

  @discardableResult
  func restoreSelected() async -> [ArchiveItemType] {
    let selected = entries.filter { selectedIDs.contains($0.id) }
    var restoredTypes: [ArchiveItemType] = []
    for entry in selected {
      if await restore(entry) {
        restoredTypes.append(entry.itemType)
      }
    }
    finishBatch(action: .restore, total: selected.count, succeeded: restoredTypes.count)
    return restoredTypes
  }

  func deleteSelected() async {
    let selected = entries.filter { selectedIDs.contains($0.id) }
    var succeeded = 0
    for entry in selected {
      if await delete(entry) {
        succeeded += 1
      }
    }
    finishBatch(action: .delete, total: selected.count, succeeded: succeeded)
  }

  func move(
    type: ArchiveItemType,
    from offsets: IndexSet,
    to destination: Int
  ) async {
    guard !isFiltering else { return }
    var group = entries.filter { $0.itemType == type }
    group.move(fromOffsets: offsets, toOffset: destination)
    var iterator = group.makeIterator()
    for index in entries.indices where entries[index].itemType == type {
      if let next = iterator.next() {
        entries[index] = next
      }
    }
    guard let baseURL, let service else { return }
    do {
      entries = try await service.sort(ids: entries.map(\.id), baseURL: baseURL)
    } catch {
      writeState = .failed(L10n.tr("归档排序失败：%@", error.localizedDescription))
      await load(force: true)
    }
  }

  func toggleSelection(_ entry: ArchiveEntry) {
    if selectedIDs.contains(entry.id) {
      selectedIDs.remove(entry.id)
    } else {
      selectedIDs.insert(entry.id)
    }
  }

  func toggleSelectAll() {
    let visibleIDs = Set(filteredEntries.map(\.id))
    if visibleIDs.isSubset(of: selectedIDs) {
      selectedIDs.subtract(visibleIDs)
    } else {
      selectedIDs.formUnion(visibleIDs)
    }
  }

  func exitSelectionMode() {
    selectedIDs.removeAll()
    isSelectionMode = false
  }

  func clearWriteState() {
    writeState = .ready
  }

  private var isFailed: Bool {
    if case .failed = loadState { return true }
    return false
  }

  private enum BatchAction {
    case restore
    case delete
  }

  private func finishBatch(action: BatchAction, total: Int, succeeded: Int) {
    selectedIDs.removeAll()
    isSelectionMode = false
    switch action {
    case .restore:
      writeState =
        succeeded == total
        ? .succeeded(L10n.tr("已恢复 %lld 项归档", succeeded))
        : .failed(L10n.tr("批量恢复完成：成功 %lld 项，失败 %lld 项", succeeded, total - succeeded))
    case .delete:
      writeState =
        succeeded == total
        ? .succeeded(L10n.tr("已删除 %lld 项归档", succeeded))
        : .failed(L10n.tr("批量删除完成：成功 %lld 项，失败 %lld 项", succeeded, total - succeeded))
    }
  }

  private func updateEmptyState() {
    loadState = entries.isEmpty ? .empty : .loaded
  }
}
