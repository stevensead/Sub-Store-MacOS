import SwiftUI

/// 双栏设置右侧内容页统一标题头（`22pt semibold` 大标题 + `13pt ink3` 一句副标题）。
struct MacSettingsPageHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(verbatim: title)
        .font(SubStoreTypography.scaled(22, .semibold, relativeTo: .title2))
        .foregroundStyle(SubStorePalette.ink)
        .tracking(-0.2)

      if !subtitle.isEmpty {
        Text(verbatim: subtitle)
          .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
          .foregroundStyle(SubStorePalette.ink3)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.bottom, 20)
  }
}

/// 统一设置分组白卡容器：
/// - 可选 `12.5pt medium ink3` 分组头与尾部辅助说明；
/// - 实体 `12pt .continuous` 圆角卡片（`SubStorePalette.card` + `0.5pt line` 描边）；
/// - 内部子视图间自动插入 `0.5pt lineSubtle` 发丝分割线（绝不溢出卡片边框）。
struct MacSettingsGroup<Content: View>: View {
  var title: String?
  var trailingHeader: String?
  var footnote: String?
  @ViewBuilder var content: Content

  init(
    _ title: String? = nil,
    trailingHeader: String? = nil,
    footnote: String? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.trailingHeader = trailingHeader
    self.footnote = footnote
    self.content = content()
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.formGroup, style: .continuous)

    VStack(alignment: .leading, spacing: 8) {
      if let title, !title.isEmpty {
        HStack(spacing: 6) {
          Text(verbatim: title)
            .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink3)
          Spacer(minLength: 4)
          if let trailingHeader, !trailingHeader.isEmpty {
            Text(verbatim: trailingHeader)
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.faint)
          }
        }
        .accessibilityAddTraits(.isHeader)
      }

      VStack(spacing: 0) {
        Group(subviews: content) { subviews in
          let items = SubStoreSubviewIdentity.identifiedSubviews(from: subviews)
          ForEach(items) { item in
            if item.index > 0 {
              Rectangle()
                .fill(SubStorePalette.lineSubtle)
                .frame(height: SubStoreMetrics.Size.hairline)
                .padding(.horizontal, 14)
            }
            item.subview
          }
        }
      }
      .subStoreThemedSurface(
        in: shape,
        solidFill: SubStorePalette.solidCard,
        isMainSheet: false,
        allowsNativeGlass: true
      )

      if let footnote, !footnote.isEmpty {
        Text(verbatim: footnote)
          .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
          .foregroundStyle(SubStorePalette.ink3)
          .lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// 标准设置行：左侧双行标题/说明 + 右侧对齐控件；支持搜索命中时柔和高亮。
struct MacSettingsRow<Trailing: View>: View {
  let itemID: String?
  let title: String
  var description: String?
  var highlighted: Bool = false
  @ViewBuilder var trailing: Trailing

  init(
    id itemID: String? = nil,
    title: String,
    description: String? = nil,
    highlighted: Bool = false,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.itemID = itemID
    self.title = title
    self.description = description
    self.highlighted = highlighted
    self.trailing = trailing()
  }

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(SubStoreTypography.scaled(13.5, .medium, relativeTo: .body))
          .foregroundStyle(SubStorePalette.ink)
          .fixedSize(horizontal: false, vertical: true)

        if let description, !description.isEmpty {
          Text(verbatim: description)
            .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink3)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

      trailing
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
    .background(highlighted ? SubStorePalette.controlTint : Color.clear)
    .overlay(alignment: .leading) {
      if highlighted {
        Rectangle()
          .fill(SubStorePalette.control)
          .frame(width: 2.5)
      }
    }
    .optionalScrollID(itemID)
  }
}

extension View {
  /// 仅当提供非空标识时附加显式 `.id(_:)`，避免多个未传 `id:` 的设置行共享同一 `Optional<String>.none` 引发 SwiftUI ID 碰撞。
  @ViewBuilder
  fileprivate func optionalScrollID(_ id: String?) -> some View {
    if let id, !id.isEmpty {
      self.id(id)
    } else {
      self
    }
  }
}

/// 统一设置行文本输入框（30pt 固定高、8pt 圆角、白底细边框，与 `SubStoreMenuSelect` 完全对齐）。
struct MacSettingsInputField: View {
  let placeholder: String
  @Binding var text: String
  var isSecure: Bool = false
  var isMonospaced: Bool = false
  var alignment: TextAlignment = .leading
  var width: CGFloat = 240

  @FocusState private var isFocused: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Group {
      if isSecure {
        SecureField(placeholder, text: $text)
      } else {
        TextField(placeholder, text: $text)
      }
    }
    .textFieldStyle(.plain)
    .autocorrectionDisabled()
    .multilineTextAlignment(alignment)
    .font(
      isMonospaced
        ? SubStoreTypography.mono(12.5, relativeTo: .subheadline)
        : SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline)
    )
    .monospacedDigit()
    .foregroundStyle(SubStorePalette.ink)
    .focused($isFocused)
    .padding(.horizontal, 10)
    .frame(width: width, height: SubStoreMetrics.Size.menuSelectHeight)
    .background(SubStorePalette.app, in: shape)
    .overlay {
      shape.strokeBorder(
        isFocused ? SubStorePalette.control.opacity(0.65) : SubStorePalette.line,
        lineWidth: isFocused ? 1 : SubStoreMetrics.Size.hairline
      )
    }
  }
}

/// 远端设置页底部保存操作条（贴合设置页内宽，左状态提示 + 右保存主钮）。
struct MacSettingsActionFooter: View {
  let statusText: String
  var isWarning: Bool = false
  let buttonTitle: String
  var isSubmitting: Bool = false
  var isDisabled: Bool = false
  var accessibilityIdentifier: String?
  let action: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Text(verbatim: statusText)
        .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
        .foregroundStyle(isWarning ? SubStorePalette.warning : SubStorePalette.ink3)

      Spacer(minLength: 8)

      Button(action: action) {
        if isSubmitting {
          HStack(spacing: 6) {
            ProgressView()
              .controlSize(.small)
              .scaleEffect(0.75)
            Text(L10n.tr("保存中…"))
          }
        } else {
          Label(buttonTitle, systemImage: "checkmark")
        }
      }
      .buttonStyle(.primary(.small))
      .fixedSize()
      .layoutPriority(1)
      .disabled(isDisabled || isSubmitting)
      .accessibilityIdentifier(accessibilityIdentifier ?? buttonTitle)
    }
    .padding(.top, 4)
  }
}
