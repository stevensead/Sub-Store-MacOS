import SwiftUI

// MARK: - 语义色调

/// `StatusPill`、`SubStoreBanner`、`SubStoreTile` 共享的语义色调。
enum SubStoreTone: CaseIterable, Sendable {
  case neutral
  case ok
  case warn
  case bad
  case attention
  case blue
  case violet

  var ink: Color {
    switch self {
    case .neutral: SubStorePalette.info
    case .ok: SubStorePalette.success
    case .warn: SubStorePalette.warning
    case .bad: SubStorePalette.danger
    case .attention: SubStorePalette.attention
    case .blue: SubStorePalette.primaryInk
    case .violet: SubStorePalette.violet
    }
  }

  var tint: Color {
    switch self {
    case .neutral: SubStorePalette.infoTint
    case .ok: SubStorePalette.successTint
    case .warn: SubStorePalette.warningTint
    case .bad: SubStorePalette.dangerTint
    case .attention: SubStorePalette.attentionTint
    case .blue: SubStorePalette.primaryBg
    case .violet: SubStorePalette.violetTint
    }
  }
}

// MARK: - StatusPill (22pt)

/// 22pt 状态胶囊（支持语义底色或 `outline` 0.5pt 细边框）。
struct StatusPill: View {
  let text: Text
  var tone: SubStoreTone = .neutral
  var systemImage: String?
  var outline = false

  init(
    _ text: Text,
    tone: SubStoreTone = .neutral,
    systemImage: String? = nil,
    outline: Bool = false
  ) {
    self.text = text
    self.tone = tone
    self.systemImage = systemImage
    self.outline = outline
  }

  init(
    _ key: LocalizedStringKey,
    tone: SubStoreTone = .neutral,
    systemImage: String? = nil,
    outline: Bool = false
  ) {
    self.init(Text(key), tone: tone, systemImage: systemImage, outline: outline)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.pill, style: .continuous)
    HStack(spacing: 4) {
      if let systemImage {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(12, .medium))
      }
      text.lineLimit(1)
    }
    .font(SubStoreTypography.pill)
    .foregroundStyle(outline ? SubStorePalette.ink2 : tone.ink)
    .padding(.horizontal, 8)
    .frame(minHeight: SubStoreMetrics.Size.pillMinHeight)
    .background {
      if outline {
        shape.strokeBorder(SubStorePalette.lineStrong, lineWidth: SubStoreMetrics.Size.hairline)
      } else {
        shape.fill(tone.tint)
      }
    }
    .fixedSize()
  }
}

// MARK: - KindTag (18pt)

/// 18pt 细边框协议/类型标签（如 `VLESS`、`Hysteria2`、`mihomo`、`JS`）。
struct KindTag: View {
  let text: Text
  var systemImage: String?

  init(_ text: Text, systemImage: String? = nil) {
    self.text = text
    self.systemImage = systemImage
  }

  init(_ key: LocalizedStringKey, systemImage: String? = nil) {
    self.init(Text(key), systemImage: systemImage)
  }

  init(verbatim title: String, systemImage: String? = nil) {
    self.init(Text(verbatim: title), systemImage: systemImage)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.tag, style: .continuous)
    HStack(spacing: 3) {
      if let systemImage {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(10, .medium))
      }
      text.lineLimit(1)
    }
    .font(SubStoreTypography.tag)
    .foregroundStyle(SubStorePalette.ink3)
    .padding(.horizontal, 5)
    .frame(minHeight: SubStoreMetrics.Size.tagMinHeight)
    .overlay {
      shape.strokeBorder(SubStorePalette.lineStrong, lineWidth: SubStoreMetrics.Size.hairline)
    }
    .fixedSize()
  }
}

// MARK: - SubStoreFilterChip

/// 筛选胶囊：未选中微灰下沉，选中反色 `inkFill / onFill`，外扩触控热区 >= 44pt。
struct SubStoreFilterChip: View {
  let title: Text
  var systemImage: String?
  let selected: Bool
  var large = false
  /// 置于微灰 `desk` 底色上时使用 `selected` 略深底色增强区分度。
  var desk = false
  let action: () -> Void

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  init(
    _ title: Text,
    systemImage: String? = nil,
    selected: Bool,
    large: Bool = false,
    desk: Bool = false,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.systemImage = systemImage
    self.selected = selected
    self.large = large
    self.desk = desk
    self.action = action
  }

