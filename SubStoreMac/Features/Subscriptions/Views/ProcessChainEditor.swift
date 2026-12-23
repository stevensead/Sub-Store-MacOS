import SwiftUI

// MARK: - 操作链可视化与 JSON 原文双模式同步契约

nonisolated enum ProcessChainJSONSync {
  enum SyncError: LocalizedError, Equatable {
    case invalidJSON
    case emptyArrayExpected

    var errorDescription: String? {
      switch self {
      case .invalidJSON:
        L10n.tr("JSON 格式无效或不符合处理器数组结构，请检查括号与字段类型。")
      case .emptyArrayExpected:
        L10n.tr("操作链 JSON 必须是由处理器对象组成的数组（如 []）。")
      }
    }
  }

  /// 将操作链编码为格式化 JSON 文本（保留未知字段与顺序）。
  static func encode(_ processes: [SubscriptionProcess]) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(processes),
      let text = String(data: data, encoding: .utf8)
    else {
      return "[]"
    }
    return text
  }

  /// 从 JSON 文本解码回 `[SubscriptionProcess]`，自动补齐缺失或重复的 `id`。
  static func decode(_ text: String) throws -> [SubscriptionProcess] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      return []
    }
    guard let data = trimmed.data(using: .utf8) else {
      throw SyncError.invalidJSON
    }
    let decoded: [SubscriptionProcess]
    do {
      decoded = try JSONDecoder().decode([SubscriptionProcess].self, from: data)
    } catch {
      if let single = try? JSONDecoder().decode(SubscriptionProcess.self, from: data) {
        decoded = [single]
      } else {
        throw SyncError.invalidJSON
      }
    }
    return normalizeIDs(decoded)
  }

  /// 复制单条处理器生成唯一 ID 副本，保留所有参数。
  static func duplicate(_ process: SubscriptionProcess, existingIDs: Set<String>)
    -> SubscriptionProcess
  {
    var copy = process
    var candidate = UUID().uuidString
    while existingIDs.contains(candidate) {
      candidate = UUID().uuidString
    }
    copy.id = candidate
    return copy
  }

  /// 计算截至指定步骤（含该步）参与单步预览的排除 ID 集合。
  static func excludedIDsForStepPreview(
    processes: [SubscriptionProcess],
    throughIndex: Int
  ) -> Set<String> {
    var excluded = Set<String>()
    for (index, process) in processes.enumerated() where index > throughIndex {
      if let id = process.id {
        excluded.insert(id)
      }
    }
    return excluded
  }

  static func normalizeIDs(_ list: [SubscriptionProcess]) -> [SubscriptionProcess] {
    var seen = Set<String>()
    return list.map { item in
      var copy = item
      if let existing = copy.id, !existing.isEmpty, seen.insert(existing).inserted {
        return copy
      }
      var generated = UUID().uuidString
      while !seen.insert(generated).inserted {
        generated = UUID().uuidString
      }
      copy.id = generated
      return copy
    }
  }
}

// MARK: - 14 类宽屏内联节点处理器管线编辑器

/// 桌面级宽屏内联节点操作管线编辑器：
/// - 全部 14 类处理器与脚本处理器默认全部展开平铺（`collapsedProcessIDs` 默认为空），无需二次弹窗即可直接编辑；
/// - 支持整链「可视化管线 ↔ JSON 原文」与单步「表单 ↔ JSON」双向无损同步，未知扩展字段零丢失；
/// - 顶栏提供「全部收起 / 全部展开」、添加操作、整链预览、剪贴板导入/导出与帮助说明；
/// - 支持拖拽换位、上下移、复制、删除确认、长脚本按需放大弹窗编辑与新增卡片自动滚动定位。
struct ProcessChainEditor: View {
  enum ViewMode: String, CaseIterable, Identifiable {
    case visual
    case json

    var id: Self { self }
    var title: String { self == .visual ? L10n.tr("可视化管线") : L10n.tr("JSON 原文") }
  }

