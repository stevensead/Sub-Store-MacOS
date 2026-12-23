import SwiftUI

/// 单步内联处理器卡片（Desktop 发丝卡片风格）：
/// - 顶栏集成步骤序号、分类图标、可直改 `customName` 标题、单步「表单 / JSON」模式微切换、
///   快捷动作组（参与预览、单步预览至此步、上下移、复制、帮助 Popover、删除、`SoftSwitch` 启用开关、折叠按钮）；
/// - 正文默认展开平铺，直接承载 `InlineOperatorFormView`、`InlineScriptProcessFormView` 或单步高亮 JSON 编辑器，
///   所有改动实时同步至 `$process`，严格保留未知扩展字段零丢失。
struct InlineProcessCard: View {
  enum StepEditorMode: String, CaseIterable, Identifiable {
    case form
    case json

    var id: Self { self }
    var title: String { self == .form ? L10n.tr("表单") : "JSON" }
  }

  @Binding var process: SubscriptionProcess
  let index: Int
  let totalCount: Int
  let context: ProcessEditorContext
  let isCollapsed: Bool
  let isDropTarget: Bool
  let participatesInPreview: Bool
  let canPreview: Bool
  let hasPreviewAction: Bool
  let onToggleCollapse: () -> Void
  let onTogglePreviewParticipation: () -> Void
  let onPreviewThroughStep: () -> Void
  let onMoveUp: () -> Void
  let onMoveDown: () -> Void
  let onDuplicate: () -> Void
  let onCopyJSON: () -> Void
  let onRequestDelete: () -> Void
  let onOpenExpandedScriptEditor: (() -> Void)?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var stepMode: StepEditorMode
  @State private var stepJSONText: String
  @State private var stepJSONLanguage: SubStoreCodeLanguage = .json
  @State private var stepJSONError: String?
  @State private var lastWrittenArgsFromJSON: JSONValue?
  @State private var showsHelpPopover = false
  @State private var isHovered = false

  init(
    process: Binding<SubscriptionProcess>,
    index: Int,
    totalCount: Int,
    context: ProcessEditorContext,
    isCollapsed: Bool,
    isDropTarget: Bool,
    participatesInPreview: Bool,
    canPreview: Bool,
    hasPreviewAction: Bool,
    onToggleCollapse: @escaping () -> Void,
    onTogglePreviewParticipation: @escaping () -> Void,
    onPreviewThroughStep: @escaping () -> Void,
    onMoveUp: @escaping () -> Void,
    onMoveDown: @escaping () -> Void,
    onDuplicate: @escaping () -> Void,
    onCopyJSON: @escaping () -> Void,
    onRequestDelete: @escaping () -> Void,
    onOpenExpandedScriptEditor: (() -> Void)? = nil
  ) {
    _process = process
    self.index = index
    self.totalCount = totalCount
    self.context = context
    self.isCollapsed = isCollapsed
    self.isDropTarget = isDropTarget
    self.participatesInPreview = participatesInPreview
    self.canPreview = canPreview
    self.hasPreviewAction = hasPreviewAction
    self.onToggleCollapse = onToggleCollapse
    self.onTogglePreviewParticipation = onTogglePreviewParticipation
    self.onPreviewThroughStep = onPreviewThroughStep
    self.onMoveUp = onMoveUp
    self.onMoveDown = onMoveDown
    self.onDuplicate = onDuplicate
    self.onCopyJSON = onCopyJSON
    self.onRequestDelete = onRequestDelete
    self.onOpenExpandedScriptEditor = onOpenExpandedScriptEditor

    let current = process.wrappedValue
    let supportsForm =
      ScriptProcessContract.supports(current.type)
      || OperatorArgumentsContract.supportsVisualForm(current.type)
    _stepMode = State(initialValue: supportsForm ? .form : .json)
    _stepJSONText = State(initialValue: InlineProcessJSONContract.encodeArguments(of: current))
    _lastWrittenArgsFromJSON = State(initialValue: current.args)
  }

