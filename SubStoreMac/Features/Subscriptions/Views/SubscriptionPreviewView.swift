import SwiftUI

/// 协议分布统计项（用于桌面宽屏节点对比工作台顶部协议分布条）。
struct PreviewProtocolStat: Identifiable, Equatable, Sendable {
  let protocolName: String
  let count: Int

  var id: String { protocolName }
}

/// 桌面 `Table` 行数据模型（供保留节点与已过滤节点复用，并支持单元测试校验）。
struct PreviewNodeTableRow: Identifiable, Equatable, Sendable {
  let id: String
  let order: Int
  let mode: SubscriptionPreviewView.Mode
  let displayName: String
  let originalName: String?
  let protocolType: String
  let endpoint: String
  let capabilities: [String]
  let rawNode: JSONValue

  var isRenamed: Bool {
    guard let originalName else { return false }
    return originalName != displayName
  }

  static func capabilities(for node: JSONValue) -> [String] {
    var badges: [String] = []
    if PreviewNodeComparison.flag(["udp"], in: node) { badges.append("UDP") }
    if PreviewNodeComparison.flag(["tfo", "fast-open"], in: node) { badges.append("TFO") }
    if PreviewNodeComparison.flag(["skip-cert-verify"], in: node) { badges.append("SCERT") }
    if PreviewNodeComparison.flag(["aead"], in: node) { badges.append("AEAD") }
    return badges
  }

  static func protocolDistribution(from nodes: [JSONValue]) -> [PreviewProtocolStat] {
    var counts: [String: Int] = [:]
    for node in nodes {
      let proto = PreviewNodeComparison.type(of: node).uppercased()
      counts[proto, default: 0] += 1
    }
    return
      counts
      .map { PreviewProtocolStat(protocolName: $0.key, count: $0.value) }
      .sorted { lhs, rhs in
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        return lhs.protocolName.localizedStandardCompare(rhs.protocolName) == .orderedAscending
      }
  }

  static func retainedRows(
    from comparison: PreviewNodeComparison,
    searchText: String
  ) -> [PreviewNodeTableRow] {
    let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    return comparison.pairs.compactMap { pair in
      let processedName = PreviewNodeComparison.name(of: pair.processed)
      let originalName = pair.original.map(PreviewNodeComparison.name(of:))
      let proto = PreviewNodeComparison.type(of: pair.processed).uppercased()
      let endpoint = PreviewNodeComparison.endpoint(of: pair.processed)

      if !keyword.isEmpty {
        let matchesProcessed =
          processedName.localizedCaseInsensitiveContains(keyword)
          || proto.localizedCaseInsensitiveContains(keyword)
          || endpoint.localizedCaseInsensitiveContains(keyword)
        let matchesOriginal =
          originalName?.localizedCaseInsensitiveContains(keyword) ?? false
        guard matchesProcessed || matchesOriginal else { return nil }
      }

      return PreviewNodeTableRow(
        id: pair.id,
        order: pair.index + 1,
        mode: .processed,
        displayName: processedName,
        originalName: originalName,
        protocolType: proto,
        endpoint: endpoint,
        capabilities: capabilities(for: pair.processed),
        rawNode: pair.processed
      )
    }
  }

  static func filteredRows(
    from comparison: PreviewNodeComparison,
    searchText: String
  ) -> [PreviewNodeTableRow] {
    let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    return comparison.filteredOriginal.compactMap { entry in
      let name = PreviewNodeComparison.name(of: entry.value)
      let proto = PreviewNodeComparison.type(of: entry.value).uppercased()
      let endpoint = PreviewNodeComparison.endpoint(of: entry.value)

      if !keyword.isEmpty {
        let matched =
          name.localizedCaseInsensitiveContains(keyword)
          || proto.localizedCaseInsensitiveContains(keyword)
          || endpoint.localizedCaseInsensitiveContains(keyword)
        guard matched else { return nil }
      }

      return PreviewNodeTableRow(
        id: entry.id,
        order: entry.index + 1,
        mode: .original,
        displayName: name,
        originalName: name,
        protocolType: proto,
        endpoint: endpoint,
        capabilities: capabilities(for: entry.value),
        rawNode: entry.value
      )
    }
  }
}

/// 桌面宽屏节点对比工作台：
/// - 顶部汇总保留节点数、已过滤节点数、协议分布微标、搜索框与保留/已过滤分段切换；
/// - 主区采用 macOS 原生 `Table` 展示高密度节点信息（序号、处理后名称、原名对照、协议、服务器端口、能力标签、快捷操作）；
/// - 支持单击选中 + 双击或点击详情打开 `NodeInfoPanelSheet`（GeoIP / 分享链接 / 语法高亮 JSON），并支持 `PreviewNodeNamesSheet` 节点名与 AI 提示词对照。
struct SubscriptionPreviewView: View {
  enum Mode: String, CaseIterable, Identifiable, Sendable {
    case processed
    case original
    case compare

