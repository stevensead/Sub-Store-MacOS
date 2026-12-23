import AppKit
import SwiftUI

// MARK: - macOS 原生禁用智能引号的正则输入控件

/// 基于 AppKit `NSTextField` 的正则专用单行输入框：
/// 禁用智能引号/破折号/文本自动替换，保证正则表达式字符原样输入。
struct RegexSafeTextField: NSViewRepresentable {
  let placeholder: String
  @Binding var text: String
  var accessibilityIdentifier: String?
  var onSubmit: (() -> Void)?

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  func makeNSView(context: Context) -> RegexNSTextField {
    let field = RegexNSTextField()
    field.placeholderString = placeholder
    field.font = SubStoreTypography.monoNSFont(13)
    field.textColor = SubStoreCodeColors.nsColor(.plain)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.cell?.wraps = false
    field.delegate = context.coordinator
    field.stringValue = text
    if let accessibilityIdentifier {
      field.setAccessibilityIdentifier(accessibilityIdentifier)
    }
    return field
  }

  func updateNSView(_ nsView: RegexNSTextField, context: Context) {
    context.coordinator.parent = self
    nsView.placeholderString = placeholder
    if let accessibilityIdentifier {
      nsView.setAccessibilityIdentifier(accessibilityIdentifier)
    }
    let hasMarked = (nsView.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
    if !hasMarked, nsView.stringValue != text {
      nsView.stringValue = text
    }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: RegexSafeTextField

    init(parent: RegexSafeTextField) {
      self.parent = parent
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
      guard let textView = obj.userInfo?["NSFieldEditor"] as? NSTextView else { return }
      Self.configureCodeTextView(textView)
    }

    func controlTextDidChange(_ obj: Notification) {
      guard let field = obj.object as? NSTextField else { return }
      if let textView = field.currentEditor() as? NSTextView, textView.hasMarkedText() {
        return
      }
      let next = field.stringValue
      if parent.text != next {
        parent.text = next
      }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
      -> Bool
    {
      if commandSelector == #selector(NSResponder.insertNewline(_:)) {
        parent.onSubmit?()
        return true
      }
      return false
    }

    static func configureCodeTextView(_ textView: NSTextView) {
      textView.isAutomaticQuoteSubstitutionEnabled = false
      textView.isAutomaticDashSubstitutionEnabled = false
      textView.isAutomaticTextReplacementEnabled = false
      textView.isAutomaticSpellingCorrectionEnabled = false
      textView.isContinuousSpellCheckingEnabled = false
      textView.isGrammarCheckingEnabled = false
      textView.smartInsertDeleteEnabled = false
    }
  }
}

final class RegexNSTextField: NSTextField {
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted, let textView = currentEditor() as? NSTextView {
      RegexSafeTextField.Coordinator.configureCodeTextView(textView)
    }
    return accepted
  }
}

/// 桌面正则快捷符号插入胶囊栏（点击直接追加常用正则片段）。
struct RegexSnippetBar: View {
  private static let snippets = [".*", "(?i)", "^", "$", "|", "()", "[]", "\\", "\\d+", "\\s+"]
  let onInsert: (String) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 5) {
        Text(L10n.tr("快捷符号"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
        ForEach(Self.snippets, id: \.self) { snippet in
          Button {
            onInsert(snippet)
          } label: {
            Text(verbatim: snippet)
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStorePalette.ink2)
              .padding(.horizontal, 7)
              .padding(.vertical, 3)
              .background(
                SubStorePalette.subtle,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
              )
          }
          .buttonStyle(.plain)
          .help(L10n.tr("追加 %@", snippet))
        }
      }
    }
    .scrollIndicators(.hidden)
  }
}

// MARK: - 家族 C：统一正则表单（Regex Filter / Sort / Delete / Rename）

struct RegexFilterForm: View {
  @Binding var draft: RegexFilterDraft