  private var definition: ProcessDefinition? {
    ProcessDefinition.definition(for: process.type)
  }

  private var isScriptProcess: Bool {
    ScriptProcessContract.supports(process.type)
  }

  private var supportsInlineForm: Bool {
    isScriptProcess || OperatorArgumentsContract.supportsVisualForm(process.type)
  }

  private var isDisabled: Bool {
    process.disabled == true
  }

  private var categoryTone: SubStoreTone {
    switch definition?.category {
    case .filter: .blue
    case .sortAndRename: .ok
    case .networkAndMerge: .attention
    case .scriptAndResponse: .violet
    case nil: .neutral
    }
  }

  private var nativeTitle: String {
    definition?.title ?? process.type
  }

  private var hasCustomName: Bool {
    !(process.customName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
  }

  private var customNameBinding: Binding<String> {
    Binding(
      get: { process.customName ?? "" },
      set: { newValue in
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        process.customName = trimmed.isEmpty ? nil : newValue
      }
    )
  }

  private var enabledBinding: Binding<Bool> {
    Binding(
      get: { process.disabled != true },
      set: { process.disabled = !$0 }
    )
  }

  var body: some View {
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.resourceCard,
      style: .continuous
    )

    VStack(alignment: .leading, spacing: 0) {
      headerBar

      if isCollapsed {
        Divider().overlay(SubStorePalette.lineSubtle)
        collapsedSummaryBar
      } else {
        Divider().overlay(SubStorePalette.lineSubtle)
        expandedContentBody
          .opacity(isDisabled ? 0.62 : 1)
      }
    }
    .background {
      shape.fill(SubStorePalette.card)
        .shadow(
          color: isHovered
            ? SubStorePalette.raiseCardHoverShadow : SubStorePalette.raiseContactShadow,
          radius: isHovered ? 3 : 1,
          y: 1
        )
        .overlay {
          shape.strokeBorder(
            isDropTarget
              ? SubStorePalette.control
              : (isHovered ? SubStorePalette.lineStrong : SubStorePalette.raiseCardRing),
            lineWidth: isDropTarget ? 1.5 : SubStoreMetrics.Size.hairline
          )
        }
    }
    .onHover { hovering in
      isHovered = hovering
    }
    .onChange(of: process.args) { _, newArgs in
      guard stepMode == .json, newArgs != lastWrittenArgsFromJSON else { return }
      lastWrittenArgsFromJSON = newArgs
      stepJSONText = InlineProcessJSONContract.encodeArguments(of: process)
      stepJSONError = nil
    }
    .contextMenu {
      Button(
        isCollapsed ? L10n.tr("展开此步骤") : L10n.tr("收起此步骤"),
        systemImage: isCollapsed ? "chevron.down" : "chevron.up"
      ) {
        onToggleCollapse()
      }
      if hasPreviewAction, canPreview {
        Button(L10n.tr("预览至此步骤 (1...%lld)", index + 1), systemImage: "play.circle") {
          onPreviewThroughStep()
        }
      }
      Button(L10n.tr("复制此步骤"), systemImage: "plus.square.on.square") {
        onDuplicate()
      }
      Button(L10n.tr("复制单步 JSON"), systemImage: "doc.on.doc") {
        onCopyJSON()
      }
      Button(
        isDisabled ? L10n.tr("启用处理器") : L10n.tr("停用处理器"),
        systemImage: isDisabled ? "power.circle" : "pause.circle"
      ) {
        enabledBinding.wrappedValue.toggle()
      }
      if canPreview {
        Button(
          participatesInPreview ? L10n.tr("从即时预览中排除") : L10n.tr("参与即时预览"),
          systemImage: participatesInPreview ? "eye.slash" : "eye"
        ) {
          onTogglePreviewParticipation()
        }
      }
      Divider()
      Button(L10n.tr("删除操作"), systemImage: "trash", role: .destructive) {
        onRequestDelete()
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("内联处理器卡片-\(process.type)-\(index)")
  }

  // MARK: - 卡片顶栏

  private var headerBar: some View {
    HStack(spacing: 8) {
      Image(systemName: "line.3.horizontal")
        .font(SubStoreTypography.icon(11, .medium))
        .foregroundStyle(SubStorePalette.faint)
        .help(L10n.tr("拖拽调整处理器顺序"))

      Text(verbatim: "#\(index + 1)")
        .font(SubStoreTypography.tag.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
          SubStorePalette.subtle,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
        )

      SubStoreBubble(size: 28, fill: categoryTone.tint) {
        Image(systemName: definition?.systemImage ?? "puzzlepiece.extension")
          .font(SubStoreTypography.icon(13, .medium))
          .foregroundStyle(categoryTone.ink)
      }
      .opacity(isDisabled ? 0.45 : 1)

      HStack(spacing: 6) {
        TextField(
          "",
          text: customNameBinding,
          prompt: Text(verbatim: nativeTitle)
            .foregroundStyle(isDisabled ? SubStorePalette.disabled : SubStorePalette.ink)
        )
        .textFieldStyle(.plain)
        .font(SubStoreTypography.rowTitle)
        .foregroundStyle(isDisabled ? SubStorePalette.disabled : SubStorePalette.ink)
        .frame(minWidth: 90, idealWidth: 160, maxWidth: 220)
        .help(L10n.tr("点击直接修改此步骤自定义名称（留空显示默认处理器名称）"))
        .accessibilityIdentifier("处理器自定义名称-\(process.type)")

        if hasCustomName {
          KindTag(verbatim: nativeTitle)
        }

        if isDisabled {
          StatusPill(L10n.tr("已停用"), tone: .neutral)
        }
      }

      Spacer(minLength: 8)

      if supportsInlineForm {
        SubStoreSegmented(
          selection: Binding(
            get: { stepMode },
            set: { switchStepMode(to: $0) }
          ),
          options: StepEditorMode.allCases,
          small: true
        ) { mode in
          Text(verbatim: mode.title)
        }
        .frame(width: 112)
        .accessibilityIdentifier("单步模式切换-\(process.type)")
      } else {
        KindTag("JSON")
      }

      actionToolbar
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
  }

  private var actionToolbar: some View {
    HStack(spacing: 4) {
      if canPreview {
        iconActionButton(
          systemImage: participatesInPreview ? "eye" : "eye.slash",
          tint: participatesInPreview ? SubStorePalette.control : SubStorePalette.faint,
          help: participatesInPreview ? L10n.tr("当前参与即时预览，点击排除") : L10n.tr("已从即时预览排除，点击恢复"),
          accessibilityLabel: participatesInPreview ? L10n.tr("排除即时预览") : L10n.tr("参与即时预览"),
          accessibilityIdentifier: participatesInPreview ? "排除即时预览" : "参与即时预览",
          action: onTogglePreviewParticipation
        )
      } else {
        Image(systemName: "eye.slash")
          .font(SubStoreTypography.icon(12.5, .medium))
          .foregroundStyle(SubStorePalette.disabled)
          .frame(width: 24, height: 24)
          .help(L10n.tr("此处理器仅在下载响应阶段生效，不参与即时预览"))
      }

      if hasPreviewAction, canPreview {
        iconActionButton(
          systemImage: "play.circle",
          tint: SubStorePalette.ink2,
          help: L10n.tr("单步预览：运行至第 %lld 步的效果", index + 1),
          accessibilityLabel: L10n.tr("预览至此步骤"),
          accessibilityIdentifier: "预览至此步骤",
          action: onPreviewThroughStep
        )
      }

      if totalCount > 1 {
        iconActionButton(
          systemImage: "arrow.up",
          tint: index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3,
          help: L10n.tr("上移"),
          accessibilityLabel: L10n.tr("上移此步骤"),
          accessibilityIdentifier: "上移此步骤",
          disabled: index == 0,
          action: onMoveUp
        )

        iconActionButton(
          systemImage: "arrow.down",
          tint: index == totalCount - 1 ? SubStorePalette.disabled : SubStorePalette.ink3,
          help: L10n.tr("下移"),
          accessibilityLabel: L10n.tr("下移此步骤"),
          accessibilityIdentifier: "下移此步骤",
          disabled: index == totalCount - 1,
          action: onMoveDown
        )
      }

      iconActionButton(
        systemImage: "plus.square.on.square",
        tint: SubStorePalette.ink3,
        help: L10n.tr("复制此操作步骤"),
        accessibilityLabel: L10n.tr("复制此步骤"),
        accessibilityIdentifier: "复制此步骤",
        action: onDuplicate
      )

      Button {
        showsHelpPopover.toggle()
      } label: {
        Image(systemName: "questionmark.circle")
          .font(SubStoreTypography.icon(13, .medium))
          .foregroundStyle(SubStorePalette.ink3)
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(L10n.tr("查看此处理器说明"))
      .accessibilityLabel(L10n.tr("处理器说明"))
      .popover(isPresented: $showsHelpPopover, arrowEdge: .bottom) {
        helpPopoverContent
      }

      iconActionButton(
        systemImage: "trash",
        tint: SubStorePalette.danger,
        help: L10n.tr("删除此操作"),
        accessibilityLabel: L10n.tr("删除此操作"),
        accessibilityIdentifier: "删除处理器-\(process.type)",
        action: onRequestDelete
      )

      SoftSwitch(on: enabledBinding)
        .controlSize(.small)
        .padding(.leading, 2)
        .accessibilityLabel(L10n.tr("启用 %@", nativeTitle))
        .accessibilityIdentifier("启用处理器-\(process.type)")

      Button {
        onToggleCollapse()
      } label: {
        Image(systemName: "chevron.down")
          .font(SubStoreTypography.icon(11.5, .semibold))
          .foregroundStyle(SubStorePalette.ink3)
          .rotationEffect(.degrees(isCollapsed ? -90 : 0))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isCollapsed)
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(isCollapsed ? L10n.tr("展开此步骤配置") : L10n.tr("收起此步骤配置"))
      .accessibilityLabel(
        isCollapsed ? L10n.tr("展开 %@", nativeTitle) : L10n.tr("收起 %@", nativeTitle)
      )
      .accessibilityIdentifier("折叠处理器-\(process.type)-\(index)")
    }
  }

  private func iconActionButton(
    systemImage: String,
    tint: Color,
    help: String,
    accessibilityLabel: String,
    accessibilityIdentifier: String? = nil,
    disabled: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(SubStoreTypography.icon(12.5, .medium))
        .foregroundStyle(tint)
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .help(help)
    .accessibilityLabel(accessibilityLabel)
    .accessibilityIdentifier(accessibilityIdentifier ?? accessibilityLabel)
  }

  // MARK: - 帮助 Popover

  private var helpPopoverContent: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        SubStoreBubble(size: 26, fill: categoryTone.tint) {
          Image(systemName: definition?.systemImage ?? "puzzlepiece.extension")
            .font(SubStoreTypography.icon(12, .medium))
            .foregroundStyle(categoryTone.ink)
        }
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: nativeTitle)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(verbatim: process.type)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink3)
            .textSelection(.enabled)
        }
      }

