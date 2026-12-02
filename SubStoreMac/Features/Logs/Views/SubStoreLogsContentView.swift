import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 后端日志格式化与 `NSSavePanel` 导出辅助器。
enum LogsTextExporter {
  static func format(_ log: BackendLog) -> String {
    "[\(log.date.formatted(date: .numeric, time: .standard))] "
      + "[\(log.level.rawValue)] \(log.message)"
  }

  static func exportText(for logs: [BackendLog]) -> String {
    logs.map(format).joined(separator: "\n")
  }

  @MainActor
  @discardableResult
  static func saveWithPanel(logs: [BackendLog]) -> URL? {
    guard !logs.isEmpty else { return nil }
    let content = exportText(for: logs)
    let stamp = Date.now.formatted(
      .iso8601.year().month().day().timeZone(separator: .omitted)
    )
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.plainText]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "sub-store-logs-\(stamp).log"
    panel.title = "导出后端日志"
    panel.message = "将当前筛选出的 \(logs.count) 条日志导出为纯文本文件"
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    do {
      try Data(content.utf8).write(to: url, options: .atomic)
      return url
    } catch {
      return nil
    }
  }
}

/// macOS 实时后端日志工作区内容（供 `LogsView` 主分区与 `BackendLogsSheet` 弹层共享）：
/// - 支持关键词 / 正则 / 忽略大小写查询、日志级别筛选（全部 / INFO / WARN / ERROR）、自动刷新；
/// - 等宽可读排版、点击方括号标签快捷过滤、多选批量复制、一键复制全部、`NSSavePanel` 导出日志文件；
/// - 清空日志二次确认弹窗；在主窗口模式自动响应 `Cmd+R` 刷新。
struct SubStoreLogsContentView: View {
  let presentedInSheet: Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications

  @State private var store = LogsStore()
  @State private var showsClearConfirmation = false