  var body: some View {
    Section {
      SubStoreSegmented(selection: $draft.keep, options: [true, false]) { keep in
        Text(keep ? L10n.tr("保留匹配节点") : L10n.tr("移除匹配节点"))
      }
      .formBareRow()
      .accessibilityIdentifier("正则过滤模式分段")
    } header: {
      Text(L10n.tr("过滤方式"))
    }

    RegexPatternListSection(
      title: L10n.tr("正则表达式列表"),
      placeholder: L10n.tr("输入匹配正则，如 (?i)香港|HK"),
      footnote: L10n.tr("支持拖拽重排与快捷上下移；已禁用系统智能引号，红色语法提示仅供参考不阻塞 JS 扩展正则保存。"),
      rules: $draft.rules
    )
  }
}

struct RegexSortOperatorForm: View {
  @Binding var draft: RegexSortOperatorDraft

  var body: some View {
    Section {
      SubStoreSegmented(
        selection: $draft.order,
        options: RegexSortOperatorDraft.Order.allCases
      ) { order in
        Text(verbatim: order.title)
      }
      .formBareRow()
      .accessibilityIdentifier("正则排序方向分段")
    } header: {
      Text(L10n.tr("匹配后组内排序"))
    }

    RegexPatternListSection(
      title: L10n.tr("优先级正则列表（从上到下优先）"),
      placeholder: L10n.tr("输入优先匹配正则，如 HK|香港"),
      footnote: L10n.tr("节点将按列表中从上到下的正则优先级依次归组排序；支持拖拽调整优先级。"),
      rules: $draft.expressions
    )
  }
}

struct RegexDeleteOperatorForm: View {
  @Binding var draft: RegexDeleteOperatorDraft

  var body: some View {
    RegexPatternListSection(
      title: L10n.tr("要删除的正则表达式"),
      placeholder: L10n.tr("输入要从节点名中删除的正则，如 \\[.*?\\]"),
      footnote: L10n.tr("将依次从节点名称中移除所有命中以下正则表达式的片段。"),
      rules: $draft.expressions
    )
  }
}

/// 复用的单表达式正则规则列表（支持行内直改、新增、拖拽排序、上下微调、删除与实时语法提示）。
private struct RegexPatternListSection: View {
  let title: String
  let placeholder: String
  let footnote: String
  @Binding var rules: [RegexPatternRule]

  @State private var draftInput = ""
  @State private var expandedRuleID: UUID?

