import SwiftUI

/// 统一桌面白底细边框下拉选择控件：
/// 白底 `SubStorePalette.card` + `0.5pt` `SubStorePalette.line` 描边 + `8pt .continuous` 圆角
/// + `30pt` 固定高度 + `13pt` 深炭黑字 + 右侧细线 `chevron.down`，彻底替代原生系统蓝菜单胶囊。
struct SubStoreMenuSelect<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [Value]
  var placeholder: String? = nil
  var minWidth: CGFloat? = nil
  var maxWidth: CGFloat? = nil
  var fillsWidth: Bool = false
  let label: (Value) -> String

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var isHovered = false

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  init(
    selection: Binding<Value>,
    options: [Value],
    placeholder: String? = nil,
    minWidth: CGFloat? = nil,
    maxWidth: CGFloat? = nil,
    fillsWidth: Bool = false,
    label: @escaping (Value) -> String
  ) {
    _selection = selection
    self.options = options
    self.placeholder = placeholder
    self.minWidth = minWidth
    self.maxWidth = maxWidth
    self.fillsWidth = fillsWidth
    self.label = label
  }

  private var displayTitle: String {
    let raw = label(selection)
    if raw.isEmpty, let placeholder {
      return placeholder
    }
    return raw
  }

  private var isShowingPlaceholder: Bool {
    label(selection).isEmpty && placeholder != nil
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Menu {
      ForEach(options, id: \.self) { option in
        Button {
          selection = option
        } label: {
          if selection == option {
            Label(label(option), systemImage: "checkmark")
          } else {
            Text(verbatim: label(option))
          }
        }
      }
    } label: {
      HStack(spacing: 8) {
        Text(verbatim: displayTitle)
          .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
          .foregroundStyle(
            !isEnabled
              ? SubStorePalette.disabled
              : (isShowingPlaceholder ? SubStorePalette.ink3 : SubStorePalette.ink)
          )
          .lineLimit(1)
          .truncationMode(.tail)

        if fillsWidth {
          Spacer(minLength: 4)
        }

        Image(systemName: "chevron.down")
          .font(SubStoreTypography.icon(10.5, .medium))
          .foregroundStyle(isEnabled ? SubStorePalette.ink3 : SubStorePalette.disabled)
      }
      .padding(.horizontal, 10)
      .frame(
        minWidth: minWidth,
        maxWidth: fillsWidth ? (maxWidth ?? .infinity) : maxWidth,
        minHeight: SubStoreMetrics.Size.menuSelectHeight,
        maxHeight: SubStoreMetrics.Size.menuSelectHeight
      )
      .background {
        if isPureLiquidGlass {
          Color.clear.subStoreThemedSurface(
            in: shape,
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true,
            interactive: true
          )
        } else {
          ZStack {
            shape.fill(SubStorePalette.card)
            if isHovered && isEnabled {
              shape.fill(SubStorePalette.hover)
            }
          }
        }
      }
      .overlay {
        if !isPureLiquidGlass {
          shape.strokeBorder(
            isHovered && isEnabled ? SubStorePalette.lineStrong : SubStorePalette.line,
            lineWidth: SubStoreMetrics.Size.hairline
          )
        }
      }
      .contentShape(shape)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize(horizontal: !fillsWidth && maxWidth == nil, vertical: true)
    .onHover { hovering in
      isHovered = hovering
    }
    .accessibilityValue(Text(verbatim: displayTitle))
  }
}

/// 表单标准下拉选择行：左侧标题/自定义标签 + 右侧对齐的 `SubStoreMenuSelect`。
struct SubStoreMenuSelectRow<Value: Hashable, LabelView: View>: View {
  @Binding var selection: Value
  let options: [Value]
  var placeholder: String? = nil
  var minWidth: CGFloat? = nil
  var maxWidth: CGFloat? = 240
  let optionLabel: (Value) -> String
  @ViewBuilder var titleView: LabelView

  init(
    selection: Binding<Value>,
    options: [Value],
    placeholder: String? = nil,
    minWidth: CGFloat? = nil,
    maxWidth: CGFloat? = 240,
    optionLabel: @escaping (Value) -> String,
    @ViewBuilder titleView: () -> LabelView
  ) {
    _selection = selection
    self.options = options
    self.placeholder = placeholder
    self.minWidth = minWidth
    self.maxWidth = maxWidth
    self.optionLabel = optionLabel
    self.titleView = titleView()
  }

  var body: some View {
    HStack(spacing: 12) {
      titleView
        .frame(maxWidth: .infinity, alignment: .leading)
      SubStoreMenuSelect(
        selection: $selection,
        options: options,
        placeholder: placeholder,
        minWidth: minWidth,
        maxWidth: maxWidth,
        label: optionLabel
      )
      .fixedSize(horizontal: true, vertical: false)
      .layoutPriority(1)
    }
  }
}

extension SubStoreMenuSelectRow where LabelView == AnyView {
  init(
    _ title: LocalizedStringKey,
    note: String? = nil,
    selection: Binding<Value>,
    options: [Value],
    placeholder: String? = nil,
    minWidth: CGFloat? = nil,
    maxWidth: CGFloat? = 240,
    optionLabel: @escaping (Value) -> String
  ) {
    self.init(
      selection: selection,
      options: options,
      placeholder: placeholder,
      minWidth: minWidth,
      maxWidth: maxWidth,
      optionLabel: optionLabel
    ) {
      AnyView(
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .foregroundStyle(SubStorePalette.ink)
          if let note, !note.isEmpty {
            Text(verbatim: note)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
          }
        }
      )
    }
  }
}
