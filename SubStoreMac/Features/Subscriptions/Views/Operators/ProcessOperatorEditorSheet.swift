import SwiftUI

/// macOS 桌面单步处理器统一编辑弹窗：
/// 顶部支持「可视化配置 / JSON 原文」无缝双向同步（JSON 模式嵌入 AppKit `SubStoreCodeEditorView`），
/// 内置自定义名称、即时预览参与开关、帮助说明与往返零字段丢失保护。
struct ProcessOperatorEditorSheet: View {
  enum EditorMode: String, CaseIterable, Identifiable {
    case visual
    case rawJSON

    var id: Self { self }
    var title: String { self == .visual ? L10n.tr("可视化配置") : L10n.tr("JSON 原文") }
  }

  @Environment(\.dismiss) private var dismiss

  @State private var process: SubscriptionProcess
  @State private var visualDraft: OperatorVisualDraft
  @State private var mode: EditorMode
  @State private var jsonText: String
  @State private var jsonLanguage: SubStoreCodeLanguage = .json
  @State private var jsonSyncError: String?
  @State private var participatesInPreview: Bool
  @State private var showsHelpSheet = false

  let canPreview: Bool
  let onSave: (SubscriptionProcess, Bool) -> Void

  init(
    process: SubscriptionProcess,
    participatesInPreview: Bool,
    onSave: @escaping (SubscriptionProcess, Bool) -> Void
  ) {
    let parsedDraft = OperatorArgumentsContract.draft(from: process)
    _process = State(initialValue: process)
    _visualDraft = State(initialValue: parsedDraft)
    _mode = State(initialValue: parsedDraft.supportsVisualForm ? .visual : .rawJSON)
    _jsonText = State(initialValue: OperatorArgumentsContract.prettyJSONString(from: process.args))
    _participatesInPreview = State(initialValue: participatesInPreview)
    self.canPreview = ProcessPreviewContract.canPreview(process)
    self.onSave = onSave
  }