  init(
    _ key: LocalizedStringKey,
    systemImage: String? = nil,
    selected: Bool,
    large: Bool = false,
    desk: Bool = false,
    action: @escaping () -> Void
  ) {
    self.init(
      Text(key),
      systemImage: systemImage,
      selected: selected,
      large: large,
      desk: desk,
      action: action
    )
  }

  init(
    verbatim title: String,
    systemImage: String? = nil,
    selected: Bool,
    large: Bool = false,
    desk: Bool = false,
    action: @escaping () -> Void
  ) {
    self.init(
      Text(verbatim: title),
      systemImage: systemImage,
      selected: selected,
      large: large,
      desk: desk,
      action: action
    )
  }

  var body: some View {
    let height: CGFloat = large ? 36 : 32
    let hitExpandY = max(0, (SubStoreMetrics.Size.minHitTarget - height) / 2)

    Button(action: action) {
      HStack(spacing: 5) {
        if let systemImage {
          Image(systemName: systemImage)
            .font(SubStoreTypography.icon(14, .medium))
        }
        title.lineLimit(1)
      }
      .font(SubStoreTypography.chip)
      .foregroundStyle(selected ? SubStorePalette.onFill : SubStorePalette.ink2)
      .padding(.horizontal, large ? 14 : 12)
      .frame(minHeight: height)
      .background {
        if selected {
          Capsule().fill(SubStorePalette.inkFill)
        } else if isPureLiquidGlass {
          Color.clear.subStoreThemedSurface(
            in: Capsule(),
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true,
            interactive: true
          )
        } else if desk {
          Capsule()
            .fill(SubStorePalette.card)
            .overlay {
              Capsule()
                .strokeBorder(SubStorePalette.lineStrong, lineWidth: SubStoreMetrics.Size.hairline)
            }
            .shadow(color: SubStorePalette.raiseContactShadow, radius: 1, y: 1)
        } else {
          Capsule()
            .fill(SubStorePalette.subtle)
            .overlay {
              Capsule()
                .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
            }
        }
      }
      .contentShape(Rectangle().inset(by: -hitExpandY))
    }
    .buttonStyle(.plain)
    .animation(reduceMotion ? nil : SubStoreMetrics.Motion.chipEaseOut, value: selected)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

// MARK: - SubStoreSegmented

/// 带 `matchedGeometryEffect` 平滑滑块的分段选择器，自动遵循减弱动态效果并带轻触觉反馈。
struct SubStoreSegmented<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [Value]
  var small = false
  var large = false
  var glass = false
  let label: (Value) -> Text

  @Namespace private var thumbNamespace
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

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
    small: Bool = false,
    large: Bool = false,
    glass: Bool = false,
    label: @escaping (Value) -> Text
  ) {
    _selection = selection
    self.options = options
    self.small = small
    self.large = large
    self.glass = glass
    self.label = label
  }

  var body: some View {
    let thumbRadius: CGFloat = glass ? 16 : SubStoreMetrics.Radius.segmentedThumb
    let compact = !glass && small && options.count >= 5
    let segmentHeight: CGFloat = small ? 28 : (large ? 36 : 32)
    let hitExpandY = max(0, (SubStoreMetrics.Size.minHitTarget - segmentHeight) / 2)

    HStack(spacing: 0) {
      ForEach(options, id: \.self) { option in
        let isSelected = option == selection
        Button {
          selection = option
        } label: {
          label(option)
            .font(
              small
                ? SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline)
                : (large
                  ? SubStoreTypography.scaled(14.5, .medium, relativeTo: .subheadline)
                  : SubStoreTypography.segmented)
            )
            .foregroundStyle(isSelected ? SubStorePalette.onFill : SubStorePalette.ink2)
            .lineLimit(1)
            .allowsTightening(true)
            .minimumScaleFactor(compact ? 0.72 : 0.80)
            .padding(.horizontal, glass ? 14 : (compact ? 4 : 6))
            .frame(maxWidth: glass ? nil : .infinity, minHeight: segmentHeight)
            .background {
              if isSelected {
                RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                  .fill(SubStorePalette.inkFill)
                  .shadow(color: SubStorePalette.segmentedShadow, radius: 1, y: 1)
                  .matchedGeometryEffect(id: "seg-thumb", in: thumbNamespace)
              }
            }
            .contentShape(Rectangle().inset(by: -hitExpandY))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(glass ? 3 : 2)
    .background {
      if glass {
        Color.clear.subStoreGlass(
          .surface,
          in: RoundedRectangle(cornerRadius: 19, style: .continuous)
        )
      } else if isPureLiquidGlass {
        let trackShape = RoundedRectangle(
          cornerRadius: SubStoreMetrics.Radius.segmentedTrack,
          style: .continuous
        )
        Color.clear.subStoreThemedSurface(
          in: trackShape,
          solidFill: SubStorePalette.solidCard,
          isMainSheet: false,
          allowsNativeGlass: true
        )
      } else {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.segmentedTrack, style: .continuous)
          .fill(SubStorePalette.subtle)
      }
    }
    .animation(reduceMotion ? nil : SubStoreMetrics.Motion.segmentedSnappy, value: selection)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
  }
}

// MARK: - SubStoreBanner

/// 语义色提示横幅（14pt 连续圆角）。
struct SubStoreBanner<Content: View>: View {
  var tone: SubStoreTone?
  var systemImage: String?
  @ViewBuilder var content: Content

