import SwiftUI

/// 自适应高度底部确认弹窗（包含主题区、说明区与确认/取消操作按钮组）。
/// - 使用 `.onGeometryChange(for: CGFloat.self)` 实测内容高度驱动 `.presentationDetents([.height(...)])`，附最小高度保护避免初帧塌陷。
/// - 4 层视觉结构：Heading 语义标题行 -> Subject 目标对象卡 -> Reason 风险说明条 -> AnswerButtons 自适应动作区。
struct SubStoreConfirmSheet: View {
  enum Tone: Sendable {
    /// 高危删除（淡红底 + 警示红图标）。
    case danger
    /// 提醒确认（暖橙底 + 品牌橙图标）。
    case attention

    var badgeBackground: Color {
      switch self {
      case .danger: SubStorePalette.dangerTint
      case .attention: SubStorePalette.attentionTint
      }
    }

    var badgeForeground: Color {
      switch self {
      case .danger: SubStorePalette.dangerStrong
      case .attention: SubStorePalette.attention
      }
    }
  }

  /// 目标对象展示卡信息（确保用户在执行前清楚确认待操作目标）。
  struct Subject: Sendable {
    let icon: String
    let name: String
    let meta: String?

    init(icon: String, name: String, meta: String? = nil) {
      self.icon = icon
      self.name = name
      self.meta = meta
    }
  }

  /// 动作按钮描述。
  @MainActor
  struct Action {
    let title: LocalizedStringKey
    let systemImage: String?
    let kind: SubStoreButtonStyle.Kind
    let accessibilityIdentifier: String?
    let handler: @MainActor () -> Void

    init(
      title: LocalizedStringKey,
      systemImage: String? = nil,
      kind: SubStoreButtonStyle.Kind,
      accessibilityIdentifier: String? = nil,
      handler: @MainActor @escaping () -> Void
    ) {
      self.title = title
      self.systemImage = systemImage
      self.kind = kind
      self.accessibilityIdentifier = accessibilityIdentifier
      self.handler = handler
    }
  }

  /// 底部动作区排布模式。
  @MainActor
  enum Layout {
    /// 二元确认：横向左「取消」+ 右确认钮，宽度不足时自动堆叠（确认在上、取消在下）。
    case binary(confirm: Action, cancelTitle: LocalizedStringKey = "取消")
    /// 三态选择（如「移到归档 / 永久删除 / 取消」）：前两项自适应并排或堆叠，下方配「取消」。
    case ternary(primary: Action, destructive: Action, cancelTitle: LocalizedStringKey = "取消")
  }

  let tone: Tone
  let headingIcon: String
  let title: LocalizedStringKey
  let subject: Subject?
  let reason: LocalizedStringKey?
  let isIrreversible: Bool
  let layout: Layout
  let onCancel: (@MainActor () -> Void)?

  @Environment(\.dismiss) private var dismiss
  @State private var hasTriggeredAction = false

  private static let postDismissActionDelay: Duration = .milliseconds(80)