  private var draftSyntaxError: String? {
    RegexSyntaxChecker.validationMessage(for: draftInput)
  }

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: placeholder,
            text: $draftInput,
            accessibilityIdentifier: "新增正则输入框"
          ) {
            appendDraft()
          }
          .frame(minHeight: 28)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )

          Button {
            appendDraft()
          } label: {
            Label(L10n.tr("添加"), systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .disabled(draftInput.isEmpty)
          .accessibilityLabel(L10n.tr("添加正则规则"))
          .accessibilityIdentifier("添加正则规则按钮")
        }

        RegexSnippetBar { snippet in
          draftInput += snippet
        }

        if let draftSyntaxError {
          Label(draftSyntaxError, systemImage: "exclamationmark.triangle")
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.danger)
        }
      }
      .padding(.vertical, 2)

      if rules.isEmpty {
        Text(L10n.tr("暂无正则规则，请在上方输入后回车或点击「添加」。"))
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
          .padding(.vertical, 6)
      } else {
        ForEach(Array(rules.enumerated()), id: \.element.id) { index, rule in
          let isEditing = expandedRuleID == rule.id
          VStack(alignment: .leading, spacing: 6) {
            if isEditing {
              HStack(spacing: 8) {
                RegexSafeTextField(
                  placeholder: placeholder,
                  text: rulePatternBinding(for: rule.id)
                ) {
                  expandedRuleID = nil
                }
                .frame(minHeight: 28)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                  SubStorePalette.subtle,
                  in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )

                Button(L10n.tr("完成")) {
                  expandedRuleID = nil
                }
                .buttonStyle(.primary(.small))
              }
            } else {
              HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                  .font(SubStoreTypography.icon(11))
                  .foregroundStyle(SubStorePalette.faint)

                Button {
                  expandedRuleID = rule.id
                } label: {
                  Text(verbatim: rule.pattern.isEmpty ? L10n.tr("(空表达式)") : rule.pattern)
                    .font(SubStoreTypography.code)
                    .foregroundStyle(
                      rule.pattern.isEmpty ? SubStorePalette.faint : SubStorePalette.ink
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if rules.count > 1 {
                  Button {
                    moveRule(at: index, offset: -1)
                  } label: {
                    Image(systemName: "arrow.up")
                      .font(SubStoreTypography.icon(11, .semibold))
                  }
                  .buttonStyle(.plain)
                  .disabled(index == 0)
                  .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)

                  Button {
                    moveRule(at: index, offset: 1)
                  } label: {
                    Image(systemName: "arrow.down")
                      .font(SubStoreTypography.icon(11, .semibold))
                  }
                  .buttonStyle(.plain)
                  .disabled(index == rules.count - 1)
                  .foregroundStyle(
                    index == rules.count - 1 ? SubStorePalette.disabled : SubStorePalette.ink3
                  )
                }

                Button {
                  expandedRuleID = rule.id
                } label: {
                  Image(systemName: "pencil")
                    .font(SubStoreTypography.icon(12))
                    .foregroundStyle(SubStorePalette.ink3)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("编辑正则"))

                Button {
                  rules.removeAll { $0.id == rule.id }
                } label: {
                  Image(systemName: "trash")
                    .font(SubStoreTypography.icon(12))
                    .foregroundStyle(SubStorePalette.danger)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("删除规则"))
              }
            }

            if let error = rule.syntaxError {
              Label(error, systemImage: "exclamationmark.triangle")
                .font(SubStoreTypography.pill)
                .foregroundStyle(SubStorePalette.danger)
            }
          }
          .padding(.vertical, 2)
        }
        .onMove { offsets, destination in
          rules.move(fromOffsets: offsets, toOffset: destination)
        }
      }
    } header: {
      FormCountedHeader(title: Text(verbatim: title), count: rules.count)
    } footer: {
      FormFootnoteMark {
        Text(verbatim: footnote)
      }
    }
  }

  private func rulePatternBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { rules.first { $0.id == id }?.pattern ?? "" },
      set: { newValue in
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].pattern = newValue
      }
    )
  }

  private func moveRule(at index: Int, offset: Int) {
    let target = index + offset
    guard rules.indices.contains(index), rules.indices.contains(target) else { return }
    rules.swapAt(index, target)
  }

  private func appendDraft() {
    guard !draftInput.isEmpty else { return }
    rules.append(RegexPatternRule(pattern: draftInput))
    draftInput = ""
  }
}

struct RegexRenameOperatorForm: View {
  @Binding var draft: RegexRenameOperatorDraft
  @State private var newExpr = ""
  @State private var newNow = ""
  @State private var expandedRuleID: UUID?