    var id: Self { self }

    var title: String {
      switch self {
      case .processed: L10n.tr("处理后")
      case .original: L10n.tr("处理前")
      case .compare: L10n.tr("对比")
      }
    }
  }

  enum Segment: String, CaseIterable, Identifiable, Sendable {
    case retained
    case filtered

    var id: Self { self }
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications

  let title: String
  let store: SubscriptionsStore
  let onRefresh: (@MainActor () async throws -> SubscriptionPreviewResult)?

  @State private var result: SubscriptionPreviewResult
  @State private var segment = Segment.retained
  @State private var searchText = ""
  @State private var showsOriginalNameDiff = true
  @State private var selectedRowID: PreviewNodeTableRow.ID?
  @State private var inspectedNode: NodePresentation?
  @State private var showsNamesSheet = false
  @State private var namesMode = Mode.processed
  @State private var isRefreshing = false
  @State private var refreshError: String?

  init(
    title: String = L10n.tr("即时预览"),
    result: SubscriptionPreviewResult,
    store: SubscriptionsStore,
    onRefresh: (@MainActor () async throws -> SubscriptionPreviewResult)? = nil
  ) {
    self.title = title
    _result = State(initialValue: result)
    self.store = store
    self.onRefresh = onRefresh
  }

  private var comparison: PreviewNodeComparison {
    PreviewNodeComparison(result: result)
  }

  private var retainedRows: [PreviewNodeTableRow] {
    PreviewNodeTableRow.retainedRows(from: comparison, searchText: searchText)
  }

  private var filteredRows: [PreviewNodeTableRow] {
    PreviewNodeTableRow.filteredRows(from: comparison, searchText: searchText)
  }

  private var activeRows: [PreviewNodeTableRow] {
    segment == .retained ? retainedRows : filteredRows
  }

  private var protocolStats: [PreviewProtocolStat] {
    let sourceNodes =
      segment == .retained
      ? comparison.pairs.map(\.processed)
      : comparison.filteredOriginal.map(\.value)
    return PreviewNodeTableRow.protocolDistribution(from: sourceNodes)
  }

  private var selectedRow: PreviewNodeTableRow? {
    guard let selectedRowID else { return nil }
    return activeRows.first { $0.id == selectedRowID }
  }