  init(
    tone: SubStoreTone? = nil,
    systemImage: String? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.tone = tone
    self.systemImage = systemImage
    self.content = content()
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      if let systemImage {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(16, .medium))
      }
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(SubStoreTypography.banner)
    .foregroundStyle(tone?.ink ?? SubStorePalette.ink2)
    .padding(.horizontal, 13)
    .padding(.vertical, 11)
    .background(
      tone?.tint ?? SubStorePalette.subtle,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.banner, style: .continuous)
    )
    .accessibilityElement(children: .combine)
  }
}

// MARK: - SubStoreSearchField (38pt 双态)

/// 38pt 搜索输入框（下沉 `subtle`/`desk` 或抬升 `raised` 发丝白卡双态）。
struct SubStoreSearchField: View {
  let prompt: Text
  @Binding var text: String
  /// 抬升白卡样式（适合置于微灰 `desk` 背景中）。
  var raised = false
  /// 置于微灰 `desk` 背景中的下沉态（使用 `selected` 略深底色）。
  var desk = false

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  init(
    _ prompt: LocalizedStringKey,
    text: Binding<String>,
    raised: Bool = false,
    desk: Bool = false
  ) {
    self.prompt = Text(prompt)
    _text = text
    self.raised = raised
    self.desk = desk
  }

  var body: some View {
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.searchField, style: .continuous)
    HStack(spacing: 7) {
      Image(systemName: "magnifyingglass")
        .font(SubStoreTypography.icon(15, .medium))
        .foregroundStyle(SubStorePalette.ink3)

      TextField(text: $text, prompt: prompt.foregroundStyle(SubStorePalette.ink3)) {
        prompt
      }
      .font(SubStoreTypography.body)
      .foregroundStyle(SubStorePalette.ink)
      .textFieldStyle(.plain)
      .autocorrectionDisabled()

      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(SubStoreTypography.icon(15))
            .foregroundStyle(SubStorePalette.faint)
            .frame(minWidth: 28, minHeight: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("清除搜索")
      }
    }
    .padding(.horizontal, 11)
    .frame(minHeight: SubStoreMetrics.Size.searchFieldHeight)
    .background {
      if isPureLiquidGlass {
        Color.clear.subStoreThemedSurface(
          in: shape,
          solidFill: SubStorePalette.solidCard,
          isMainSheet: false,
          allowsNativeGlass: true
        )
      } else if raised {
        Color.clear.raised(.card, in: shape)
      } else {
        shape.fill(desk ? SubStorePalette.selected : SubStorePalette.subtle)
      }
    }
  }
}

// MARK: - TabHello & EmptyStateCard

/// Tab 根页内容区 26pt 大标题与副文。
struct TabHello<Sub: View>: View {
  let title: Text
  var horizontalPadding: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal
  @ViewBuilder var sub: Sub

  init(
    _ key: LocalizedStringKey,
    horizontalPadding: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal,
    @ViewBuilder sub: () -> Sub
  ) {
    self.title = Text(key)
    self.horizontalPadding = horizontalPadding
    self.sub = sub()
  }