      Divider().overlay(SubStorePalette.lineSubtle)

      Text(
        verbatim: definition?.summary
          ?? L10n.tr("后端扩展处理器，参数以原始 JSON 格式完整保留并无损提交。")
      )
      .font(SubStoreTypography.facts)
      .foregroundStyle(SubStorePalette.ink2)
      .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 6) {
        Text(L10n.tr("即时预览"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
        StatusPill(
          canPreview ? L10n.tr("支持") : L10n.tr("仅下载阶段生效"),
          tone: canPreview ? .ok : .warn
        )
      }
    }
    .padding(14)
    .frame(width: 300, alignment: .leading)
  }

  // MARK: - 折叠单行摘要

  private var collapsedSummaryBar: some View {
    Button {
      onToggleCollapse()
    } label: {
      HStack(spacing: 8) {
        Text(verbatim: ProcessSummaryFormatter.summarize(process))
          .font(SubStoreTypography.facts)
          .foregroundStyle(isDisabled ? SubStorePalette.faint : SubStorePalette.ink3)
          .lineLimit(1)
        Spacer(minLength: 8)
        Text(L10n.tr("点击展开配置"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.faint)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  // MARK: - 展开正文区（表单 / 单步 JSON）

  private var expandedContentBody: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let stepJSONError {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: stepJSONError)
        }
      }

      if stepMode == .form, supportsInlineForm {
        if isScriptProcess {
          InlineScriptProcessFormView(
            process: $process,
            context: context,
            onOpenExpandedEditor: onOpenExpandedScriptEditor
          )
        } else {
          InlineOperatorFormView(process: $process)
        }
      } else {
        singleStepJSONEditor
      }
    }
    .padding(14)
  }

  private var singleStepJSONEditor: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !supportsInlineForm {
        SubStoreBanner(tone: .blue, systemImage: "puzzlepiece.extension") {
          Text(L10n.tr("检测到后端扩展处理器「%@」，已切换至单步 JSON 原文编辑并完整保留所有字段。", process.type))
        }
      }

      SubStoreCodeEditorView(
        title: L10n.tr("单步参数 JSON"),
        text: Binding(
          get: { stepJSONText },
          set: { handleStepJSONChange($0) }
        ),
        language: $stepJSONLanguage,
        embedded: true,
        allowsLanguageSwitching: false,
        allowsFileImport: false,
        allowsFormatting: true,
        editorAccessibilityIdentifier: "单步JSON编辑器-\(process.type)"
      )
      .frame(minHeight: 200, idealHeight: 210)
      .clipShape(
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }

      HStack(spacing: 8) {
        Text(L10n.tr("编辑有效 JSON 会实时写回当前步骤参数；未知扩展字段自动保留。"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer(minLength: 8)
        Button {
          syncAndFormatStepJSON()
        } label: {
          Label(L10n.tr("校验并格式化"), systemImage: "checkmark.circle")
        }
        .buttonStyle(.secondary(.small))
      }
    }
  }

  // MARK: - 单步模式双向无损同步

  private func switchStepMode(to target: StepEditorMode) {
    guard target != stepMode else { return }
    stepJSONError = nil
    switch target {
    case .json:
      stepJSONText = InlineProcessJSONContract.encodeArguments(of: process)
      lastWrittenArgsFromJSON = process.args
      stepMode = .json
    case .form:
      do {
        let synced = try InlineProcessJSONContract.synchronizeFromJSON(stepJSONText, into: process)
        lastWrittenArgsFromJSON = synced.process.args
        process = synced.process
        stepJSONText = synced.formattedJSON
        stepMode = .form
      } catch {
        stepJSONError = L10n.tr("JSON 格式无效，无法切回表单模式，请先修正语法错误。")
      }
    }
  }

  private func handleStepJSONChange(_ text: String) {
    stepJSONText = text
    do {
      let updated = try InlineProcessJSONContract.applyingArgumentsJSON(text, to: process)
      lastWrittenArgsFromJSON = updated.args
      process = updated
      stepJSONError = nil
    } catch {
      stepJSONError = L10n.tr("JSON 语法尚未闭合或格式无效（修正后自动同步）。")
    }
  }

  private func syncAndFormatStepJSON() {
    do {
      let synced = try InlineProcessJSONContract.synchronizeFromJSON(stepJSONText, into: process)
      lastWrittenArgsFromJSON = synced.process.args
      process = synced.process
      stepJSONText = synced.formattedJSON
      stepJSONError = nil
    } catch {
      stepJSONError = L10n.tr("JSON 格式无效，请检查引号、逗号或括号匹配。")
    }
  }
}