  var body: some View {
    VStack(spacing: 0) {
      topHeaderBar

      Divider()
        .overlay(SubStorePalette.line)

      summaryAndFilterBar

      Divider()
        .overlay(SubStorePalette.line)

      tableWorkspace

      Divider()
        .overlay(SubStorePalette.line)

      bottomStatusBar
    }
    .frame(minWidth: 960, idealWidth: 1060, minHeight: 640, idealHeight: 700)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidApp)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 48)
    }
    .sheet(item: $inspectedNode) { node in
      NodeInfoPanelSheet(
        node: node.value,
        title: PreviewNodeComparison.name(of: node.value),
        store: store
      )
      .environment(notifications)
    }
    .sheet(isPresented: $showsNamesSheet) {
      PreviewNodeNamesSheet(mode: namesMode, nodes: nodes(for: namesMode))
        .environment(notifications)
    }
    .alert(
      L10n.tr("刷新预览失败"),
      isPresented: Binding(
        get: { refreshError != nil },
        set: { if !$0 { refreshError = nil } }
      )
    ) {
      Button(L10n.tr("好"), role: .cancel) {}
    } message: {
      Text(refreshError ?? "")
    }
    .onChange(of: segment) { _, _ in
      selectedRowID = nil
    }
  }

  // MARK: - 顶部标题与操作条

  private var topHeaderBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(systemImage: "tablecells", tone: .blue, size: .small)

      VStack(alignment: .leading, spacing: 1) {
        Text(L10n.tr("%@ · 节点对比工作台", title))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(
          L10n.tr(
            "原始 %lld 个 · 保留 %lld 个 · 已过滤 %lld 个",
            comparison.originalCount,
            comparison.processedCount,
            comparison.filteredOriginal.count
          )
        )
        .font(SubStoreTypography.facts)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 8)

      Menu {
        Button(L10n.tr("查看处理后节点名 / AI 提示词"), systemImage: "sparkles") {
          namesMode = .processed
          showsNamesSheet = true
        }
        .disabled(nodes(for: .processed).isEmpty)

        Button(L10n.tr("查看处理前原始节点名"), systemImage: "text.alignleft") {
          namesMode = .original
          showsNamesSheet = true
        }
        .disabled(nodes(for: .original).isEmpty)
      } label: {
        Label(L10n.tr("原始节点名对照"), systemImage: "list.bullet.rectangle")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()

      if onRefresh != nil {
        Button {
          Task { await refresh() }
        } label: {
          if isRefreshing {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("重新拉取"), systemImage: "arrow.clockwise")
          }
        }
        .buttonStyle(.quiet(.small))
        .disabled(isRefreshing)
      }

      Button(L10n.tr("完成")) {
        dismiss()
      }
      .buttonStyle(.secondary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 汇总统计、协议分布与搜索条

  private var summaryAndFilterBar: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        SubStoreSegmented(
          selection: $segment,
          options: Segment.allCases,
          small: true
        ) { item in
          switch item {
          case .retained:
            Text(L10n.tr("保留节点 (%lld)", comparison.pairs.count))
          case .filtered:
            Text(L10n.tr("已过滤 (%lld)", comparison.filteredOriginal.count))
          }
        }
        .frame(width: 280)
        .accessibilityIdentifier("预览展示模式")

        SubStoreSearchField(L10n.tr("搜索处理后名称、原名、服务器或协议"), text: $searchText, desk: true)
          .frame(maxWidth: 340)
          .accessibilityIdentifier("预览节点搜索")

        if segment == .retained {
          SubStoreFilterChip(
            L10n.tr("突出原名变更"),
            systemImage: showsOriginalNameDiff ? "checkmark.circle.fill" : "circle",
            selected: showsOriginalNameDiff,
            desk: true
          ) {
            showsOriginalNameDiff.toggle()
          }
          .accessibilityIdentifier("对比原名开关")
        }

        Spacer(minLength: 0)

        StatusPill(
          L10n.tr("保留 %@", comparison.remainSummary),
          tone: .ok
        )
        StatusPill(
          L10n.tr("过滤 %@", comparison.filteredSummary),
          tone: comparison.filteredOriginal.isEmpty ? .neutral : .warn
        )
      }

      if !protocolStats.isEmpty {
        ScrollView(.horizontal) {
          HStack(spacing: 6) {
            Text(L10n.tr("协议分布"))
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)

            ForEach(protocolStats.prefix(10)) { stat in
              Button {
                searchText =
                  searchText.caseInsensitiveCompare(stat.protocolName) == .orderedSame
                  ? ""
                  : stat.protocolName
              } label: {
                HStack(spacing: 4) {
                  Text(verbatim: stat.protocolName)
                    .font(SubStoreTypography.tag)
                    .foregroundStyle(SubStorePalette.ink2)
                  Text(verbatim: "\(stat.count)")
                    .font(SubStoreTypography.tag)
                    .monospacedDigit()
                    .foregroundStyle(SubStorePalette.primaryInk)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                  SubStorePalette.subtle,
                  in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
                )
              }
              .buttonStyle(.plain)
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
    .background(SubStorePalette.desk)
  }

  // MARK: - macOS 原生 Table 节点工作区

  @ViewBuilder
  private var tableWorkspace: some View {
    if activeRows.isEmpty {
      VStack {
        Spacer()
        EmptyStateCard(
          systemImage: searchText.isEmpty
            ? (segment == .retained ? "rectangle.stack.badge.minus" : "checkmark.circle")
            : "magnifyingglass",
          title: searchText.isEmpty
            ? (segment == .retained ? L10n.tr("没有保留节点") : L10n.tr("没有被过滤的节点"))
            : L10n.tr("没有匹配的节点"),
          message: searchText.isEmpty
            ? (segment == .retained ? L10n.tr("当前操作链处理后没有保留任何节点。") : L10n.tr("所有原始节点均已保留。"))
            : L10n.tr("尝试更改搜索关键词或清除搜索条件。"),
          tone: searchText.isEmpty && segment == .filtered ? .ok : .neutral,
          actionTitle: searchText.isEmpty ? nil : L10n.tr("清除搜索"),
          action: searchText.isEmpty ? nil : { searchText = "" }
        )
        .frame(maxWidth: 420)
        Spacer()
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(SubStorePalette.app)
    } else {
      Table(activeRows, selection: $selectedRowID) {
        TableColumn("#") { row in
          Text(verbatim: "\(row.order)")
            .font(SubStoreTypography.code)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
        }
        .width(min: 38, ideal: 44, max: 56)

        TableColumn(segment == .retained ? L10n.tr("处理后名称") : L10n.tr("已过滤节点名")) { row in
          HStack(spacing: 6) {
            Text(verbatim: row.displayName)
              .font(SubStoreTypography.facts.weight(.medium))
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)
            if showsOriginalNameDiff && segment == .retained && row.isRenamed {
              StatusPill(L10n.tr("已改名"), tone: .blue)
            }
          }
        }
        .width(min: 200, ideal: 260)

        TableColumn(L10n.tr("原名对照")) { row in
          if let original = row.originalName {
            if showsOriginalNameDiff && segment == .retained && row.isRenamed {
              Text(verbatim: original)
                .font(SubStoreTypography.facts)
                .strikethrough(true, color: SubStorePalette.faint)
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
            } else {
              Text(verbatim: original)
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(1)
            }
          } else {
            Text("—")
              .foregroundStyle(SubStorePalette.faint)
          }
        }
        .width(min: 160, ideal: 210)

        TableColumn(L10n.tr("协议")) { row in
          KindTag(verbatim: row.protocolType)
        }
        .width(min: 76, ideal: 96, max: 120)

        TableColumn(L10n.tr("服务器与端口")) { row in
          Text(verbatim: row.endpoint.isEmpty ? "—" : row.endpoint)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink2)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
        }
        .width(min: 160, ideal: 210)

        TableColumn(L10n.tr("特性")) { row in
          if row.capabilities.isEmpty {
            Text("—")
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.faint)
          } else {
            HStack(spacing: 4) {
              ForEach(row.capabilities, id: \.self) { badge in
                KindTag(verbatim: badge)
              }
            }
          }
        }
        .width(min: 92, ideal: 130, max: 180)

        TableColumn(L10n.tr("操作")) { row in
          Button {
            inspect(row)
          } label: {
            Label(L10n.tr("详情 / GeoIP"), systemImage: "info.circle")
          }
          .buttonStyle(.quiet(.small))
        }
        .width(min: 96, ideal: 108, max: 120)
      }
      .contextMenu(forSelectionType: PreviewNodeTableRow.ID.self) { ids in
        if let id = ids.first, let row = activeRows.first(where: { $0.id == id }) {
          Button(L10n.tr("查看节点详情与 GeoIP…"), systemImage: "info.circle") {
            inspect(row)
          }
          Button(L10n.tr("复制节点名称"), systemImage: "doc.on.doc") {
            ClipboardService.copy(row.displayName)
            notifications.show(title: L10n.tr("节点名称已复制"), kind: .success, channel: "preview.copy")
          }
          Button(L10n.tr("复制原始 JSON"), systemImage: "curlybraces") {
            ClipboardService.copy(NodeInfoPanelContract.formatted(row.rawNode, pretty: true))
            notifications.show(
              title: L10n.tr("节点 JSON 已复制"), kind: .success, channel: "preview.copy")
          }
        }
      } primaryAction: { ids in
        if let id = ids.first, let row = activeRows.first(where: { $0.id == id }) {
          inspect(row)
        }
      }
    }
  }

  // MARK: - 底部状态栏

  private var bottomStatusBar: some View {
    HStack(spacing: 12) {
      Text(L10n.tr("当前显示 %lld 条节点 · 双击任意行可查看 GeoIP 与原始 JSON", activeRows.count))
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)
        .monospacedDigit()

      Spacer()

      if let selectedRow {
        Button {
          inspect(selectedRow)
        } label: {
          Label(L10n.tr("查看「%@」详情", selectedRow.displayName), systemImage: "globe")
        }
        .buttonStyle(.primary(.small))
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 9)
    .background(SubStorePalette.card)
  }

  // MARK: - 辅助逻辑

  private func inspect(_ row: PreviewNodeTableRow) {
    inspectedNode = NodePresentation(index: row.order - 1, mode: row.mode, value: row.rawNode)
  }

  private func nodes(for mode: Mode) -> [JSONValue] {
    let value = mode == .original ? result.original : result.processed
    if case .array(let values) = value { return values }
    return []
  }

  private func refresh() async {
    guard let onRefresh else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    do {
      result = try await onRefresh()
      notifications.show(title: L10n.tr("节点预览已刷新"), kind: .success, channel: "preview.refresh")
    } catch is CancellationError {
      return
    } catch {
      refreshError = error.localizedDescription
    }
  }
}

private struct NodePresentation: Identifiable {
  let index: Int
  let mode: SubscriptionPreviewView.Mode
  let value: JSONValue
  var id: String { "\(mode.rawValue)-\(index)" }
}
