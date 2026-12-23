import SwiftUI

/// macOS 宽屏脚本处理器编辑器（支持 `Script Filter` / `Script Operator` / `Response Transformer`）：
/// - 远程链接模式：URL、不使用缓存、允许不安全证书；
/// - 本地脚本模式：直接内嵌 AppKit `SubStoreCodeEditorView`（JS/TS/Plain 语法高亮、同步行号、`Cmd+F` 查找替换、一键格式化）；
/// - 附加参数（`arguments`）键值对表格编辑器，支持裸标记与重复/空 Key 实时校验。
struct ScriptProcessEditor: View {
  @Environment(\.dismiss) private var dismiss

  @State private var process: SubscriptionProcess
  @State private var draft: ScriptProcessDraft
  @State private var baselineProcess: SubscriptionProcess
  @State private var baselineDraft: ScriptProcessDraft
  @State private var validationError: String?
  @State private var showsDiscardConfirmation = false

  let context: ProcessEditorContext
  let onSave: (SubscriptionProcess) -> Void

  init(
    process: SubscriptionProcess,
    context: ProcessEditorContext,
    onSave: @escaping (SubscriptionProcess) -> Void
  ) {
    let parsedDraft = ScriptProcessContract.draft(from: process)
    _process = State(initialValue: process)
    _draft = State(initialValue: parsedDraft)
    _baselineProcess = State(initialValue: process)
    _baselineDraft = State(initialValue: parsedDraft)
    self.context = context
    self.onSave = onSave
  }

  private var codeLanguageBinding: Binding<SubStoreCodeLanguage> {
    Binding(
      get: { SubStoreCodeLanguage(scriptEditorLanguage: draft.editorLanguage) },
      set: { draft.editorLanguage = $0.scriptLanguageRawValue }
    )
  }

  private var isDirty: Bool {
    process != baselineProcess || draft != baselineDraft
  }

  private var titleText: String {
    ProcessDefinition.definition(for: process.type)?.title ?? L10n.tr("脚本编辑器")
  }

  private var documentationURL: URL? {
    URL(
      string:
        "https://github.com/sub-store-org/Sub-Store/wiki/%E8%84%9A%E6%9C%AC%E4%BD%BF%E7%94%A8%E8%AF%B4%E6%98%8E"
    )
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      if let validationError {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: validationError)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
      }

      workspaceSplit

      FormBottomActionBar {
        Text(
          draft.mode == .link
            ? L10n.tr("链接参数会写入 URL Fragment，不会发送至脚本托管服务器。")
            : L10n.tr("本地模式直接集成原生行号代码编辑器（支持 ⌘F 查找替换、格式化与语法校验）。")
        )
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)

        Spacer()

        Button(L10n.tr("取消")) {
          requestDismiss()
        }
        .buttonStyle(.secondary(.regular))
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("取消脚本编辑")