  @Binding var processes: [SubscriptionProcess]
  @Binding var previewExcludedProcessIDs: Set<String>
  var allowedTypes: Set<String>?
  var context: ProcessEditorContext = .subscription
  /// 新增处理器后的滚动定位回调（传入新卡片的 `id`）。
  var onDidAddProcess: ((String) -> Void)?
  /// 可选回调：点击单步「预览至此步」或顶部「预览链路」时触发，参数为要排除的处理器 ID 集合。
  var onPreviewChain: ((Set<String>) -> Void)?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var viewMode: ViewMode = .visual
  @State private var rawJSONText = "[]"
  @State private var rawJSONLanguage: SubStoreCodeLanguage = .json
  @State private var jsonSyncError: String?
  /// 默认为空集合，所有步骤默认全部展开平铺。
  @State private var collapsedProcessIDs: Set<String> = []
  @State private var draggedProcessID: String?
  @State private var dropTargetProcessID: String?
  @State private var showsCatalog = false
  @State private var expandedScriptProcess: ProcessPresentation?
  @State private var helpContent: ProcessChainHelpContent?
  @State private var pendingDeletion: ProcessPresentation?
  @State private var importError: String?

  private var allProcessIDs: Set<String> {
    Set(processes.enumerated().map { processKey(for: $0.element, index: $0.offset) })
  }