  init(
    tone: Tone = .danger,
    headingIcon: String = "exclamationmark.triangle.fill",
    title: LocalizedStringKey,
    subject: Subject? = nil,
    reason: LocalizedStringKey? = nil,
    isIrreversible: Bool = true,
    layout: Layout,
    onCancel: (@MainActor () -> Void)? = nil
  ) {
    self.tone = tone
    self.headingIcon = headingIcon
    self.title = title
    self.subject = subject
    self.reason = reason
    self.isIrreversible = isIrreversible
    self.layout = layout
    self.onCancel = onCancel
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      headingRow

      if let subject {
        subjectCard(subject)
      }

      if let reason {
        reasonStrip(reason)
      }

      answerButtons
        .padding(.top, 4)
    }
    .padding(.horizontal, 20)
    .padding(.top, 22)
    .padding(.bottom, 18)
    .frame(minWidth: 380, idealWidth: 420, maxWidth: 460, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidCard, cornerRadius: 14)
  }

  // MARK: - 1. Heading 标题行

  private var headingRow: some View {
    HStack(spacing: 11) {
      Image(systemName: headingIcon)
        .font(SubStoreTypography.icon(15, .semibold))
        .foregroundStyle(tone.badgeForeground)
        .frame(
          width: SubStoreTypography.iconSpace(32),
          height: SubStoreTypography.iconSpace(32)
        )
        .background(tone.badgeBackground, in: Circle())
        .accessibilityHidden(true)

      Text(title)
        .font(SubStoreTypography.navTitle)
        .foregroundStyle(SubStorePalette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
    }
  }

  // MARK: - 2. Subject 目标对象卡

  private func subjectCard(_ subject: Subject) -> some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    return HStack(spacing: 11) {
      Image(systemName: subject.icon)
        .font(SubStoreTypography.icon(15, .medium))
        .foregroundStyle(SubStorePalette.ink2)
        .frame(
          width: SubStoreTypography.iconSpace(30),
          height: SubStoreTypography.iconSpace(30)
        )
        .background(SubStorePalette.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
        }
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: subject.name)
          .font(SubStoreTypography.body.weight(.medium))
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)

        if let meta = subject.meta, !meta.isEmpty {
          Text(verbatim: meta)
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(2)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(SubStorePalette.codeBlock, in: shape)
    .overlay {
      shape.strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 3. Reason 风险说明条

  private func reasonStrip(_ text: LocalizedStringKey) -> some View {
    HStack(alignment: .top, spacing: 10) {
      RoundedRectangle(cornerRadius: 1, style: .continuous)
        .fill(isIrreversible ? SubStorePalette.dangerStrong : SubStorePalette.line)
        .frame(width: 2)

      Text(text)
        .font(SubStoreTypography.facts)
        .foregroundStyle(SubStorePalette.ink2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - 4. AnswerButtons 动作按钮区

  @ViewBuilder
  private var answerButtons: some View {
    switch layout {
    case .binary(let confirm, let cancelTitle):
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          cancelButton(title: cancelTitle, singleLineIdeal: true)
          actionButton(confirm, singleLineIdeal: true)
        }
        VStack(spacing: 10) {
          actionButton(confirm, singleLineIdeal: false)
          cancelButton(title: cancelTitle, singleLineIdeal: false)
        }
      }

    case .ternary(let primary, let destructive, let cancelTitle):
      VStack(spacing: 10) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) {
            actionButton(primary, singleLineIdeal: true)
            actionButton(destructive, singleLineIdeal: true)
          }
          VStack(spacing: 10) {
            actionButton(primary, singleLineIdeal: false)
            actionButton(destructive, singleLineIdeal: false)
          }
        }
        cancelButton(title: cancelTitle, singleLineIdeal: false)
      }
    }
  }

  private func actionButton(_ action: Action, singleLineIdeal: Bool) -> some View {
    let handler = action.handler
    let button = Button {
      dismissAndSchedule(handler)
    } label: {
      Group {
        if let systemImage = action.systemImage {
          Label(action.title, systemImage: systemImage)
        } else {
          Text(action.title)
        }
      }
      .fixedSize(horizontal: singleLineIdeal, vertical: false)
    }
    .buttonStyle(SubStoreButtonStyle(kind: action.kind, size: .large, fill: true))

    return Group {
      if let id = action.accessibilityIdentifier {
        button.accessibilityIdentifier(id)
      } else {
        button
      }
    }
  }

  private func cancelButton(title: LocalizedStringKey, singleLineIdeal: Bool) -> some View {
    Button(role: .cancel) {
      dismissAndSchedule(onCancel)
    } label: {
      Text(title)
        .fixedSize(horizontal: singleLineIdeal, vertical: false)
    }
    .buttonStyle(.secondary(.large, fill: true))
  }

  /// 先触发 Sheet 退场，再于下一安全帧后异步派发动作，避免与 `dismiss()` 同帧竞争改写底层列表数据源。
  private func dismissAndSchedule(_ action: (@MainActor () -> Void)?) {
    guard !hasTriggeredAction else { return }
    hasTriggeredAction = true
    dismiss()
    guard let action else { return }
    let delay = Self.postDismissActionDelay
    Task { @MainActor in
      try? await Task.sleep(for: delay)
      action()
    }
  }
}

