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
    panel.title = L10n.tr("导出后端日志")
    panel.message = L10n.tr("将当前筛选出的 %lld 条日志导出为纯文本文件", logs.count)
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
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications

  @State private var store = LogsStore()
  @State private var showsClearConfirmation = false

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  private var isSectionActive: Bool {
    presentedInSheet || coordinator.isActive(section: .logs)
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      if presentedInSheet {
        sheetHeaderBar
      } else {
        MacPageHeaderBar(L10n.tr("日志"), subtitle: subtitleText) {
          mainHeaderActions
        }
      }

      filterHeader

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      ZStack {
        switch store.loadState {
        case .idle, .loading:
          MacCodeLinesSkeleton(
            lineCount: 14,
            cardStyle: false,
            accessibilityLabelText: L10n.tr("正在加载后端日志")
          )
          .transition(.opacity)

        case .failed(let message):
          ScrollView {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: L10n.tr("日志加载失败"),
              message: "\(message)",
              tone: .bad,
              actionTitle: L10n.tr("重试"),
              actionSystemImage: "arrow.clockwise"
            ) {
              Task { await store.load() }
            }
            .frame(maxWidth: 480)
            .padding(32)
            .frame(maxWidth: .infinity)
          }
          .transition(.opacity)

        case .empty:
          ScrollView {
            EmptyStateCard(
              systemImage: "list.bullet.rectangle",
              title: L10n.tr("没有匹配的日志"),
              message: store.keyword.isEmpty
                ? L10n.tr("后端当前没有持久化日志记录。")
                : L10n.tr("请调整搜索关键词、正则规则或级别筛选条件。"),
              tone: .neutral,
              actionTitle: store.keyword.isEmpty ? L10n.tr("刷新日志") : L10n.tr("清除条件"),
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
          .transition(.opacity)

        case .loaded:
          logsScrollBody
            .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .background(SubStorePalette.desk)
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
        title: L10n.tr("清空全部后端日志"),
        subject: SubStoreConfirmSheet.Subject(
          icon: "list.bullet.rectangle",
          name: L10n.tr("当前后端持久化日志"),
          meta: L10n.tr("共 %lld 条日志记录", store.total)
        ),
        reason: L10n.tr("当前后端将清空全部持久化日志，此操作无法撤销。"),
        confirmTitle: L10n.tr("清空日志")
      ) {
        Task {
          if await store.clear() {
            notifications.show(
              title: L10n.tr("后端日志已清空"),
              kind: .success,
              channel: "logs.clear"
            )
          }
        }
      }
    }
    .alert(
      L10n.tr("操作失败"),
      isPresented: Binding(
        get: { store.writeError != nil },
        set: { if !$0 { store.clearError() } }
      )
    ) {
      Button(L10n.tr("确定")) { store.clearError() }
    } message: {
      Text(store.writeError ?? "")
    }
  }

  private var subtitleText: String {
    if store.maxCount > 0 {
      return L10n.tr(
        "显示 %lld / 共 %lld 条 · 上限 %lld",
        store.visibleLogs.count,
        store.total,
        store.maxCount
      )
    }
    return L10n.tr("显示 %lld / 共 %lld 条", store.visibleLogs.count, store.total)
  }

  // MARK: - 弹窗顶栏 & 主窗口工具栏

  private var sheetHeaderBar: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(L10n.tr("实时后端日志"))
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
        Label(L10n.tr("刷新"), systemImage: "arrow.clockwise")
      }
      .buttonStyle(.secondary(.small))

      Button {
        exportLogs()
      } label: {
        Label(L10n.tr("导出…"), systemImage: "square.and.arrow.down")
      }
      .buttonStyle(.secondary(.small))
      .disabled(store.visibleLogs.isEmpty)

      Button(L10n.tr("清空"), role: .destructive) {
        showsClearConfirmation = true
      }
      .buttonStyle(.danger(.small))
      .disabled(store.total == 0)

      Button(L10n.tr("完成")) {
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

  @ViewBuilder
  private var mainHeaderActions: some View {
    if store.isSelectionMode {
      Button(L10n.tr("完成多选")) {
        withAnimation(.snappy) {
          store.exitSelectionMode()
        }
      }
      .buttonStyle(.secondary(.small))
    } else {
      MacHeaderActionButton(
        title: L10n.tr("刷新"),
        systemImage: "arrow.clockwise",
        isLoading: store.loadState == .loading,
        help: L10n.tr("重新拉取后端日志（⌘R）"),
        accessibilityIdentifierValue: "刷新日志"
      ) {
        Task { await store.load() }
      }

      MacHeaderActionButton(
        title: L10n.tr("复制"),
        systemImage: "doc.on.doc",
        help: L10n.tr("复制当前可见全部日志"),
        accessibilityIdentifierValue: "复制全部日志"
      ) {
        copyAllVisible()
      }
      .disabled(store.visibleLogs.isEmpty)

      MacHeaderActionButton(
        title: L10n.tr("导出"),
        systemImage: "square.and.arrow.down",
        help: L10n.tr("通过保存面板导出 .log 文件"),
        accessibilityIdentifierValue: "导出后端日志"
      ) {
        exportLogs()
      }
      .disabled(store.visibleLogs.isEmpty)

      MacHeaderActionMenu(
        title: L10n.tr("更多"),
        systemImage: "ellipsis.circle",
        style: .secondary,
        help: L10n.tr("更多日志操作"),
        accessibilityIdentifierValue: "更多日志操作"
      ) {
        Button(L10n.tr("批量选择复制"), systemImage: "checkmark.circle") {
          withAnimation(.snappy) {
            store.isSelectionMode = true
          }
        }
        .disabled(store.visibleLogs.isEmpty)

        Divider()

        Button(L10n.tr("清空后端日志…"), systemImage: "trash", role: .destructive) {
          showsClearConfirmation = true
        }
        .disabled(store.total == 0)
      }
    }
  }

  // MARK: - 搜索与多维筛选条

  private var filterHeader: some View {
    @Bindable var bindableStore = store
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        SubStoreSearchField(L10n.tr("输入关键词或正则（回车查询）"), text: $bindableStore.keyword, raised: true)
          .onSubmit {
            Task { await store.load() }
          }
          .accessibilityIdentifier("日志搜索框")

        Button {
          Task { await store.load() }
        } label: {
          Label(L10n.tr("查询"), systemImage: "magnifyingglass")
        }
        .buttonStyle(.primary(.regular))
        .accessibilityIdentifier("执行日志搜索")
      }

      HStack(spacing: 8) {
        SubStoreFilterChip(L10n.tr("忽略大小写"), selected: store.ignoresCase, desk: true) {
          store.ignoresCase.toggle()
          Task { await store.load(showsProgress: false) }
        }

        SubStoreFilterChip(L10n.tr("正则"), selected: store.usesRegex, desk: true) {
          store.usesRegex.toggle()
          Task { await store.load(showsProgress: false) }
        }

        let isAutoRefreshOn = store.autoRefreshInterval != .off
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
          HStack(spacing: 5) {
            Image(systemName: "clock.arrow.circlepath")
              .font(SubStoreTypography.icon(13, .medium))
            Text(
              isAutoRefreshOn
                ? L10n.tr("自动刷新：%@", store.autoRefreshInterval.title)
                : L10n.tr("自动刷新：关")
            )
            .font(SubStoreTypography.chip)
            .monospacedDigit()
            .lineLimit(1)
            Image(systemName: "chevron.down")
              .font(SubStoreTypography.icon(9.5, .medium))
              .opacity(0.75)
          }
          .foregroundStyle(isAutoRefreshOn ? SubStorePalette.onFill : SubStorePalette.ink2)
          .padding(.horizontal, 12)
          .frame(minHeight: 32)
          .background {
            if isAutoRefreshOn {
              Capsule().fill(SubStorePalette.inkFill)
            } else if isPureLiquidGlass {
              Color.clear.subStoreThemedSurface(
                in: Capsule(),
                solidFill: SubStorePalette.solidCard,
                isMainSheet: false,
                allowsNativeGlass: true,
                interactive: true
              )
            } else {
              Capsule()
                .fill(SubStorePalette.card)
                .overlay {
                  Capsule()
                    .strokeBorder(
                      SubStorePalette.lineStrong,
                      lineWidth: SubStoreMetrics.Size.hairline
                    )
                }
                .shadow(color: SubStorePalette.raiseContactShadow, radius: 1, y: 1)
            }
          }
          .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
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
    .background(SubStorePalette.desk)
  }

  // MARK: - 等宽日志列表

  private var logsScrollBody: some View {
    ScrollView {
      if store.visibleLogs.isEmpty {
        EmptyStateCard(
          systemImage: "line.3.horizontal.decrease.circle",
          title: L10n.tr("当前级别下无日志"),
          message: L10n.tr("尝试切换为「全部」级别查看所有日志记录。"),
          tone: .neutral,
          actionTitle: L10n.tr("显示全部级别"),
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
              .help(L10n.tr("按标签「%@」筛选", tag))
            }
          }
        }

        Spacer(minLength: 4)

        Text(
          log.date.formatted(
            Date.FormatStyle(date: .numeric, time: .standard)
              .locale(AppLocalization.currentLocale)
          )
        )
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
        .help(L10n.tr("复制这条日志"))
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
      let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
      if isPureLiquidGlass {
        ZStack {
          Color.clear.subStoreThemedSurface(
            in: shape,
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true
          )
          if isSelected {
            shape.fill(SubStorePalette.controlTint)
          }
        }
      } else {
        shape.fill(isSelected ? SubStorePalette.selected : SubStorePalette.card)
      }
    }
    .overlay {
      if isSelected || !isPureLiquidGlass {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          .strokeBorder(
            isSelected ? SubStorePalette.control : SubStorePalette.line,
            lineWidth: isSelected ? 1 : SubStoreMetrics.Size.hairline
          )
      }
    }
    .accessibilityIdentifier("后端日志-\(log.id)")
    .contextMenu {
      Button(L10n.tr("复制这条日志"), systemImage: "doc.on.doc") {
        copy(log)
      }
      if !store.isSelectionMode {
        Button(L10n.tr("进入多选批量复制"), systemImage: "checkmark.circle") {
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
        Button(L10n.tr("全选可见")) {
          store.toggleSelectAllVisible()
        }
        .buttonStyle(.secondary(.regular))

        Spacer()

        Button(L10n.tr("取消")) {
          withAnimation(.snappy) {
            store.exitSelectionMode()
          }
        }
        .buttonStyle(.quiet(.regular))

        Button {
          copySelected()
        } label: {
          Label(L10n.tr("复制已选 (%lld)", store.selectedIDs.count), systemImage: "doc.on.doc")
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
      title: L10n.tr("已复制 1 条日志"),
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
      title: L10n.tr("已复制 %lld 条日志", chosen.count),
      kind: .success,
      channel: "logs.copy"
    )
  }

  private func copyAllVisible() {
    guard !store.visibleLogs.isEmpty else { return }
    ClipboardService.copy(LogsTextExporter.exportText(for: store.visibleLogs))
    notifications.show(
      title: L10n.tr("已复制 %lld 条日志", store.visibleLogs.count),
      kind: .success,
      channel: "logs.copy"
    )
  }

  private func exportLogs() {
    if let url = LogsTextExporter.saveWithPanel(logs: store.visibleLogs) {
      notifications.show(
        title: L10n.tr("已导出日志至 %@", url.lastPathComponent),
        kind: .success,
        channel: "logs.export"
      )
    }
  }
}
