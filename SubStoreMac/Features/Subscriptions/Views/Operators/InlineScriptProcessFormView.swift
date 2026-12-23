import SwiftUI

/// 脚本 / 响应处理器桌面内联编辑视图（支持 `Script Filter` / `Script Operator` / `Response Transformer`）：
/// - 直接绑定 `$process`，实时通过 `ScriptProcessContract` 无损同步并保留未知扩展字段；
/// - 远程链接模式：URL 输入、noCache / insecure 开关与最终链接实时预览；
/// - 本地脚本模式：直接内嵌可编辑的 `SubStoreCodeEditorView(embedded: true, ...)`（默认高度 `220pt`，带语法高亮/行号/格式化/查找）；
/// - 附带附加参数（`arguments`）键值对内联编辑区与可选「宽屏弹窗放大编辑」按钮。
struct InlineScriptProcessFormView: View {
  @Binding var process: SubscriptionProcess
  let context: ProcessEditorContext
  var onOpenExpandedEditor: (() -> Void)?

  @State private var draft: ScriptProcessDraft
  @State private var lastSyncedArgs: JSONValue?

  init(
    process: Binding<SubscriptionProcess>,
    context: ProcessEditorContext,
    onOpenExpandedEditor: (() -> Void)? = nil
  ) {
    _process = process
    self.context = context
    self.onOpenExpandedEditor = onOpenExpandedEditor
    _draft = State(initialValue: ScriptProcessContract.draft(from: process.wrappedValue))
    _lastSyncedArgs = State(initialValue: process.wrappedValue.args)
  }

  private var titleText: String {
    ProcessDefinition.definition(for: process.type)?.title ?? process.type
  }

  private var codeLanguageBinding: Binding<SubStoreCodeLanguage> {
    Binding(
      get: { SubStoreCodeLanguage(scriptEditorLanguage: draft.editorLanguage) },
      set: {
        draft.editorLanguage = $0.scriptLanguageRawValue
        commitDraft()
      }
    )
  }

  private var duplicateKeys: Set<String> {
    ScriptProcessContract.duplicateKeys(in: draft.parameters)
  }