        Button {
          save()
        } label: {
          Label(L10n.tr("保存脚本"), systemImage: "checkmark")
        }
        .buttonStyle(.primary(.regular))
        .keyboardShortcut("s", modifiers: .command)
        .accessibilityIdentifier("保存脚本编辑")
      }
    }
    .frame(minWidth: 880, idealWidth: 960, minHeight: 620, idealHeight: 680)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .interactiveDismissDisabled(isDirty)
    .onChange(of: draft.mode) { _, mode in
      validationError = nil
      if mode == .script,
        draft.scriptContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        draft.scriptContent = ScriptProcessContract.placeholder(
          for: process.type,
          context: context
        )
      }
    }
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("放弃未保存的脚本修改"),
        headingIcon: "exclamationmark.triangle.fill",
        reason: L10n.tr("当前脚本处理器存在未保存改动，放弃后无法恢复。"),
        confirmTitle: L10n.tr("放弃更改"),
        cancelTitle: L10n.tr("继续编辑")
      ) {
        dismiss()
      }
    }
  }

  // MARK: - 顶栏

  private var headerBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(
        systemImage: ProcessDefinition.definition(for: process.type)?.systemImage ?? "curlybraces",
        tone: .violet,
        size: .small
      )

      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(verbatim: titleText)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          if isDirty {
            StatusPill(L10n.tr("未保存"), tone: .attention)
          }
        }
        Text(verbatim: process.type)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 10)

      SubStoreSegmented(
        selection: $draft.mode,
        options: ScriptProcessMode.allCases,
        small: true
      ) { mode in
        Text(verbatim: mode.title)
      }
      .frame(width: 210)
      .accessibilityIdentifier("脚本来源分段")

      if let documentationURL {
        Link(destination: documentationURL) {
          Label(L10n.tr("脚本说明"), systemImage: "book")
        }
        .buttonStyle(.quiet(.small))
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 桌面双栏主体（左：脚本内容/编辑器，右：名称、远程选项与附加参数键值表）

  private var workspaceSplit: some View {
    HSplitView {
      scriptPrimaryPane
        .frame(minWidth: 500, idealWidth: 600, maxWidth: .infinity, maxHeight: .infinity)

      parametersSidebarPane
        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
    }
  }

  private var scriptPrimaryPane: some View {
    VStack(alignment: .leading, spacing: 12) {
      if draft.mode == .link {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
              Text(L10n.tr("远程脚本链接 URL"))
                .font(SubStoreTypography.section)
                .foregroundStyle(SubStorePalette.ink3)
              TextField("https://example.com/script.js", text: $draft.linkURL, axis: .vertical)
                .font(SubStoreTypography.code)
                .lineLimit(3...8)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .padding(10)
                .background(
                  SubStorePalette.codeBlock,
                  in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
                }
                .accessibilityIdentifier("远程脚本链接")
            }
            .subStoreCard(padding: 16)

            VStack(alignment: .leading, spacing: 12) {
              Text(L10n.tr("远程拉取选项"))
                .font(SubStoreTypography.section)
                .foregroundStyle(SubStorePalette.ink3)

              Toggle(L10n.tr("不使用缓存 (noCache)"), isOn: $draft.noCache)
                .toggleStyle(.soft)
                .accessibilityIdentifier("脚本不使用缓存")

              Divider()

              Toggle(L10n.tr("允许不安全证书 (insecure)"), isOn: $draft.insecure)
                .toggleStyle(.soft)
                .accessibilityIdentifier("脚本允许不安全证书")
            }
            .subStoreCard(padding: 16)

            let previewLink = ScriptProcessContract.buildLink(
              url: draft.linkURL,
              parameters: draft.parameters,
              noCache: draft.noCache,
              insecure: draft.insecure
            )
            if !previewLink.isEmpty {
              VStack(alignment: .leading, spacing: 6) {
                HStack {
                  Text(L10n.tr("最终写入链接预览"))
                    .font(SubStoreTypography.section)
                    .foregroundStyle(SubStorePalette.ink3)
                  Spacer()
                  Button(L10n.tr("复制链接")) {
                    ClipboardService.copy(previewLink)
                  }
                  .buttonStyle(.quiet(.small))
                }
                Text(verbatim: previewLink)
                  .font(SubStoreTypography.code)
                  .foregroundStyle(SubStorePalette.ink2)
                  .textSelection(.enabled)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(10)
                  .background(
                    SubStorePalette.codeBlock,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                  )
              }
              .subStoreCard(padding: 16)
            }
          }
          .padding(16)
        }
      } else {
        VStack(spacing: 10) {
          HStack(spacing: 10) {
            Picker(L10n.tr("脚本语言"), selection: $draft.editorLanguage) {
              Text("JavaScript").tag("javascript")
              Text("TypeScript").tag("typescript")
              Text(L10n.tr("纯文本")).tag("text")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)

            Spacer()

            Button {
              draft.scriptContent = ScriptProcessContract.placeholder(
                for: process.type,
                context: context
              )
            } label: {
              Label(L10n.tr("填入参考模板"), systemImage: "text.badge.plus")
            }
            .buttonStyle(.secondary(.small))
            .accessibilityIdentifier("填入参考脚本模板")
          }

          SubStoreCodeEditorView(
            title: titleText,
            text: $draft.scriptContent,
            language: codeLanguageBinding,
            embedded: true,
            allowsLanguageSwitching: true,
            allowsFileImport: true,
            allowsFormatting: true,
            editorAccessibilityIdentifier: "本地脚本内容"
          )
          .clipShape(
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }
        .padding(16)
      }
    }
    .background(SubStorePalette.desk)
  }

  private var parametersSidebarPane: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 8) {
          Text(L10n.tr("显示名称"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)

          TextField(
            L10n.tr("自定义名称（可选）"),
            text: Binding(
              get: { process.customName ?? "" },
              set: { process.customName = $0.isEmpty ? nil : $0 }
            )
          )
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("脚本自定义名称")
        }
        .subStoreCard(padding: 14)

        VStack(alignment: .leading, spacing: 10) {
          HStack {
            FormCountedHeader(
              title: Text(L10n.tr("附加参数 (arguments)")), count: draft.parameters.count
            )
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)
            Spacer()
            Button {
              draft.parameters.append(
                ScriptProcessParameter(key: "", value: "", isFlag: false)
              )
            } label: {
              Label(L10n.tr("新增"), systemImage: "plus")
            }
            .buttonStyle(.secondary(.small))
            .accessibilityIdentifier("添加脚本参数")
          }

          if draft.parameters.isEmpty {
            Text(L10n.tr("暂无附加参数。可在脚本中通过 $arguments[key] 读取，裸标记将传为 true。"))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
              .padding(.vertical, 8)
          } else {
            VStack(spacing: 10) {
              ForEach($draft.parameters) { $parameter in
                parameterRow($parameter)
              }
            }
          }

          Text(L10n.tr("裸标记仅写入 Key；普通参数写入 Key=Value。Key 必须唯一且不能为空。"))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        }
        .subStoreCard(padding: 14)
      }
      .padding(16)
    }
    .background(SubStorePalette.desk)
  }

  private func parameterRow(_ parameter: Binding<ScriptProcessParameter>) -> some View {
    let current = parameter.wrappedValue
    let trimmedKey = current.key.trimmingCharacters(in: .whitespacesAndNewlines)
    let isDuplicate = ScriptProcessContract.duplicateKeys(in: draft.parameters).contains(trimmedKey)

    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        TextField("Key", text: parameter.key)
          .font(SubStoreTypography.code)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .accessibilityIdentifier("脚本参数Key")

        if !current.isFlag {
          TextField("Value", text: parameter.value)
            .font(SubStoreTypography.code)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("脚本参数Value")
        }

        Button {
          draft.parameters.removeAll { $0.id == current.id }
        } label: {
          Image(systemName: "trash")
            .font(SubStoreTypography.icon(12))
            .foregroundStyle(SubStorePalette.danger)
        }
        .buttonStyle(.plain)
        .help(L10n.tr("删除参数"))
      }

      HStack {
        Toggle(L10n.tr("裸标记（仅传 Key）"), isOn: parameter.isFlag)
          .toggleStyle(.soft)
          .controlSize(.small)
          .font(SubStoreTypography.tag)
        Spacer()
      }

      if isDuplicate {
        Label(L10n.tr("Key 与其他参数重复"), systemImage: "exclamationmark.triangle.fill")
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.danger)
      }
    }
    .padding(10)
    .background(
      SubStorePalette.subtle.opacity(0.65),
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
  }

  // MARK: - 保存与关闭

  private func requestDismiss() {
    if isDirty {
      showsDiscardConfirmation = true
    } else {
      dismiss()
    }
  }

  private func save() {
    let duplicateKeys = ScriptProcessContract.duplicateKeys(in: draft.parameters)
    guard duplicateKeys.isEmpty else {
      validationError = L10n.tr("参数 Key 不能重复：%@", duplicateKeys.sorted().joined(separator: "、"))
      return
    }
    guard !ScriptProcessContract.hasEmptyKeys(in: draft.parameters) else {
      validationError = L10n.tr("参数 Key 不能为空")
      return
    }
    onSave(ScriptProcessContract.applying(draft, to: process))
    dismiss()
  }
}