  private var definition: ProcessDefinition? {
    ProcessDefinition.definition(for: process.type)
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      if let jsonSyncError {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: jsonSyncError)
        }
        .padding(.horizontal, SubStoreMetrics.Spacing.formHorizontalMargin)
        .padding(.top, 10)
      }

      if mode == .visual, visualDraft.supportsVisualForm {
        visualFormBody
      } else {
        rawJSONBody
      }

      FormBottomActionBar {
        if visualDraft.supportsVisualForm {
          Text(
            mode == .visual
              ? L10n.tr("可视化与 JSON 双向同步，未知扩展字段自动保留")
              : L10n.tr("编辑完成后可直接切回可视化表单或点击保存")
          )
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("取消")) { dismiss() }
          .buttonStyle(.secondary(.regular))
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("取消处理器编辑")

        Button {
          saveAndDismiss()
        } label: {
          Label(L10n.tr("保存处理器"), systemImage: "checkmark")
        }
        .buttonStyle(.primary(.regular))
        .keyboardShortcut("s", modifiers: .command)
        .accessibilityIdentifier("保存处理器编辑")
      }
    }
    .frame(minWidth: 660, idealWidth: 740, minHeight: 540, idealHeight: 620)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .sheet(isPresented: $showsHelpSheet) {
      ProcessChainHelpSheet(content: .process(process))
    }
  }

  // MARK: - 顶栏

  private var headerBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(
        systemImage: definition?.systemImage ?? "puzzlepiece.extension",
        tone: .blue,
        size: .small
      )

      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: definition?.title ?? process.type)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(verbatim: process.type)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 10)

      if visualDraft.supportsVisualForm {
        SubStoreSegmented(
          selection: Binding(
            get: { mode },
            set: { switchMode(to: $0) }
          ),
          options: EditorMode.allCases,
          small: true
        ) { item in
          Text(verbatim: item.title)
        }
        .frame(width: 210)
        .accessibilityIdentifier("处理器编辑模式分段")
      }

      Button {
        showsHelpSheet = true
      } label: {
        Label(L10n.tr("说明"), systemImage: "questionmark.circle")
      }
      .buttonStyle(.quiet(.small))
      .accessibilityLabel(L10n.tr("处理器说明"))
      .accessibilityIdentifier("编辑器内处理器说明")
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 可视化表单体

  private var visualFormBody: some View {
    Form {
      metadataSection
      operatorSpecificForm
    }
    .deskForm(bottomMargin: 24)
  }

  private var metadataSection: some View {
    Section {
      TextField(
        text: Binding(
          get: { process.customName ?? "" },
          set: { process.customName = $0.isEmpty ? nil : $0 }
        ),
        prompt: Text(L10n.tr("自定义名称（可选）")).foregroundStyle(SubStorePalette.ink3)
      ) {
        Text(L10n.tr("自定义名称（可选）"))
      }
      .accessibilityIdentifier("处理器自定义名称")

      if canPreview {
        Toggle(L10n.tr("参与即时预览"), isOn: $participatesInPreview)
          .toggleStyle(.soft)
          .accessibilityIdentifier("编辑器内预览开关")
      } else {
        LabeledContent(L10n.tr("即时预览")) {
          Text(L10n.tr("仅下载响应阶段生效"))
            .foregroundStyle(SubStorePalette.ink3)
        }
      }
    } header: {
      Text(L10n.tr("基本设置"))
    }
  }

  @ViewBuilder
  private var operatorSpecificForm: some View {
    switch visualDraft {
    case .flag:
      FlagOperatorForm(
        draft: Binding(
          get: {
            if case .flag(let value) = visualDraft { return value }
            return FlagOperatorDraft()
          },
          set: { visualDraft = .flag($0) }
        )
      )
    case .sort:
      SortOperatorForm(
        draft: Binding(
          get: {
            if case .sort(let value) = visualDraft { return value }
            return SortOperatorDraft()
          },
          set: { visualDraft = .sort($0) }
        )
      )
    case .resolveDomain:
      ResolveDomainOperatorForm(
        draft: Binding(
          get: {
            if case .resolveDomain(let value) = visualDraft { return value }
            return ResolveDomainOperatorDraft()
          },
          set: { visualDraft = .resolveDomain($0) }
        )
      )
    case .regionFilter:
      RegionFilterForm(
        draft: Binding(
          get: {
            if case .regionFilter(let value) = visualDraft { return value }
            return RegionFilterDraft()
          },
          set: { visualDraft = .regionFilter($0) }
        )
      )
    case .typeFilter:
      TypeFilterForm(
        draft: Binding(
          get: {
            if case .typeFilter(let value) = visualDraft { return value }
            return TypeFilterDraft()
          },
          set: { visualDraft = .typeFilter($0) }
        )
      )
    case .regexFilter:
      RegexFilterForm(
        draft: Binding(
          get: {
            if case .regexFilter(let value) = visualDraft { return value }
            return RegexFilterDraft()
          },
          set: { visualDraft = .regexFilter($0) }
        )
      )
    case .regexSort:
      RegexSortOperatorForm(
        draft: Binding(
          get: {
            if case .regexSort(let value) = visualDraft { return value }
            return RegexSortOperatorDraft()
          },
          set: { visualDraft = .regexSort($0) }
        )
      )
    case .regexDelete:
      RegexDeleteOperatorForm(
        draft: Binding(
          get: {
            if case .regexDelete(let value) = visualDraft { return value }
            return RegexDeleteOperatorDraft()
          },
          set: { visualDraft = .regexDelete($0) }
        )
      )
    case .regexRename:
      RegexRenameOperatorForm(
        draft: Binding(
          get: {
            if case .regexRename(let value) = visualDraft { return value }
            return RegexRenameOperatorDraft()
          },
          set: { visualDraft = .regexRename($0) }
        )
      )
    case .handleDuplicate:
      HandleDuplicateOperatorForm(
        draft: Binding(
          get: {
            if case .handleDuplicate(let value) = visualDraft { return value }
            return HandleDuplicateOperatorDraft()
          },
          set: { visualDraft = .handleDuplicate($0) }
        )
      )
    case .addProxiesFromSubscription:
      AddProxiesFromSubscriptionForm(
        draft: Binding(
          get: {
            if case .addProxiesFromSubscription(let value) = visualDraft { return value }
            return AddProxiesFromSubscriptionDraft()
          },
          set: { visualDraft = .addProxiesFromSubscription($0) }
        )
      )
    case .unsupported:
      EmptyView()
    }
  }

  // MARK: - JSON 原文高亮编辑体

  private var rawJSONBody: some View {
    VStack(spacing: 10) {
      if !visualDraft.supportsVisualForm {
        SubStoreBanner(tone: .blue, systemImage: "puzzlepiece.extension") {
          Text(L10n.tr("检测到后端扩展处理器「%@」，已切换至 JSON 原文高亮模式并完整保留所有参数。", process.type))
        }
      }

      SubStoreCodeEditorView(
        title: L10n.tr("参数 JSON"),
        text: $jsonText,
        language: $jsonLanguage,
        embedded: true,
        allowsLanguageSwitching: false,
        allowsFileImport: false,
        allowsFormatting: true,
        editorAccessibilityIdentifier: "处理器参数JSON编辑器"
      )
      .clipShape(RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .padding(16)
  }

  // MARK: - 双向同步与保存

  private func switchMode(to target: EditorMode) {
    guard target != mode else { return }
    jsonSyncError = nil
    switch target {
    case .rawJSON:
      jsonText = OperatorArgumentsContract.prettyJSONString(from: visualDraft.encodeToJSONValue())
      mode = .rawJSON
    case .visual:
      do {
        let parsed = try OperatorArgumentsContract.parseJSONValue(from: jsonText)
        visualDraft = OperatorArgumentsContract.draft(type: process.type, args: parsed)
        mode = .visual
      } catch {
        jsonSyncError = L10n.tr("JSON 格式无效，无法切换回可视化模式，请先修正语法错误。")
      }
    }
  }

  private func saveAndDismiss() {
    jsonSyncError = nil
    if mode == .rawJSON || !visualDraft.supportsVisualForm {
      do {
        let parsed = try OperatorArgumentsContract.parseJSONValue(from: jsonText)
        process.args = parsed
        onSave(process, participatesInPreview)
        dismiss()
      } catch {
        jsonSyncError = L10n.tr("JSON 格式无效，请先修正语法或使用菜单中的「语法校验」定位问题。")
      }
    } else {
      let updated = OperatorArgumentsContract.applying(visualDraft, to: process)
      onSave(updated, participatesInPreview)
      dismiss()
    }
  }
}