  private var newExprError: String? {
    RegexSyntaxChecker.validationMessage(for: newExpr)
  }

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 8) {
        RegexSafeTextField(
          placeholder: L10n.tr("匹配正则 (expr)，如 Hong\\s*Kong"),
          text: $newExpr,
          accessibilityIdentifier: "新增重命名匹配正则"
        )
        .frame(minHeight: 28)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
          SubStorePalette.subtle,
          in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )

        RegexSnippetBar { snippet in
          newExpr += snippet
        }

        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: L10n.tr("替换为 (now)，支持 $1 / $2 捕获组，留空表示删除"),
            text: $newNow,
            accessibilityIdentifier: "新增重命名替换文本"
          ) {
            appendRule()
          }
          .frame(minHeight: 28)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )

          Button {
            appendRule()
          } label: {
            Label(L10n.tr("添加"), systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .disabled(newExpr.isEmpty)
          .accessibilityIdentifier("添加重命名规则按钮")
        }

        if let newExprError {
          Label(newExprError, systemImage: "exclamationmark.triangle")
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.danger)
        }
      }
      .padding(.vertical, 2)
    } header: {
      Text(L10n.tr("添加重命名规则"))
    }

    Section {
      if draft.rules.isEmpty {
        Text(L10n.tr("暂无重命名规则，请在上方填写匹配正则与替换内容后添加。"))
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
          .padding(.vertical, 6)
      } else {
        ForEach(Array(draft.rules.enumerated()), id: \.element.id) { index, rule in
          let isEditing = expandedRuleID == rule.id
          VStack(alignment: .leading, spacing: 6) {
            if isEditing {
              VStack(alignment: .leading, spacing: 6) {
                RegexSafeTextField(
                  placeholder: L10n.tr("匹配正则 (expr)"),
                  text: ruleExprBinding(for: rule.id)
                )
                .frame(minHeight: 28)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                  SubStorePalette.subtle,
                  in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )

                HStack(spacing: 8) {
                  RegexSafeTextField(
                    placeholder: L10n.tr("替换为 (now)"),
                    text: ruleNowBinding(for: rule.id)
                  ) {
                    expandedRuleID = nil
                  }
                  .frame(minHeight: 28)
                  .padding(.horizontal, 8)
                  .padding(.vertical, 3)
                  .background(
                    SubStorePalette.subtle,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                  )
                  Button(L10n.tr("完成")) {
                    expandedRuleID = nil
                  }
                  .buttonStyle(.primary(.small))
                }
              }
            } else {
              HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                  .font(SubStoreTypography.icon(11))
                  .foregroundStyle(SubStorePalette.faint)

                Button {
                  expandedRuleID = rule.id
                } label: {
                  VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: rule.expr.isEmpty ? L10n.tr("(空正则)") : rule.expr)
                      .font(SubStoreTypography.code)
                      .foregroundStyle(SubStorePalette.ink)
                    HStack(spacing: 4) {
                      Image(systemName: "arrow.right")
                        .font(SubStoreTypography.icon(11, .semibold))
                        .foregroundStyle(SubStorePalette.control)
                      Text(verbatim: rule.now.isEmpty ? L10n.tr("(替换为空)") : rule.now)
                        .font(SubStoreTypography.code)
                        .foregroundStyle(
                          rule.now.isEmpty ? SubStorePalette.faint : SubStorePalette.ink2
                        )
                    }
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if draft.rules.count > 1 {
                  Button {
                    moveRule(at: index, offset: -1)
                  } label: {
                    Image(systemName: "arrow.up")
                      .font(SubStoreTypography.icon(11, .semibold))
                  }
                  .buttonStyle(.plain)
                  .disabled(index == 0)
                  .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)

                  Button {
                    moveRule(at: index, offset: 1)
                  } label: {
                    Image(systemName: "arrow.down")
                      .font(SubStoreTypography.icon(11, .semibold))
                  }
                  .buttonStyle(.plain)
                  .disabled(index == draft.rules.count - 1)
                  .foregroundStyle(
                    index == draft.rules.count - 1
                      ? SubStorePalette.disabled : SubStorePalette.ink3
                  )
                }

                Button {
                  expandedRuleID = rule.id
                } label: {
                  Image(systemName: "pencil")
                    .font(SubStoreTypography.icon(12))
                    .foregroundStyle(SubStorePalette.ink3)
                }
                .buttonStyle(.plain)

                Button {
                  draft.rules.removeAll { $0.id == rule.id }
                } label: {
                  Image(systemName: "trash")
                    .font(SubStoreTypography.icon(12))
                    .foregroundStyle(SubStorePalette.danger)
                }
                .buttonStyle(.plain)
              }
            }

            if let error = rule.syntaxError {
              Label(error, systemImage: "exclamationmark.triangle")
                .font(SubStoreTypography.pill)
                .foregroundStyle(SubStorePalette.danger)
            }
          }
          .padding(.vertical, 3)
        }
        .onMove { offsets, destination in
          draft.rules.move(fromOffsets: offsets, toOffset: destination)
        }
      }
    } header: {
      FormCountedHeader(title: Text(L10n.tr("重命名规则")), count: draft.rules.count)
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("按从上到下顺序依次执行替换；支持 $1 / $2 捕获组引用，单击任意行可直接编辑或拖拽调整顺序。"))
      }
    }
  }

  private func ruleExprBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { draft.rules.first { $0.id == id }?.expr ?? "" },
      set: { newValue in
        guard let index = draft.rules.firstIndex(where: { $0.id == id }) else { return }
        draft.rules[index].expr = newValue
      }
    )
  }

  private func ruleNowBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { draft.rules.first { $0.id == id }?.now ?? "" },
      set: { newValue in
        guard let index = draft.rules.firstIndex(where: { $0.id == id }) else { return }
        draft.rules[index].now = newValue
      }
    )
  }

  private func moveRule(at index: Int, offset: Int) {
    let target = index + offset
    guard draft.rules.indices.contains(index), draft.rules.indices.contains(target) else { return }
    draft.rules.swapAt(index, target)
  }

  private func appendRule() {
    guard !newExpr.isEmpty else { return }
    draft.rules.append(RegexRenameRule(expr: newExpr, now: newNow))
    newExpr = ""
    newNow = ""
  }
}