  private var areAllCollapsed: Bool {
    !processes.isEmpty && allProcessIDs.isSubset(of: collapsedProcessIDs)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      toolbarHeader

      if let jsonSyncError {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: jsonSyncError)
        }
      }

      if viewMode == .json {
        chainJSONEditorCard
      } else if processes.isEmpty {
        EmptyStateCard(
          systemImage: "point.3.connected.trianglepath.dotted",
          title: L10n.tr("还没有节点操作"),
          message: L10n.tr("从 14 类内置处理器中选择过滤、排序、重命名、去重或脚本操作，按顺序编排并在卡片内直接编辑参数。"),
          tone: .blue,
          actionTitle: L10n.tr("浏览 14 类操作目录"),
          actionSystemImage: "plus"
        ) {
          showsCatalog = true
        }
      } else {
        VStack(spacing: 12) {
          ForEach(Array(processes.enumerated()), id: \.element.id) { index, process in
            let cardKey = processKey(for: process, index: index)
            let processBinding = ProcessChainBinding.makeProcessBinding(
              for: process,
              fallbackIndex: index,
              processes: $processes
            )
            InlineProcessCard(
              process: processBinding,
              index: index,
              totalCount: processes.count,
              context: context,
              isCollapsed: collapsedProcessIDs.contains(cardKey),
              isDropTarget: dropTargetProcessID == cardKey && draggedProcessID != cardKey,
              participatesInPreview: isParticipatingInPreview(process),
              canPreview: ProcessPreviewContract.canPreview(process),
              hasPreviewAction: onPreviewChain != nil,
              onToggleCollapse: {
                toggleCollapse(for: cardKey)
              },
              onTogglePreviewParticipation: {
                togglePreviewParticipation(for: process)
              },
              onPreviewThroughStep: {
                let excluded = ProcessChainJSONSync.excludedIDsForStepPreview(
                  processes: processes,
                  throughIndex: index
                )
                onPreviewChain?(excluded)
              },
              onMoveUp: {
                moveProcess(at: index, offset: -1)
              },
              onMoveDown: {
                moveProcess(at: index, offset: 1)
              },
              onDuplicate: {
                duplicateProcess(process, after: index)
              },
              onCopyJSON: {
                copy(process)
              },
              onRequestDelete: {
                pendingDeletion = ProcessPresentation(process: process)
              },
              onOpenExpandedScriptEditor: ScriptProcessContract.supports(process.type)
                ? {
                  expandedScriptProcess = ProcessPresentation(process: processBinding.wrappedValue)
                }
                : nil
            )
            .id(cardKey)
            .draggable(cardKey) {
              dragPreviewPill(for: process, index: index)
                .onAppear {
                  draggedProcessID = cardKey
                }
            }
            .dropDestination(for: String.self) { droppedItems, _ in
              defer {
                draggedProcessID = nil
                dropTargetProcessID = nil
              }
              guard let sourceID = droppedItems.first else { return false }
              return reorderProcess(fromID: sourceID, toID: cardKey)
            } isTargeted: { targeted in
              if targeted {
                dropTargetProcessID = cardKey
              } else if dropTargetProcessID == cardKey {
                dropTargetProcessID = nil
              }
            }
          }
        }
      }

      Text(L10n.tr("所有步骤默认展开平铺，修改实时生效；支持卡片拖拽调整顺序、单步「表单 / JSON」切换及整链 JSON 原文双向无损同步。"))
        .font(SubStoreTypography.footnote)
        .foregroundStyle(SubStorePalette.ink3)
        .padding(.horizontal, 6)
    }
    .sheet(isPresented: $showsCatalog) {
      ProcessCatalogSheet(allowedTypes: allowedTypes) { definition in
        let created = definition.makeProcess()
        processes.append(created)
        showsCatalog = false
        if let createdID = created.id {
          collapsedProcessIDs.remove(createdID)
          onDidAddProcess?(createdID)
        }
      }
    }
    .sheet(item: $expandedScriptProcess) { presentation in
      ScriptProcessEditor(process: presentation.process, context: context) { updated in
        guard let index = processes.firstIndex(where: { $0.id == updated.id }) else { return }
        processes[index] = updated
      }
    }
    .sheet(item: $helpContent) { content in
      ProcessChainHelpSheet(content: content)
    }
    .sheet(item: $pendingDeletion) { presentation in
      let definition = ProcessDefinition.definition(for: presentation.process.type)
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("删除操作"),
        subject: SubStoreConfirmSheet.Subject(
          icon: definition?.systemImage ?? "puzzlepiece.extension",
          name: displayName(presentation),
          meta: ProcessSummaryFormatter.summarize(presentation.process)
        ),
        reason: L10n.tr("删除后无法恢复；如果只是暂时停用，可以关闭卡片右上角开关。"),
        confirmTitle: L10n.tr("删除操作")
      ) {
        deleteProcess(presentation.process)
      }
    }
    .alert(
      L10n.tr("无法导入操作链"),
      isPresented: Binding(
        get: { importError != nil },
        set: { if !$0 { importError = nil } }
      )
    ) {
      Button(L10n.tr("确定")) {}
    } message: {
      Text(importError ?? "")
    }
  }

  // MARK: - 操作链顶栏

  private var toolbarHeader: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "point.3.connected.trianglepath.dotted")
          .font(SubStoreTypography.icon(13, .semibold))
          .foregroundStyle(SubStorePalette.control)

        Text(L10n.tr("节点操作链"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink2)

        StatusPill(
          L10n.tr("%lld 步", processes.count),
          tone: processes.isEmpty ? .neutral : .blue
        )

        Spacer(minLength: 8)
      }
      .padding(.horizontal, 6)

      HStack(spacing: 8) {
        SubStoreSegmented(
          selection: Binding(
            get: { viewMode },
            set: { switchViewMode(to: $0) }
          ),
          options: ViewMode.allCases,
          small: true
        ) { mode in
          Text(verbatim: mode.title)
        }
        .frame(width: 210)
        .accessibilityIdentifier("操作链视图模式分段")

        if viewMode == .visual, !processes.isEmpty {
          Button {
            toggleAllCollapsed()
          } label: {
            Label(
              areAllCollapsed ? L10n.tr("全部展开") : L10n.tr("全部收起"),
              systemImage: areAllCollapsed
                ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
            )
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("全部收起展开操作链")
        }

        Spacer(minLength: 8)

        if viewMode == .visual {
          Button {
            showsCatalog = true
          } label: {
            Label(L10n.tr("添加操作"), systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .accessibilityIdentifier("添加操作")
        } else {
          Button {
            applyRawJSONChanges(switchBackToVisual: false)
          } label: {
            Label(L10n.tr("同步至管线"), systemImage: "checkmark.circle")
          }
          .buttonStyle(.primary(.small))
          .accessibilityIdentifier("同步操作链JSON")
        }

        if let onPreviewChain, !processes.isEmpty {
          Button {
            if viewMode == .json {
              guard applyRawJSONChanges(switchBackToVisual: false) else { return }
            }
            onPreviewChain(previewExcludedProcessIDs)
          } label: {
            Label(L10n.tr("预览链路"), systemImage: "eye")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("预览当前操作链")
        }

        Menu {
          Button(L10n.tr("从剪贴板导入 JSON"), systemImage: "doc.on.clipboard") {
            importFromPasteboard()
          }
          Button(L10n.tr("复制全部操作 JSON"), systemImage: "doc.on.doc") {
            copyAll()
          }
          .disabled(processes.isEmpty)
        } label: {
          Image(systemName: "ellipsis.circle")
            .font(SubStoreTypography.icon(16, .medium))
            .foregroundStyle(SubStorePalette.ink2)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(L10n.tr("操作链更多功能"))

        Button {
          helpContent = .overview
        } label: {
          Image(systemName: "questionmark.circle")
            .font(SubStoreTypography.icon(16, .medium))
            .foregroundStyle(SubStorePalette.ink2)
        }
        .buttonStyle(.plain)
        .help(L10n.tr("查看节点操作链帮助"))
        .accessibilityLabel(L10n.tr("节点操作帮助"))
        .accessibilityIdentifier("节点操作帮助")
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .raised(
        .card,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.resourceCard, style: .continuous)
      )
    }
  }

  // MARK: - 整链 JSON 原文编辑卡

  private var chainJSONEditorCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      SubStoreCodeEditorView(
        title: L10n.tr("操作链 JSON"),
        text: $rawJSONText,
        language: $rawJSONLanguage,
        embedded: true,
        allowsLanguageSwitching: false,
        allowsFileImport: false,
        allowsFormatting: true,
        editorAccessibilityIdentifier: "操作链JSON编辑器"
      )
      .frame(minHeight: 360, idealHeight: 420)
      .clipShape(
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .padding(14)
    .raised(
      .card,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.resourceCard, style: .continuous)
    )
  }

  private func dragPreviewPill(for process: SubscriptionProcess, index: Int) -> some View {
    let definition = ProcessDefinition.definition(for: process.type)
    return HStack(spacing: 8) {
      Text(verbatim: "#\(index + 1)")
        .font(SubStoreTypography.tag.weight(.semibold))
        .foregroundStyle(SubStorePalette.control)
      Text(verbatim: displayName(for: process, definition: definition))
        .font(SubStoreTypography.body.weight(.medium))
        .foregroundStyle(SubStorePalette.ink)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(
      SubStorePalette.card,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
        .strokeBorder(SubStorePalette.control, lineWidth: 1)
    }
  }

  // MARK: - 双模式同步

  private func switchViewMode(to next: ViewMode) {
    guard next != viewMode else { return }
    jsonSyncError = nil
    switch next {
    case .json:
      rawJSONText = ProcessChainJSONSync.encode(processes)
      viewMode = .json
    case .visual:
      _ = applyRawJSONChanges(switchBackToVisual: true)
    }
  }

  @discardableResult
  private func applyRawJSONChanges(switchBackToVisual: Bool) -> Bool {
    jsonSyncError = nil
    do {
      let decoded = try ProcessChainJSONSync.decode(rawJSONText)
      processes = decoded
      let validIDs = Set(decoded.compactMap(\.id))
      previewExcludedProcessIDs = previewExcludedProcessIDs.intersection(validIDs)
      collapsedProcessIDs = collapsedProcessIDs.intersection(validIDs)
      if switchBackToVisual {
        viewMode = .visual
      }
      return true
    } catch {
      jsonSyncError = error.localizedDescription
      return false
    }
  }

  // MARK: - 交互逻辑

  private func processKey(for process: SubscriptionProcess, index: Int) -> String {
    if let id = process.id, !id.isEmpty { return id }
    return "process-fallback-\(index)-\(process.type)"
  }

  private func toggleCollapse(for key: String) {
    let update = {
      if collapsedProcessIDs.contains(key) {
        collapsedProcessIDs.remove(key)
      } else {
        collapsedProcessIDs.insert(key)
      }
    }
    if reduceMotion {
      update()
    } else {
      withAnimation(.easeOut(duration: 0.18)) {
        update()
      }
    }
  }

  private func toggleAllCollapsed() {
    let update = {
      if areAllCollapsed {
        collapsedProcessIDs.removeAll()
      } else {
        collapsedProcessIDs = allProcessIDs
      }
    }
    if reduceMotion {
      update()
    } else {
      withAnimation(.easeOut(duration: 0.18)) {
        update()
      }
    }
  }

  private func moveProcess(at index: Int, offset: Int) {
    let target = index + offset
    guard processes.indices.contains(index), processes.indices.contains(target) else { return }
    processes.swapAt(index, target)
  }

  private func reorderProcess(fromID: String, toID: String) -> Bool {
    guard fromID != toID,
      let fromIndex = processes.enumerated().first(where: {
        processKey(for: $0.element, index: $0.offset) == fromID
      })?.offset,
      let toIndex = processes.enumerated().first(where: {
        processKey(for: $0.element, index: $0.offset) == toID
      })?.offset
    else {
      return false
    }
    let destination = toIndex > fromIndex ? toIndex + 1 : toIndex
    processes.move(fromOffsets: IndexSet(integer: fromIndex), toOffset: destination)
    return true
  }

  private func duplicateProcess(_ process: SubscriptionProcess, after index: Int) {
    let existingIDs = Set(processes.compactMap(\.id))
    let cloned = ProcessChainJSONSync.duplicate(process, existingIDs: existingIDs)
    let insertIndex = min(index + 1, processes.count)
    processes.insert(cloned, at: insertIndex)
    if let clonedID = cloned.id {
      collapsedProcessIDs.remove(clonedID)
      onDidAddProcess?(clonedID)
    }
  }

  private func isParticipatingInPreview(_ process: SubscriptionProcess) -> Bool {
    ProcessPreviewContract.canPreview(process)
      && !(process.id.map(previewExcludedProcessIDs.contains) ?? false)
  }

  private func setPreviewParticipation(_ participates: Bool, for process: SubscriptionProcess) {
    guard let id = process.id, ProcessPreviewContract.canPreview(process) else { return }
    if participates {
      previewExcludedProcessIDs.remove(id)
    } else {
      previewExcludedProcessIDs.insert(id)
    }
  }

  private func togglePreviewParticipation(for process: SubscriptionProcess) {
    setPreviewParticipation(!isParticipatingInPreview(process), for: process)
  }

  private func copy(_ process: SubscriptionProcess) {
    if let data = try? JSONEncoder.processPretty.encode(process),
      let text = String(data: data, encoding: .utf8)
    {
      ClipboardService.copy(text)
    }
  }

  private func copyAll() {
    ClipboardService.copy(ProcessChainJSONSync.encode(processes))
  }

  private func importFromPasteboard() {
    guard let value = ClipboardService.currentString(),
      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      importError = L10n.tr("剪贴板中没有文本")
      return
    }
    do {
      let parsed = try ProcessChainJSONSync.decode(value)
      var existingIDs = Set(processes.compactMap(\.id))
      var lastAddedID: String?
      for item in parsed {
        let copy: SubscriptionProcess
        if let id = item.id, !existingIDs.contains(id) {
          existingIDs.insert(id)
          copy = item
        } else {
          copy = ProcessChainJSONSync.duplicate(item, existingIDs: existingIDs)
          if let id = copy.id { existingIDs.insert(id) }
        }
        processes.append(copy)
        if let id = copy.id {
          collapsedProcessIDs.remove(id)
          lastAddedID = id
        }
      }
      if viewMode == .json {
        rawJSONText = ProcessChainJSONSync.encode(processes)
      } else if let lastAddedID {
        onDidAddProcess?(lastAddedID)
      }
    } catch {
      importError = L10n.tr("剪贴板内容不是有效的 Sub-Store 操作 JSON")
    }
  }

  private func displayName(
    for process: SubscriptionProcess,
    definition: ProcessDefinition?
  ) -> String {
    process.customName.flatMap { $0.isEmpty ? nil : $0 } ?? definition?.title ?? process.type
  }

  private func displayName(_ presentation: ProcessPresentation) -> String {
    displayName(
      for: presentation.process,
      definition: ProcessDefinition.definition(for: presentation.process.type)
    )
  }

  private func deleteProcess(_ process: SubscriptionProcess) {
    if let id = process.id, let index = processes.firstIndex(where: { $0.id == id }) {
      processes.remove(at: index)
    } else if let index = processes.firstIndex(of: process) {
      processes.remove(at: index)
    }
    if let id = process.id {
      previewExcludedProcessIDs.remove(id)
      collapsedProcessIDs.remove(id)
    }
  }
}

private struct ProcessPresentation: Identifiable {
  let process: SubscriptionProcess
  var id: String { process.id ?? process.type }
}

// MARK: - 14 类处理器全目录选择弹窗

private struct ProcessCatalogSheet: View {
  @Environment(\.dismiss) private var dismiss
  let allowedTypes: Set<String>?
  let onSelect: (ProcessDefinition) -> Void

  @State private var searchText = ""

  private var groups: [(category: ProcessCategory, items: [ProcessDefinition])] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    return ProcessDefinition.grouped(allowedTypes: allowedTypes).compactMap { group in
      let filteredItems =
        query.isEmpty
        ? group.items
        : group.items.filter {
          $0.title.localizedCaseInsensitiveContains(query)
            || $0.summary.localizedCaseInsensitiveContains(query)
            || $0.type.localizedCaseInsensitiveContains(query)
        }
      return filteredItems.isEmpty ? nil : (group.category, filteredItems)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        SubStoreTile(
          systemImage: "point.3.connected.trianglepath.dotted",
          tone: .blue,
          size: .small
        )
        VStack(alignment: .leading, spacing: 1) {
          Text(L10n.tr("添加节点操作"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("按 4 大分类选择处理器，追加至管线末尾后自动展开并定位"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("关闭")) { dismiss() }
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      SubStoreSearchField(L10n.tr("搜索 14 类处理器名称或功能"), text: $searchText, desk: true)
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)

      ScrollView {
        if groups.isEmpty {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: L10n.tr("没有匹配的处理器"),
            message: L10n.tr("尝试更改搜索词或清空筛选条件。")
          )
          .padding(24)
        } else {
          VStack(alignment: .leading, spacing: 18) {
            ForEach(groups, id: \.category.id) { group in
              VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: group.category.title)
                  .font(SubStoreTypography.section)
                  .foregroundStyle(SubStorePalette.ink3)
                  .padding(.horizontal, 6)

                VStack(spacing: 0) {
                  ForEach(Array(group.items.enumerated()), id: \.element.id) { index, definition in
                    let isFirst = index == 0
                    let isLast = index == group.items.count - 1
                    let tone = tone(for: group.category)
                    Button {
                      onSelect(definition)
                    } label: {
                      HStack(spacing: 12) {
                        SubStoreBubble(size: 30, fill: tone.tint) {
                          Image(systemName: definition.systemImage)
                            .font(SubStoreTypography.icon(14, .medium))
                            .foregroundStyle(tone.ink)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                          HStack(spacing: 6) {
                            Text(verbatim: definition.title)
                              .font(SubStoreTypography.body.weight(.medium))
                              .foregroundStyle(SubStorePalette.ink)
                            Text(verbatim: definition.type)
                              .font(SubStoreTypography.tag)
                              .foregroundStyle(SubStorePalette.ink3)
                          }
                          Text(verbatim: definition.summary)
                            .font(SubStoreTypography.facts)
                            .foregroundStyle(SubStorePalette.ink3)
                            .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "plus.circle")
                          .font(SubStoreTypography.icon(17, .medium))
                          .foregroundStyle(SubStorePalette.control)
                      }
                      .padding(.horizontal, SubStoreMetrics.Spacing.formCardInnerHorizontal)
                      .padding(.vertical, 10)
                      .background(FormCardSlice(first: isFirst, last: isLast))
                      .overlay(alignment: .bottom) {
                        if !isLast {
                          Rectangle()
                            .fill(SubStorePalette.line)
                            .frame(height: SubStoreMetrics.Size.hairline)
                            .padding(.leading, 56)
                        }
                      }
                      .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("添加处理器-\(definition.type)")
                  }
                }
              }
            }
          }
          .padding(.horizontal, 18)
          .padding(.top, 8)
          .padding(.bottom, 22)
        }
      }
    }
    .frame(minWidth: 580, idealWidth: 640, minHeight: 520, idealHeight: 580)
    .background(SubStorePalette.desk)
    .accessibilityIdentifier("节点操作目录")
  }

  private func tone(for category: ProcessCategory) -> SubStoreTone {
    switch category {
    case .filter: .blue
    case .sortAndRename: .ok
    case .networkAndMerge: .attention
    case .scriptAndResponse: .violet
    }
  }
}

extension JSONEncoder {
  fileprivate static var processPretty: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }
}