  private var isSectionActive: Bool {
    presentedInSheet || coordinator.isActive(section: .logs)
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      if presentedInSheet {
        sheetHeaderBar
      }

      filterHeader

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      Group {
        switch store.loadState {
        case .idle, .loading:
          VStack(spacing: 10) {
            ProgressView()
            Text("正在加载后端日志…")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
          ScrollView {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: "日志加载失败",
              message: "\(message)",
              tone: .bad,
              actionTitle: "重试",
              actionSystemImage: "arrow.clockwise"
            ) {
              Task { await store.load() }
            }
            .frame(maxWidth: 480)
            .padding(32)
            .frame(maxWidth: .infinity)
          }

        case .empty:
          ScrollView {
            EmptyStateCard(
              systemImage: "list.bullet.rectangle",
              title: "没有匹配的日志",
              message: store.keyword.isEmpty
                ? "后端当前没有持久化日志记录。"
                : "请调整搜索关键词、正则规则或级别筛选条件。",
              tone: .neutral,
              actionTitle: store.keyword.isEmpty ? "刷新日志" : "清除条件",
              actionSystemImage: store.keyword.isEmpty ? "arrow.clockwise" : "xmark.circle"
            ) {
              if !store.keyword.isEmpty {
                store.keyword = ""
                store.levelFilter = .all
              }
              Task { await store.load() }
            }
            .frame(maxWidth: 480)
            .padding(32)
            .frame(maxWidth: .infinity)
          }

        case .loaded:
          logsScrollBody
        }
      }
    }
    .background(SubStorePalette.desk)
    .navigationTitle("日志")
    .navigationSubtitle(subtitleText)
    .toolbar {
      if !presentedInSheet {
        mainToolbarItems
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      selectionTray
    }
    .task(id: "\(appState.connectionContextID.uuidString)-\(isSectionActive)") {
      guard isSectionActive else { return }
      store.configure(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL
      )
      await store.load()
    }
    .task(id: "\(store.autoRefreshInterval.rawValue)-\(isSectionActive)") {
      guard isSectionActive else { return }
      await runAutoRefresh()
    }
    .onChange(of: coordinator.command) { _, command in
      guard !presentedInSheet, coordinator.isActive(section: .logs), let command else { return }
      if command.kind == .refresh {
        coordinator.consumeCommand(command.id)
        Task { await store.load() }
      }
    }
    .sheet(isPresented: $showsClearConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: "清空全部后端日志",
        subject: SubStoreConfirmSheet.Subject(
          icon: "list.bullet.rectangle",
          name: "当前后端持久化日志",
          meta: "共 \(store.total) 条日志记录"
        ),
        reason: "当前后端将清空全部持久化日志，此操作无法撤销。",
        confirmTitle: "清空日志"
      ) {
        Task {
          if await store.clear() {
            notifications.show(
              title: "后端日志已清空",
              kind: .success,
              channel: "logs.clear"
            )
          }
        }
      }
    }
    .alert(
      "操作失败",
      isPresented: Binding(
        get: { store.writeError != nil },
        set: { if !$0 { store.clearError() } }
      )
    ) {
      Button("确定") { store.clearError() }
    } message: {
      Text(store.writeError ?? "")
    }
  }

  private var subtitleText: String {
    if store.maxCount > 0 {
      return "显示 \(store.visibleLogs.count) / 共 \(store.total) 条 · 上限 \(store.maxCount)"
    }
    return "显示 \(store.visibleLogs.count) / 共 \(store.total) 条"
  }

  // MARK: - 弹窗顶栏 & 主窗口工具栏

  private var sheetHeaderBar: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text("实时后端日志")
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(verbatim: subtitleText)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer()

      Button {
        Task { await store.load() }
      } label: {
        Label("刷新", systemImage: "arrow.clockwise")
      }
      .buttonStyle(.secondary(.small))

      Button {
        exportLogs()
      } label: {
        Label("导出…", systemImage: "square.and.arrow.down")
      }
      .buttonStyle(.secondary(.small))
      .disabled(store.visibleLogs.isEmpty)

      Button("清空", role: .destructive) {
        showsClearConfirmation = true
      }
      .buttonStyle(.danger(.small))
      .disabled(store.total == 0)

      Button("完成") {
        dismiss()
      }
      .buttonStyle(.primary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  @ToolbarContentBuilder
  private var mainToolbarItems: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      if store.isSelectionMode {
        Button("完成多选") {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
      } else {
        Button {
          Task { await store.load() }
        } label: {
          Label("刷新日志", systemImage: "arrow.clockwise")
        }
        .help("重新拉取后端日志（⌘R）")

        Button {
          copyAllVisible()
        } label: {
          Label("复制全部", systemImage: "doc.on.doc")
        }
        .disabled(store.visibleLogs.isEmpty)
        .help("复制当前可见全部日志")

        Button {
          exportLogs()
        } label: {
          Label("导出日志…", systemImage: "square.and.arrow.down")
        }
        .disabled(store.visibleLogs.isEmpty)
        .help("通过保存面板导出 .log 文件")
        .accessibilityIdentifier("导出后端日志")

        Menu {
          Button("批量选择复制", systemImage: "checkmark.circle") {
            withAnimation(.snappy) {
              store.isSelectionMode = true
            }
          }
          .disabled(store.visibleLogs.isEmpty)

          Divider()

          Button("清空后端日志…", systemImage: "trash", role: .destructive) {
            showsClearConfirmation = true
          }
          .disabled(store.total == 0)
        } label: {
          Label("更多操作", systemImage: "ellipsis.circle")
        }
      }
    }
  }

  // MARK: - 搜索与多维筛选条

  private var filterHeader: some View {
    @Bindable var bindableStore = store
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        SubStoreSearchField("输入关键词或正则（回车查询）", text: $bindableStore.keyword, raised: true)
          .onSubmit {
            Task { await store.load() }
          }
          .accessibilityIdentifier("日志搜索框")

        Button {
          Task { await store.load() }
        } label: {
          Label("查询", systemImage: "magnifyingglass")
        }
        .buttonStyle(.primary(.regular))
        .accessibilityIdentifier("执行日志搜索")
      }

      HStack(spacing: 8) {
        SubStoreFilterChip("忽略大小写", selected: store.ignoresCase, desk: true) {
          store.ignoresCase.toggle()
          Task { await store.load(showsProgress: false) }
        }

        SubStoreFilterChip("正则", selected: store.usesRegex, desk: true) {
          store.usesRegex.toggle()
          Task { await store.load(showsProgress: false) }
        }

        Menu {
          ForEach(LogsStore.AutoRefreshInterval.allCases) { interval in
            Button {
              store.autoRefreshInterval = interval
            } label: {
              if store.autoRefreshInterval == interval {
                Label(interval.title, systemImage: "checkmark")
              } else {
                Text(interval.title)
              }
            }
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "clock.arrow.circlepath")
              .font(SubStoreTypography.icon(12, .semibold))
            Text(
              store.autoRefreshInterval == .off
                ? "自动刷新：关"
                : "每 \(store.autoRefreshInterval.title)"
            )
            .font(SubStoreTypography.pill)
            .monospacedDigit()
          }
          .foregroundStyle(
            store.autoRefreshInterval == .off ? SubStorePalette.ink2 : SubStorePalette.primaryInk
          )
          .padding(.horizontal, 10)
          .frame(height: 30)
          .background(
            store.autoRefreshInterval == .off ? SubStorePalette.card : SubStorePalette.primaryBg,
            in: Capsule()
          )
          .overlay {
            if store.autoRefreshInterval == .off {
              Capsule()
                .strokeBorder(SubStorePalette.lineStrong, lineWidth: SubStoreMetrics.Size.hairline)
            }
          }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityIdentifier("日志自动刷新")

        Divider()
          .frame(height: 16)

        ForEach(LogsStore.LevelFilter.allCases) { level in
          SubStoreFilterChip(
            verbatim: level.title,
            selected: store.levelFilter == level,
            desk: true
          ) {
            store.levelFilter = level
          }
        }

        Spacer(minLength: 4)
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 12)
    .background(SubStorePalette.card.opacity(0.65))
  }

  // MARK: - 等宽日志列表

  private var logsScrollBody: some View {
    ScrollView {
      if store.visibleLogs.isEmpty {
        EmptyStateCard(
          systemImage: "line.3.horizontal.decrease.circle",
          title: "当前级别下无日志",
          message: "尝试切换为「全部」级别查看所有日志记录。",
          tone: .neutral,
          actionTitle: "显示全部级别",
          actionSystemImage: "arrow.uturn.backward"
        ) {
          store.levelFilter = .all
        }
        .frame(maxWidth: 480)
        .padding(32)
        .frame(maxWidth: .infinity)
      } else {
        LazyVStack(spacing: 8) {
          ForEach(store.visibleLogs) { log in
            logCard(log)
          }
        }
        .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
        .padding(.vertical, 12)
      }
    }
  }

  private func logCard(_ log: BackendLog) -> some View {
    let isSelected = store.selectedIDs.contains(log.id)
    let tags = LogsStore.extractTags(from: log.message)

    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        if store.isSelectionMode {
          Button {
            store.toggleSelection(log)
          } label: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
              .font(SubStoreTypography.icon(17, .medium))
              .foregroundStyle(isSelected ? SubStorePalette.control : SubStorePalette.faint)
          }
          .buttonStyle(.plain)
        }

        StatusPill(
          Text(verbatim: log.level.rawValue),
          tone: tone(for: log.level),
          systemImage: log.level.systemImage
        )

        if !tags.isEmpty {
          HStack(spacing: 5) {
            ForEach(tags, id: \.self) { tag in
              Button {
                store.keyword = tag
                Task { await store.load() }
              } label: {
                KindTag(verbatim: tag)
              }
              .buttonStyle(.plain)
              .help("按标签「\(tag)」筛选")
            }
          }
        }

        Spacer(minLength: 4)

        Text(log.date.formatted(date: .numeric, time: .standard))
          .font(SubStoreTypography.pill)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)

        Button {
          copy(log)
        } label: {
          Image(systemName: "doc.on.doc")
            .font(SubStoreTypography.icon(12, .medium))
            .foregroundStyle(SubStorePalette.ink3)
        }
        .buttonStyle(.plain)
        .help("复制这条日志")
      }

      Text(verbatim: log.message)
        .font(SubStoreTypography.code)
        .foregroundStyle(SubStorePalette.ink)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(12)
    .background {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
        .fill(isSelected ? SubStorePalette.selected : SubStorePalette.card)
    }
    .overlay {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
        .strokeBorder(
          isSelected ? SubStorePalette.control : SubStorePalette.line,
          lineWidth: isSelected ? 1 : SubStoreMetrics.Size.hairline
        )
    }
    .accessibilityIdentifier("后端日志-\(log.id)")
    .contextMenu {
      Button("复制这条日志", systemImage: "doc.on.doc") {
        copy(log)
      }
      if !store.isSelectionMode {
        Button("进入多选批量复制", systemImage: "checkmark.circle") {
          store.isSelectionMode = true
          store.toggleSelection(log)
        }
      }
    }
  }

  // MARK: - 批量复制底部托盘

  @ViewBuilder
  private var selectionTray: some View {
    if store.isSelectionMode {
      FormBottomActionBar {
        Button("全选可见") {
          store.toggleSelectAllVisible()
        }
        .buttonStyle(.secondary(.regular))

        Spacer()

        Button("取消") {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .buttonStyle(.quiet(.regular))

        Button {
          copySelected()
        } label: {
          Label("复制已选 (\(store.selectedIDs.count))", systemImage: "doc.on.doc")
        }
        .buttonStyle(.primary(.regular))
        .disabled(store.selectedIDs.isEmpty)
      }
    }
  }

  // MARK: - 辅助逻辑

  private func tone(for level: BackendLogLevel) -> SubStoreTone {
    switch level {
    case .debug: .neutral
    case .info: .blue
    case .warning: .warn
    case .error: .bad
    case .unknown: .neutral
    }
  }

  private func runAutoRefresh() async {
    let seconds = store.autoRefreshInterval.rawValue
    guard seconds > 0 else { return }
    while !Task.isCancelled {
      do {
        try await Task.sleep(for: .seconds(seconds))
      } catch {
        return
      }
      guard !Task.isCancelled else { return }
      await store.load(showsProgress: false)
    }
  }

  private func copy(_ log: BackendLog) {
    ClipboardService.copy(LogsTextExporter.format(log))
    notifications.show(
      title: "已复制 1 条日志",
      kind: .success,
      channel: "logs.copy"
    )
  }

  private func copySelected() {
    let chosen = store.visibleLogs.filter { store.selectedIDs.contains($0.id) }
    guard !chosen.isEmpty else { return }
    ClipboardService.copy(LogsTextExporter.exportText(for: chosen))
    store.exitSelectionMode()
    notifications.show(
      title: "已复制 \(chosen.count) 条日志",
      kind: .success,
      channel: "logs.copy"
    )
  }

  private func copyAllVisible() {
    guard !store.visibleLogs.isEmpty else { return }
    ClipboardService.copy(LogsTextExporter.exportText(for: store.visibleLogs))
    notifications.show(
      title: "已复制 \(store.visibleLogs.count) 条日志",
      kind: .success,
      channel: "logs.copy"
    )
  }

  private func exportLogs() {
    if let url = LogsTextExporter.saveWithPanel(logs: store.visibleLogs) {
      notifications.show(
        title: "已导出日志至 \(url.lastPathComponent)",
        kind: .success,
        channel: "logs.export"
      )
    }
  }
}