// MARK: - 10. Handle Duplicate Operator 表单（含实时命名效果预览卡）

struct HandleDuplicateOperatorForm: View {
  @Binding var draft: HandleDuplicateOperatorDraft
  @State private var customFieldInput = ""

  private var previewSamples: [String] {
    draft.previewRenamedSamples(baseName: L10n.tr("香港"), count: 3)
  }

  var body: some View {
    Section {
      SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 8) {
        ForEach(HandleDuplicateOperatorDraft.presetFields, id: \.self) { field in
          let selected = draft.fields.contains(field)
          SubStoreFilterChip(Text(verbatim: field), selected: selected) {
            toggleField(field)
          }
          .accessibilityIdentifier("去重字段芯片-\(field)")
        }
      }
      .padding(.vertical, 4)

      HStack(spacing: 8) {
        TextField(
          text: $customFieldInput,
          prompt: Text(L10n.tr("添加自定义字段名，如 cipher")).foregroundStyle(SubStorePalette.ink3)
        ) {
          Text(L10n.tr("自定义去重字段"))
        }
        .font(SubStoreTypography.code)
        .autocorrectionDisabled()
        .onSubmit { appendCustomField() }

        Button(L10n.tr("添加")) {
          appendCustomField()
        }
        .buttonStyle(.secondary(.small))
        .disabled(customFieldInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      if !draft.fields.isEmpty {
        ForEach(draft.fields, id: \.self) { field in
          HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.faint)
            Text(verbatim: field)
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStorePalette.ink)
            Spacer()
            if draft.fields.count > 1 {
              Button {
                draft.fields.removeAll { $0 == field }
              } label: {
                Image(systemName: "xmark.circle.fill")
                  .font(SubStoreTypography.icon(15))
                  .foregroundStyle(SubStorePalette.faint)
              }
              .buttonStyle(.plain)
            }
          }
        }
        .onMove { offsets, destination in
          draft.fields.move(fromOffsets: offsets, toOffset: destination)
        }
      }
    } header: {
      FormCountedHeader(title: Text(L10n.tr("去重依据字段")), count: draft.fields.count)
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("按所选字段组合判定节点是否重复；默认按 name（节点名称）去重。"))
      }
    }

    Section {
      SubStoreSegmented(
        selection: $draft.action,
        options: HandleDuplicateOperatorDraft.Action.allCases
      ) { action in
        Text(verbatim: action.title)
      }
      .formBareRow()
      .accessibilityIdentifier("去重处理方式分段")
    } header: {
      Text(L10n.tr("重复处理方式"))
    }

    if draft.action == .rename {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 6) {
            Image(systemName: "sparkles")
              .font(SubStoreTypography.icon(13, .semibold))
              .foregroundStyle(SubStorePalette.control)
            Text(L10n.tr("实时命名效果预览"))
              .font(SubStoreTypography.section)
              .foregroundStyle(SubStorePalette.ink2)
          }

          HStack(spacing: 6) {
            Text(L10n.tr("香港"))
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStorePalette.ink3)
            Image(systemName: "arrow.right")
              .font(SubStoreTypography.icon(11, .semibold))
              .foregroundStyle(SubStorePalette.faint)
            Text(verbatim: previewSamples.joined(separator: "  ·  "))
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(2)
          }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("去重实时预览卡")
      }

      Section {
        SubStoreSegmented(
          selection: $draft.position,
          options: HandleDuplicateOperatorDraft.Position.allCases
        ) { position in
          Text(verbatim: position.title)
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("去重序号位置分段")

        VStack(alignment: .leading, spacing: 8) {
          LabeledContent(L10n.tr("连接符")) {
            TextField(
              text: $draft.link,
              prompt: Text(L10n.tr("例如 - 或空格")).foregroundStyle(SubStorePalette.ink3)
            ) {
              Text(L10n.tr("连接符"))
            }
            .font(SubStoreTypography.code)
            .multilineTextAlignment(.trailing)
            .autocorrectionDisabled()
            .frame(maxWidth: 140)
            .accessibilityIdentifier("去重连接符输入")
          }

          SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(
              [
                ("-", L10n.tr("连字符 -")),
                (" ", L10n.tr("空格")),
                ("_", L10n.tr("下划线 _")),
                ("", L10n.tr("无连接符")),
              ],
              id: \.0
            ) { value, label in
              SubStoreFilterChip(Text(verbatim: label), selected: draft.link == value) {
                draft.link = value
              }
            }
          }
        }
        .padding(.vertical, 2)

        VStack(alignment: .leading, spacing: 8) {
          Text(L10n.tr("编号字符模板（空格分隔）"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
          TextField(
            text: $draft.template,
            prompt: Text("0 1 2 3 4 5 6 7 8 9").foregroundStyle(SubStorePalette.ink3)
          ) {
            Text(L10n.tr("编号字符模板"))
          }
          .font(SubStoreTypography.code)
          .autocorrectionDisabled()
          .accessibilityIdentifier("去重模板输入")

          SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(HandleDuplicateOperatorDraft.TemplatePreset.all) { preset in
              SubStoreFilterChip(
                Text(verbatim: preset.title),
                selected: draft.template == preset.value
              ) {
                draft.template = preset.value
              }
            }
          }
        }
        .padding(.vertical, 2)
      } header: {
        Text(L10n.tr("序号样式"))
      }
    }
  }

  private func toggleField(_ field: String) {
    if let idx = draft.fields.firstIndex(of: field) {
      if draft.fields.count > 1 {
        draft.fields.remove(at: idx)
      }
    } else {
      draft.fields.append(field)
    }
  }

  private func appendCustomField() {
    let trimmed = customFieldInput.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if !draft.fields.contains(trimmed) {
      draft.fields.append(trimmed)
    }
    customFieldInput = ""
  }
}