  init(
    verbatim title: String,
    horizontalPadding: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal,
    @ViewBuilder sub: () -> Sub
  ) {
    self.title = Text(verbatim: title)
    self.horizontalPadding = horizontalPadding
    self.sub = sub()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      title
        .font(SubStoreTypography.hello)
        .foregroundStyle(SubStorePalette.ink)
        .lineLimit(2)
        .accessibilityAddTraits(.isHeader)
      if Sub.self != EmptyView.self {
        sub
          .font(SubStoreTypography.compactRow)
          .foregroundStyle(SubStorePalette.ink2)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, horizontalPadding)
    .padding(.top, 8)
  }
}

extension TabHello where Sub == EmptyView {
  init(
    _ key: LocalizedStringKey,
    horizontalPadding: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal
  ) {
    self.init(key, horizontalPadding: horizontalPadding) { EmptyView() }
  }

  init(
    verbatim title: String,
    horizontalPadding: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal
  ) {
    self.init(verbatim: title, horizontalPadding: horizontalPadding) { EmptyView() }
  }
}

/// 带主 CTA 按钮的统一空状态卡片，替代枯燥无引导的纯文字空状态。
struct EmptyStateCard: View {
  let systemImage: String
  let title: LocalizedStringKey
  let message: LocalizedStringKey
  var tone: SubStoreTone? = nil
  var actionTitle: LocalizedStringKey?
  var actionSystemImage: String?
  var action: (() -> Void)?

  var body: some View {
    VStack(spacing: 12) {
      SubStoreTile(systemImage: systemImage, tone: tone, size: .large)

      VStack(spacing: 4) {
        Text(title)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .multilineTextAlignment(.center)
        Text(message)
          .font(SubStoreTypography.banner)
          .foregroundStyle(SubStorePalette.ink2)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let actionTitle, let action {
        Button(action: action) {
          if let actionSystemImage {
            Label(actionTitle, systemImage: actionSystemImage)
          } else {
            Text(actionTitle)
          }
        }
        .buttonStyle(.primary(.regular))
        .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 24)
    .padding(.vertical, 28)
    .subStoreCard(padding: 0)
  }
}

// MARK: - SubStoreTile & Card Modifier

/// 圆角图标砖（`.tiny` 22 / `.small` 28 / `.regular` 40 / `.large` 56 / `.xlarge` 64）。
struct SubStoreTile: View {
  enum Size: Sendable {
    case tiny
    case small
    case regular
    case large
    case xlarge

    var side: CGFloat {
      switch self {
      case .tiny: 22
      case .small: 28
      case .regular: 40
      case .large: 56
      case .xlarge: 64
      }
    }

    var radius: CGFloat {
      switch self {
      case .tiny: SubStoreMetrics.Radius.tinyTile
      case .small: SubStoreMetrics.Radius.smallTile
      case .regular: SubStoreMetrics.Radius.regularTile
      case .large: SubStoreMetrics.Radius.largeButton
      case .xlarge: 17
      }
    }
  }

  let systemImage: String
  var tone: SubStoreTone?
  var size: Size = .regular
  var white = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
    Image(systemName: systemImage)
      .font(SubStoreTypography.icon(size.side * 0.44, .medium))
      .foregroundStyle(tone?.ink ?? SubStorePalette.ink2)
      .frame(width: size.side, height: size.side)
      .background {
        if white {
          Color.clear.raised(.card, in: shape)
        } else {
          shape
            .fill(tone?.tint ?? SubStorePalette.subtle)
            .overlay {
              shape.strokeBorder(
                SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
            }
        }
      }
  }
}

extension View {
  /// 通用圆角白卡 / 下沉灰卡 / 注意态橙环卡。
  func subStoreCard(
    padding: CGFloat? = 14,
    sunk: Bool = false,
    attention: Bool = false,
    radius: CGFloat = SubStoreMetrics.Radius.card
  ) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return self.padding(padding ?? 0)
      .background {
        if sunk {
          shape.fill(SubStorePalette.subtle)
        } else {
          Color.clear.raised(.card, in: shape)
        }
      }
      .overlay {
        if attention {
          shape.strokeBorder(SubStorePalette.attentionRing, lineWidth: 1)
        }
      }
  }
}