  private var hasEmptyKeys: Bool {
    ScriptProcessContract.hasEmptyKeys(in: draft.parameters)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      topControlRow

      if draft.mode == .link {
        remoteLinkEditor
      } else {
        localScriptEditor
      }

      Divider().overlay(SubStorePalette.lineSubtle)

      parametersEditorSection
    }
    .onChange(of: process.args) { _, newArgs in
      guard newArgs != lastSyncedArgs else { return }
      lastSyncedArgs = newArgs
      draft = ScriptProcessContract.draft(from: process)
    }
  }

  // MARK: - 顶部来源切换与工具按钮

  private var topControlRow: some View {
    HStack(spacing: 10) {
      SubStoreSegmented(
        selection: Binding(
          get: { draft.mode },
          set: { switchMode(to: $0) }
        ),
        options: ScriptProcessMode.allCases,
        small: true
      ) { mode in
        Text(verbatim: mode.title)
      }
      .frame(width: 200)
      .accessibilityIdentifier("内联脚本来源分段")

      if draft.mode == .script {
        Picker(
          L10n.tr("语言"),
          selection: Binding(
            get: { draft.editorLanguage },
            set: {
              draft.editorLanguage = $0
              commitDraft()
            }
          )
        ) {
          Text("JavaScript").tag("javascript")
          Text("TypeScript").tag("typescript")
          Text(L10n.tr("纯文本")).tag("text")
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 230)

        Button {
          draft.scriptContent = ScriptProcessContract.placeholder(
            for: process.type,
            context: context
          )
          commitDraft()
        } label: {
          Label(L10n.tr("填入模板"), systemImage: "text.badge.plus")
        }
        .buttonStyle(.secondary(.small))
        .accessibilityIdentifier("内联填入脚本模板")
      }

      Spacer(minLength: 8)

      if let onOpenExpandedEditor {
        Button {
          onOpenExpandedEditor()
        } label: {
          Label(L10n.tr("宽屏放大编辑"), systemImage: "arrow.up.left.and.arrow.down.right")
        }
        .buttonStyle(.secondary(.small))
        .help(L10n.tr("在宽屏弹窗中专注编辑长脚本与参数"))
        .accessibilityIdentifier("宽屏放大编辑脚本")
      }
    }
  }

  // MARK: - 远程脚本链接模式

  private var remoteLinkEditor: some View {
    VStack(alignment: .leading, spacing: 10) {
      TextField(
        "https://example.com/script.js",
        text: Binding(
          get: { draft.linkURL },
          set: {
            draft.linkURL = $0
            commitDraft()
          }
        ),
        axis: .vertical
      )
      .font(SubStoreTypography.code)
      .lineLimit(2...5)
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
      .accessibilityIdentifier("内联远程脚本链接")

      HStack(spacing: 18) {
        Toggle(
          L10n.tr("不使用缓存 (noCache)"),
          isOn: Binding(
            get: { draft.noCache },
            set: {
              draft.noCache = $0
              commitDraft()
            }
          )
        )
        .toggleStyle(.soft)
        .accessibilityIdentifier("内联脚本不使用缓存")

        Toggle(
          L10n.tr("允许不安全证书 (insecure)"),
          isOn: Binding(
            get: { draft.insecure },
            set: {
              draft.insecure = $0
              commitDraft()
            }
          )
        )
        .toggleStyle(.soft)
        .accessibilityIdentifier("内联脚本允许不安全证书")

        Spacer(minLength: 0)
      }

      let previewLink = ScriptProcessContract.buildLink(
        url: draft.linkURL,
        parameters: draft.parameters,
        noCache: draft.noCache,
        insecure: draft.insecure
      )
      if !previewLink.isEmpty {
        HStack(spacing: 8) {
          Text(verbatim: previewLink)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink2)
            .lineLimit(2)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)

          Button {
            ClipboardService.copy(previewLink)
          } label: {
            Label(L10n.tr("复制链接"), systemImage: "doc.on.doc")
          }
          .buttonStyle(.quiet(.small))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
          SubStorePalette.codeBlock,
          in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
      }
    }
  }

  // MARK: - 本地脚本内联代码编辑器（默认 220pt）

  private var localScriptEditor: some View {
    SubStoreCodeEditorView(
      title: titleText,
      text: Binding(
        get: { draft.scriptContent },
        set: {
          draft.scriptContent = $0
          commitDraft()
        }
      ),
      language: codeLanguageBinding,
      embedded: true,
      allowsLanguageSwitching: true,
      allowsFileImport: true,
      allowsFormatting: true,
      editorAccessibilityIdentifier: "内联本地脚本内容"
    )
    .frame(minHeight: 220, idealHeight: 220)
    .clipShape(
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
        .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 附加参数（arguments）内联键值对区

  private var parametersEditorSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(L10n.tr("附加参数 (arguments)"))
          .font(SubStoreTypography.facts.weight(.semibold))
          .foregroundStyle(SubStorePalette.ink2)

        if !draft.parameters.isEmpty {
          KindTag(verbatim: "\(draft.parameters.count)")
        }

        Spacer(minLength: 8)

        Button {
          draft.parameters.append(
            ScriptProcessParameter(key: "", value: "", isFlag: false)
          )
        } label: {
          Label(L10n.tr("新增参数"), systemImage: "plus")
        }
        .buttonStyle(.secondary(.small))
        .accessibilityIdentifier("内联添加脚本参数")
      }

      if !duplicateKeys.isEmpty {
        Label(
          L10n.tr("存在重复参数 Key：%@", duplicateKeys.sorted().joined(separator: "、")),
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(SubStoreTypography.pill)
        .foregroundStyle(SubStorePalette.danger)
      } else if hasEmptyKeys {
        Label(L10n.tr("存在未填写 Key 的参数行（空 Key 不会写入保存结果）"), systemImage: "info.circle")
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.warning)
      }

      if draft.parameters.isEmpty {
        Text(L10n.tr("暂无附加参数。可在脚本中通过 $arguments[key] 读取，裸标记将传为 true。"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
      } else {
        VStack(spacing: 6) {
          ForEach(draft.parameters) { parameter in
            parameterRow(for: parameter.id)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func parameterRow(for id: UUID) -> some View {
    if let index = draft.parameters.firstIndex(where: { $0.id == id }) {
      let item = draft.parameters[index]
      let trimmedKey = item.key.trimmingCharacters(in: .whitespacesAndNewlines)
      let isDuplicate = !trimmedKey.isEmpty && duplicateKeys.contains(trimmedKey)

      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          TextField(
            "Key",
            text: Binding(
              get: {
                draft.parameters.first { $0.id == id }?.key ?? ""
              },
              set: { newValue in
                guard let idx = draft.parameters.firstIndex(where: { $0.id == id }) else { return }
                draft.parameters[idx].key = newValue
                commitDraft()
              }
            )
          )
          .font(SubStoreTypography.code)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .frame(maxWidth: 220)
          .accessibilityIdentifier("内联脚本参数Key")

          if !item.isFlag {
            TextField(
              "Value",
              text: Binding(
                get: {
                  draft.parameters.first { $0.id == id }?.value ?? ""
                },
                set: { newValue in
                  guard let idx = draft.parameters.firstIndex(where: { $0.id == id }) else {
                    return
                  }
                  draft.parameters[idx].value = newValue
                  commitDraft()
                }
              )
            )
            .font(SubStoreTypography.code)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("内联脚本参数Value")
          } else {
            Text(L10n.tr("裸标记（true）"))
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)
              .frame(maxWidth: .infinity, alignment: .leading)
          }

          Toggle(
            L10n.tr("裸标记"),
            isOn: Binding(
              get: {
                draft.parameters.first { $0.id == id }?.isFlag ?? false
              },
              set: { newValue in
                guard let idx = draft.parameters.firstIndex(where: { $0.id == id }) else { return }
                draft.parameters[idx].isFlag = newValue
                commitDraft()
              }
            )
          )
          .toggleStyle(.soft)
          .controlSize(.small)
          .fixedSize()

          Button {
            draft.parameters.removeAll { $0.id == id }
            commitDraft()
          } label: {
            Image(systemName: "trash")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.danger)
          }
          .buttonStyle(.plain)
          .help(L10n.tr("删除参数"))
        }

        if isDuplicate {
          Label(L10n.tr("Key 与其他参数重复"), systemImage: "exclamationmark.triangle.fill")
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.danger)
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 6)
      .background(
        SubStorePalette.subtle.opacity(0.6),
        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
      )
    }
  }

  // MARK: - 同步逻辑

  private func switchMode(to next: ScriptProcessMode) {
    guard next != draft.mode else { return }
    draft.mode = next
    if next == .script,
      draft.scriptContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      draft.scriptContent = ScriptProcessContract.placeholder(
        for: process.type,
        context: context
      )
    }
    commitDraft()
  }

  private func commitDraft() {
    let updated = ScriptProcessContract.applying(draft, to: process)
    lastSyncedArgs = updated.args
    process = updated
  }
}