// MARK: - 11. Add Proxies From Subscription Operator 表单（按类型暂存 sourceName）

struct AddProxiesFromSubscriptionForm: View {
  @Environment(AppState.self) private var appState
  @Environment(ResourceSyncBus.self) private var syncBus

  @Binding var draft: AddProxiesFromSubscriptionDraft

  @State private var cachedNameByType: [AddProxiesFromSubscriptionDraft.SourceType: String] = [:]
  @State private var showsSourcePicker = false
  @State private var subscriptions: [Subscription] = []
  @State private var collections: [Collection] = []

  private var sourceGroups: [ResourceSourceGroup] {
    [
      ResourceSourceGroup(
        id: AddProxiesFromSubscriptionDraft.SourceType.subscription.rawValue,
        title: L10n.tr("单条订阅"),
        systemImage: "link",
        items: subscriptions.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
      ResourceSourceGroup(
        id: AddProxiesFromSubscriptionDraft.SourceType.collection.rawValue,
        title: L10n.tr("组合订阅"),
        systemImage: "square.stack.3d.up",
        items: collections.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
    ]
  }

  var body: some View {
    Section {
      SubStoreSegmented(
        selection: Binding(
          get: { draft.sourceType },
          set: { switchSourceType(to: $0) }
        ),
        options: AddProxiesFromSubscriptionDraft.SourceType.allCases
      ) { sourceType in
        Text(verbatim: sourceType.title)
      }
      .padding(.vertical, 2)
      .accessibilityIdentifier("合并节点来源类型分段")

      Button {
        showsSourcePicker = true
      } label: {
        FormChevronRow {
          VStack(alignment: .leading, spacing: 2) {
            Text(L10n.tr("选择%@", draft.sourceType.title))
              .foregroundStyle(SubStorePalette.ink)
            Text(
              verbatim: draft.sourceName.isEmpty
                ? L10n.tr("点击从现有列表中选择")
                : displayTitle(for: draft.sourceName)
            )
            .font(SubStoreTypography.facts)
            .foregroundStyle(
              draft.sourceName.isEmpty ? SubStorePalette.ink3 : SubStorePalette.control
            )
            .lineLimit(1)
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("打开订阅来源选择器")

      TextField(
        text: $draft.sourceName,
        prompt: Text(L10n.tr("或手动输入%@名称", draft.sourceType.title)).foregroundStyle(
          SubStorePalette.ink3)
      ) {
        Text(L10n.tr("手动输入来源名称"))
      }
      .autocorrectionDisabled()
      .accessibilityIdentifier("合并节点来源名称输入")
    } header: {
      Text(L10n.tr("节点来源"))
    } footer: {
      Text(L10n.tr("切换单条订阅与组合订阅时会自动暂存各自已选名称，切回不会丢失。"))
    }

    Section {
      Toggle(L10n.tr("包含客户端不支持的协议"), isOn: $draft.includeUnsupportedProxy)
        .toggleStyle(.soft)
        .accessibilityIdentifier("包含未支持协议开关")

      SubStoreSegmented(
        selection: $draft.position,
        options: AddProxiesFromSubscriptionDraft.Position.allCases
      ) { position in
        Text(verbatim: position.title)
      }
      .padding(.vertical, 2)
      .accessibilityIdentifier("合并节点插入位置分段")
    } header: {
      Text(L10n.tr("写入策略"))
    } footer: {
      Text(L10n.tr("控制将来源订阅的代理节点写入 Mihomo 配置 proxies 列表的方式。"))
    }
    .onAppear {
      cachedNameByType[draft.sourceType] = draft.sourceName
    }
    .onChange(of: draft.sourceName) { _, newValue in
      cachedNameByType[draft.sourceType] = newValue
    }
    .task(id: "\(appState.connectionContextID)-\(syncBus.subscriptionsRevision)") {
      await loadSources()
    }
    .sheet(isPresented: $showsSourcePicker) {
      ResourceSourcePickerSheet(
        title: L10n.tr("选择节点来源"),
        groups: sourceGroups,
        selection: ResourceSourceSelection(
          groupID: draft.sourceType.rawValue,
          itemID: draft.sourceName
        )
      ) { chosen in
        if let newType = AddProxiesFromSubscriptionDraft.SourceType(rawValue: chosen.groupID) {
          draft.sourceType = newType
        }
        draft.sourceName = chosen.itemID
        cachedNameByType[draft.sourceType] = chosen.itemID
      }
    }
  }

  private func switchSourceType(to next: AddProxiesFromSubscriptionDraft.SourceType) {
    guard next != draft.sourceType else { return }
    cachedNameByType[draft.sourceType] = draft.sourceName
    draft.sourceType = next
    draft.sourceName = cachedNameByType[next] ?? ""
  }

  private func displayTitle(for name: String) -> String {
    switch draft.sourceType {
    case .subscription:
      if let item = subscriptions.first(where: { $0.name == name }) {
        return item.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? item.name
      }
    case .collection:
      if let item = collections.first(where: { $0.name == name }) {
        return item.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? item.name
      }
    }
    return name
  }

  private func loadSources() async {
    guard let baseURL = appState.currentProfile?.baseURL else { return }
    let subService = SubscriptionService(client: appState.apiClient)
    let colService = CollectionService(client: appState.apiClient)
    async let subs = try? subService.list(baseURL: baseURL)
    async let cols = try? colService.list(baseURL: baseURL)
    subscriptions = await subs ?? []
    collections = await cols ?? []
  }
}