// MARK: - 语义工厂方法

extension SubStoreConfirmSheet {
  /// 三态资源删除弹窗（移到归档 / 永久删除 / 取消），适用于订阅、组合、文件、分享、同步产物。
  static func resourceDelete(
    title: LocalizedStringKey,
    subject: Subject,
    reason: LocalizedStringKey = "移到归档后可在归档回收站中随时恢复；永久删除无法撤销。",
    archiveTitle: LocalizedStringKey = "移到归档",
    deleteTitle: LocalizedStringKey = "永久删除",
    cancelTitle: LocalizedStringKey = "取消",
    onArchive: @MainActor @escaping () -> Void,
    onDelete: @MainActor @escaping () -> Void,
    onCancel: (@MainActor () -> Void)? = nil
  ) -> SubStoreConfirmSheet {
    SubStoreConfirmSheet(
      tone: .danger,
      headingIcon: "trash.fill",
      title: title,
      subject: subject,
      reason: reason,
      isIrreversible: true,
      layout: .ternary(
        primary: Action(
          title: archiveTitle,
          systemImage: "archivebox",
          kind: .primary,
          accessibilityIdentifier: "确认移到归档",
          handler: onArchive
        ),
        destructive: Action(
          title: deleteTitle,
          systemImage: "trash",
          kind: .danger,
          accessibilityIdentifier: "确认永久删除",
          handler: onDelete
        ),
        cancelTitle: cancelTitle
      ),
      onCancel: onCancel
    )
  }

  /// 二元高危删除确认弹窗（取消 / 确认删除），适用于删除后端、永久删除归档、清空回收站、移除处理器等。
  static func destructive(
    title: LocalizedStringKey,
    headingIcon: String = "trash.fill",
    subject: Subject? = nil,
    reason: LocalizedStringKey,
    confirmTitle: LocalizedStringKey = "确认删除",
    confirmIcon: String = "trash",
    cancelTitle: LocalizedStringKey = "取消",
    onConfirm: @MainActor @escaping () -> Void,
    onCancel: (@MainActor () -> Void)? = nil
  ) -> SubStoreConfirmSheet {
    SubStoreConfirmSheet(
      tone: .danger,
      headingIcon: headingIcon,
      title: title,
      subject: subject,
      reason: reason,
      isIrreversible: true,
      layout: .binary(
        confirm: Action(
          title: confirmTitle,
          systemImage: confirmIcon,
          kind: .danger,
          accessibilityIdentifier: "确认高危操作",
          handler: onConfirm
        ),
        cancelTitle: cancelTitle
      ),
      onCancel: onCancel
    )
  }

  /// 二元提醒确认弹窗（取消 / 确认动作），适用于归档恢复等非破坏性提醒场景。
  static func attentionConfirm(
    title: LocalizedStringKey,
    headingIcon: String = "arrow.uturn.backward.circle.fill",
    subject: Subject? = nil,
    reason: LocalizedStringKey,
    confirmTitle: LocalizedStringKey,
    confirmIcon: String? = nil,
    cancelTitle: LocalizedStringKey = "取消",
    onConfirm: @MainActor @escaping () -> Void,
    onCancel: (@MainActor () -> Void)? = nil
  ) -> SubStoreConfirmSheet {
    SubStoreConfirmSheet(
      tone: .attention,
      headingIcon: headingIcon,
      title: title,
      subject: subject,
      reason: reason,
      isIrreversible: false,
      layout: .binary(
        confirm: Action(
          title: confirmTitle,
          systemImage: confirmIcon,
          kind: .primary,
          accessibilityIdentifier: "确认提醒操作",
          handler: onConfirm
        ),
        cancelTitle: cancelTitle
      ),
      onCancel: onCancel
    )
  }
}
