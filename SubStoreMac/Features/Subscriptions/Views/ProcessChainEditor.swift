import SwiftUI

// MARK: - 操作链可视化与 JSON 原文双模式同步契约

nonisolated enum ProcessChainJSONSync {
  enum SyncError: LocalizedError, Equatable {
    case invalidJSON
    case emptyArrayExpected

    var errorDescription: String? {
      switch self {
      case .invalidJSON:
        "JSON 格式无效或不符合处理器数组结构，请检查括号与字段类型。"
      case .emptyArrayExpected:
        "操作链 JSON 必须是由处理器对象组成的数组（如 []）。"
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

// MARK: - 14 类可视化节点处理器管线编辑器

/// 桌面级节点操作管线编辑器：
/// - 支持「可视化操作链 / JSON 原文」双模式无缝双向同步（JSON 模式直接嵌入 AppKit `SubStoreCodeEditorView`）；
/// - 支持 14 类全目录新增、启用/禁用开关、拖拽重排 + 快捷上下移、单步复制、删除确认、剪贴板导入/导出；
/// - 支持整链与单步（「预览至此步」）即时效果预览。
struct ProcessChainEditor: View {
  enum ViewMode: String, CaseIterable, Identifiable {
    case visual
    case json

    var id: Self { self }
    var title: String { self == .visual ? "可视化管线" : "JSON 原文" }
  }

  @Binding var processes: [SubscriptionProcess]
  @Binding var previewExcludedProcessIDs: Set<String>
  var allowedTypes: Set<String>?
  var context: ProcessEditorContext = .subscription
  /// 可选回调：点击单步「预览至此步」或顶部「预览当前链路」时触发，参数为要排除的处理器 ID 集合。
  var onPreviewChain: ((Set<String>) -> Void)?

  @State private var viewMode: ViewMode = .visual
  @State private var rawJSONText = "[]"
  @State private var rawJSONLanguage: SubStoreCodeLanguage = .json
  @State private var jsonSyncError: String?
  @State private var showsCatalog = false
  @State private var editingProcess: ProcessPresentation?
  @State private var editingScript: ProcessPresentation?
  @State private var helpContent: ProcessChainHelpContent?
  @State private var pendingDeletion: ProcessPresentation?
  @State private var importError: String?

  var body: some View {
    Section {
      HStack(spacing: 10) {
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

        Spacer(minLength: 8)

        if viewMode == .visual {
          Button {
            showsCatalog = true
          } label: {
            Label("添加操作", systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .accessibilityIdentifier("添加操作")
        } else {
          Button {
            applyRawJSONChanges(switchBackToVisual: false)
          } label: {
            Label("同步至管线", systemImage: "checkmark.circle")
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
            Label("预览链路", systemImage: "eye")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("预览当前操作链")
        }

        Menu {
          Button("从剪贴板导入 JSON", systemImage: "doc.on.clipboard") {
            importFromPasteboard()
          }
          Button("复制全部操作 JSON", systemImage: "doc.on.doc") {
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
        .accessibilityLabel("操作链更多功能")

        Button {
          helpContent = .overview
        } label: {
          Image(systemName: "questionmark.circle")
            .font(SubStoreTypography.icon(16, .medium))
            .foregroundStyle(SubStorePalette.ink2)
        }
        .buttonStyle(.plain)
        .help("查看节点操作链帮助")
        .accessibilityLabel("节点操作帮助")
        .accessibilityIdentifier("节点操作帮助")
      }
      .padding(.vertical, 2)

      if let jsonSyncError {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: jsonSyncError)
        }
        .formBareRow(top: 6, bottom: 6)
      }

      if viewMode == .json {
        VStack(alignment: .leading, spacing: 8) {
          SubStoreCodeEditorView(
            title: "操作链 JSON",
            text: $rawJSONText,
            language: $rawJSONLanguage,
            embedded: true,
            allowsLanguageSwitching: false,
            allowsFileImport: false,
            allowsFormatting: true,
            editorAccessibilityIdentifier: "操作链JSON编辑器"
          )
          .frame(minHeight: 320, idealHeight: 380)
          .clipShape(
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }
        .padding(.vertical, 4)
      } else if processes.isEmpty {
        EmptyStateCard(
          systemImage: "point.3.connected.trianglepath.dotted",
          title: "还没有节点操作",
          message: "从 14 类内置处理器中选择过滤、排序、重命名、去重或脚本操作，按顺序编排节点处理管线。",
          tone: .blue,
          actionTitle: "浏览 14 类操作目录",
          actionSystemImage: "plus"
        ) {
          showsCatalog = true
        }
        .formBareRow(top: 8, bottom: 4)
      } else {
        ForEach(Array(processes.enumerated()), id: \.element.id) { index, process in
          processCardRow(process, index: index)
        }
        .onMove { offsets, destination in
          processes.move(fromOffsets: offsets, toOffset: destination)
        }
      }
    } header: {
      FormCountedHeader(title: Text("节点操作链"), count: processes.count)
    } footer: {
      Text("支持拖拽调整顺序；单击步骤编辑配置，可随时切换至 JSON 原文批量编辑并双向无损同步。")
    }

    Color.clear
      .frame(height: 0)
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets())
      .sheet(isPresented: $showsCatalog) {
        ProcessCatalogSheet(allowedTypes: allowedTypes) { definition in
          let created = definition.makeProcess()
          processes.append(created)
          showsCatalog = false
          openEditor(for: created)
        }
      }
      .sheet(item: $editingProcess) { presentation in
        ProcessOperatorEditorSheet(
          process: presentation.process,
          participatesInPreview: isParticipatingInPreview(presentation.process)
        ) { updated, participatesInPreview in
          if let index = processes.firstIndex(where: { $0.id == updated.id }) {
            processes[index] = updated
          }
          setPreviewParticipation(participatesInPreview, for: updated)
        }
      }
      .sheet(item: $editingScript) { presentation in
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
          title: "删除操作",
          subject: SubStoreConfirmSheet.Subject(
            icon: definition?.systemImage ?? "puzzlepiece.extension",
            name: displayName(presentation),
            meta: ProcessSummaryFormatter.summarize(presentation.process)
          ),
          reason: "删除后无法恢复；如果只是暂时停用，可以关闭右侧开关。",
          confirmTitle: "删除操作"
        ) {
          deleteProcess(presentation.process)
        }
      }
      .alert(
        "无法导入操作链",
        isPresented: Binding(
          get: { importError != nil },
          set: { if !$0 { importError = nil } }
        )
      ) {
        Button("确定") {}
      } message: {
        Text(importError ?? "")
      }
  }

  // MARK: - 单步处理器摘要行

  private func processCardRow(_ process: SubscriptionProcess, index: Int) -> some View {
    let definition = ProcessDefinition.definition(for: process.type)
    let isDisabled = process.disabled == true
    let canPreview = ProcessPreviewContract.canPreview(process)
    let previewExcluded =
      !canPreview || (process.id.map(previewExcludedProcessIDs.contains) ?? false)
    let tone = categoryTone(for: definition?.category)
    let title = displayName(for: process, definition: definition)
    let hasCustomName =
      !(process.customName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    let summary = ProcessSummaryFormatter.summarize(process)

    return HStack(spacing: 10) {
      Text(verbatim: "\(index + 1)")
        .font(SubStoreTypography.tag)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.faint)
        .frame(width: 20, alignment: .trailing)

      Button {
        openEditor(for: process)
      } label: {
        HStack(spacing: 10) {
          SubStoreBubble(size: 28, fill: tone.tint) {
            Image(systemName: definition?.systemImage ?? "puzzlepiece.extension")
              .font(SubStoreTypography.icon(13, .medium))
              .foregroundStyle(tone.ink)
          }
          .opacity(isDisabled ? 0.45 : 1)

          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
              Text(verbatim: title)
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(isDisabled ? SubStorePalette.disabled : SubStorePalette.ink)
                .lineLimit(1)

              if hasCustomName, let nativeTitle = definition?.title {
                KindTag(verbatim: nativeTitle)
              }
            }

            Text(verbatim: summary)
              .font(SubStoreTypography.facts)
              .foregroundStyle(isDisabled ? SubStorePalette.faint : SubStorePalette.ink3)
              .lineLimit(1)
          }

          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(
        ScriptProcessContract.supports(process.type)
          ? "编辑\(definition?.title ?? process.type)"
          : "编辑处理器-\(process.type)"
      )

      if canPreview {
        Button {
          togglePreviewParticipation(for: process)
        } label: {
          Image(systemName: previewExcluded ? "eye.slash" : "eye")
            .font(SubStoreTypography.icon(13, .medium))
            .foregroundStyle(previewExcluded ? SubStorePalette.faint : SubStorePalette.control)
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(previewExcluded ? "点击恢复参与即时预览" : "点击从本次即时预览中排除")
      }

      if let onPreviewChain, canPreview {
        Button {
          let excluded = ProcessChainJSONSync.excludedIDsForStepPreview(
            processes: processes,
            throughIndex: index
          )
          onPreviewChain(excluded)
        } label: {
          Image(systemName: "play.circle")
            .font(SubStoreTypography.icon(14, .medium))
            .foregroundStyle(SubStorePalette.ink2)
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help("单步预览：运行至第 \(index + 1) 步的效果")
      }

      if processes.count > 1 {
        Button {
          moveProcess(at: index, offset: -1)
        } label: {
          Image(systemName: "arrow.up")
            .font(SubStoreTypography.icon(11, .semibold))
            .frame(width: 20, height: 22)
        }
        .buttonStyle(.plain)
        .disabled(index == 0)
        .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)
        .help("上移")

        Button {
          moveProcess(at: index, offset: 1)
        } label: {
          Image(systemName: "arrow.down")
            .font(SubStoreTypography.icon(11, .semibold))
            .frame(width: 20, height: 22)
        }
        .buttonStyle(.plain)
        .disabled(index == processes.count - 1)
        .foregroundStyle(
          index == processes.count - 1 ? SubStorePalette.disabled : SubStorePalette.ink3
        )
        .help("下移")
      }

      Button {
        duplicateProcess(process, after: index)
      } label: {
        Image(systemName: "plus.square.on.square")
          .font(SubStoreTypography.icon(12.5, .medium))
          .foregroundStyle(SubStorePalette.ink3)
          .frame(width: 24, height: 24)
      }
      .buttonStyle(.plain)
      .help("复制此操作步骤")

      Button {
        pendingDeletion = ProcessPresentation(process: process)
      } label: {
        Image(systemName: "trash")
          .font(SubStoreTypography.icon(12.5, .medium))
          .foregroundStyle(SubStorePalette.danger)
          .frame(width: 24, height: 24)
      }
      .buttonStyle(.plain)
      .help("删除此操作")
      .accessibilityIdentifier("删除处理器-\(process.type)")

      SoftSwitch(on: enabledBinding(for: process, fallbackIndex: index))
        .controlSize(.small)
        .accessibilityLabel("启用 \(title)")
        .accessibilityIdentifier("启用处理器-\(process.type)")
    }
    .padding(.vertical, 3)
    .contextMenu {
      Button("编辑配置…", systemImage: "slider.horizontal.3") {
        openEditor(for: process)
      }
      if let onPreviewChain, canPreview {
        Button("预览至此步骤 (1...\(index + 1))", systemImage: "play.circle") {
          let excluded = ProcessChainJSONSync.excludedIDsForStepPreview(
            processes: processes,
            throughIndex: index
          )
          onPreviewChain(excluded)
        }
      }
      Button("复制此步骤", systemImage: "plus.square.on.square") {
        duplicateProcess(process, after: index)
      }
      Button("复制单步 JSON", systemImage: "doc.on.doc") {
        copy(process)
      }
      Button(
        isDisabled ? "启用处理器" : "停用处理器",
        systemImage: isDisabled ? "power.circle" : "pause.circle"
      ) {
        let binding = enabledBinding(for: process, fallbackIndex: index)
        binding.wrappedValue.toggle()
      }
      if canPreview {
        Button(
          previewExcluded ? "参与即时预览" : "从即时预览中排除",
          systemImage: previewExcluded ? "eye" : "eye.slash"
        ) {
          togglePreviewParticipation(for: process)
        }
      }
      Button("查看处理器说明", systemImage: "questionmark.circle") {
        helpContent = .process(process)
      }
      Divider()
      Button("删除操作", systemImage: "trash", role: .destructive) {
        pendingDeletion = ProcessPresentation(process: process)
      }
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

  private func openEditor(for process: SubscriptionProcess) {
    if ScriptProcessContract.supports(process.type) {
      editingScript = ProcessPresentation(process: process)
    } else {
      editingProcess = ProcessPresentation(process: process)
    }
  }

  private func categoryTone(for category: ProcessCategory?) -> SubStoreTone {
    switch category {
    case .filter: .blue
    case .sortAndRename: .ok
    case .networkAndMerge: .attention
    case .scriptAndResponse: .violet
    case nil: .neutral
    }
  }

  private func enabledBinding(
    for process: SubscriptionProcess,
    fallbackIndex: Int
  ) -> Binding<Bool> {
    ProcessChainBinding.makeEnabledBinding(
      for: process,
      fallbackIndex: fallbackIndex,
      processes: $processes
    )
  }

  private func moveProcess(at index: Int, offset: Int) {
    let target = index + offset
    guard processes.indices.contains(index), processes.indices.contains(target) else { return }
    processes.swapAt(index, target)
  }

  private func duplicateProcess(_ process: SubscriptionProcess, after index: Int) {
    let existingIDs = Set(processes.compactMap(\.id))
    let cloned = ProcessChainJSONSync.duplicate(process, existingIDs: existingIDs)
    let insertIndex = min(index + 1, processes.count)
    processes.insert(cloned, at: insertIndex)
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
      importError = "剪贴板中没有文本"
      return
    }
    do {
      let parsed = try ProcessChainJSONSync.decode(value)
      var existingIDs = Set(processes.compactMap(\.id))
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
      }
      if viewMode == .json {
        rawJSONText = ProcessChainJSONSync.encode(processes)
      }
    } catch {
      importError = "剪贴板内容不是有效的 Sub-Store 操作 JSON"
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
          Text("添加节点操作")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("按 4 大分类选择处理器，追加至管线末尾后立即配置")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button("关闭") { dismiss() }
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      SubStoreSearchField("搜索 14 类处理器名称或功能", text: $searchText, desk: true)
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)

      ScrollView {
        if groups.isEmpty {
          EmptyStateCard(
            systemImage: "magnifyingglass",
            title: "没有匹配的处理器",
            message: "尝试更改搜索词或清空筛选条件。"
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
          .padding(.vertical, 12)
        }
      }
    }
    .frame(minWidth: 560, idealWidth: 620, minHeight: 500, idealHeight: 580)
    .background(SubStorePalette.desk)
    .accessibilityIdentifier("添加操作目录")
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
