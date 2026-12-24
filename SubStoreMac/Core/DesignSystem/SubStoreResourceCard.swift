import SwiftUI

/// 桌面端四大资源卡片严格固定高度契约（单 pass 布局，杜绝 `maxHeight: .infinity` + `Spacer` 多轮回填）：
nonisolated enum SubStoreResourceCardHeight {
  static let subscription: CGFloat = 118
  static let file: CGFloat = 98
  static let artifact: CGFloat = 102
  static let share: CGFloat = 112
  static let footer: CGFloat = 35
  static let reorderBannerExtra: CGFloat = 16
}

/// Sub-Store 桌面端方案 A 三段结构资源卡片容器（承载订阅、文件、同步产物与公开分享四大模块）：
/// - `12pt .continuous` 连续圆角、`0.5pt SubStorePalette.line` 清晰发丝描边、零常态 `.shadow`、零 `GeometryReader`；
/// - 严格固定高度单 pass 布局（彻底移除 `.frame(maxHeight: .infinity)` 与 `Spacer(minLength: 0)`）；
/// - 彻底移除整卡外层 `.clipShape` 离屏遮罩：上下两片贴合圆角底色（`UnevenRoundedRectangle`）+ 外框 `strokeBorder`，
///   开启进度底色时仅轻裁切主体背景层本身，绝不裁切文字与按钮子树；
/// - 底部微浅操作槽 `card-footer`（`0.5pt lineSubtle` 顶分割线 + `#FAFAFB` / `#19191D` 微浅底）承载由网格层离散档位驱动的单套按钮组；
/// - 开启拖拽排序模式时展示轻量虚线边框与顶角抓手提示，默认浏览态零追踪区与拖拽开销。
struct SubStoreResourceCard<
  Background: View,
  Header: View,
  BodyContent: View,
  Footer: View
>: View {
  var fixedHeight: CGFloat = SubStoreResourceCardHeight.subscription
  var clipsCardBackground: Bool = false
  var isSelected: Bool = false
  var isReordering: Bool = false
  var isDropTargeted: Bool = false
  var onPrimaryTap: (() -> Void)?
  var primaryTapAccessibilityLabel: String?
  @ViewBuilder var cardBackground: () -> Background
  @ViewBuilder var header: () -> Header
  @ViewBuilder var bodyContent: () -> BodyContent
  @ViewBuilder var footer: () -> Footer

  init(
    fixedHeight: CGFloat = SubStoreResourceCardHeight.subscription,
    clipsCardBackground: Bool = false,
    isSelected: Bool = false,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onPrimaryTap: (() -> Void)? = nil,
    primaryTapAccessibilityLabel: String? = nil,
    @ViewBuilder cardBackground: @escaping () -> Background,
    @ViewBuilder header: @escaping () -> Header,
    @ViewBuilder bodyContent: @escaping () -> BodyContent,
    @ViewBuilder footer: @escaping () -> Footer
  ) {
    self.fixedHeight = fixedHeight
    self.clipsCardBackground = clipsCardBackground
    self.isSelected = isSelected
    self.isReordering = isReordering
    self.isDropTargeted = isDropTargeted
    self.onPrimaryTap = onPrimaryTap
    self.primaryTapAccessibilityLabel = primaryTapAccessibilityLabel
    self.cardBackground = cardBackground
    self.header = header
    self.bodyContent = bodyContent
    self.footer = footer
  }

  private var hasFooter: Bool {
    Footer.self != EmptyView.self
  }

  private var resolvedTotalHeight: CGFloat {
    isReordering ? fixedHeight + SubStoreResourceCardHeight.reorderBannerExtra : fixedHeight
  }

  private var mainSectionHeight: CGFloat {
    hasFooter
      ? max(44, resolvedTotalHeight - SubStoreResourceCardHeight.footer) : resolvedTotalHeight
  }

  private var cardShape: RoundedRectangle {
    RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.resourceCard, style: .continuous)
  }

  private var mainSectionShape: UnevenRoundedRectangle {
    let radius = SubStoreMetrics.Radius.resourceCard
    return UnevenRoundedRectangle(
      topLeadingRadius: radius,
      bottomLeadingRadius: hasFooter ? 0 : radius,
      bottomTrailingRadius: hasFooter ? 0 : radius,
      topTrailingRadius: radius,
      style: .continuous
    )
  }

  private var footerSectionShape: UnevenRoundedRectangle {
    let radius = SubStoreMetrics.Radius.resourceCard
    return UnevenRoundedRectangle(
      topLeadingRadius: 0,
      bottomLeadingRadius: radius,
      bottomTrailingRadius: radius,
      topTrailingRadius: 0,
      style: .continuous
    )
  }

  private var borderColor: Color {
    if isDropTargeted || isSelected {
      return SubStorePalette.control
    }
    if isReordering {
      return SubStorePalette.control.opacity(0.42)
    }
    return SubStorePalette.line
  }

  private var borderWidth: CGFloat {
    if isDropTargeted {
      return 1.5
    }
    if isSelected || isReordering {
      return 1
    }
    return SubStoreMetrics.Size.hairline
  }

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  var body: some View {
    VStack(spacing: 0) {
      mainBodySection
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: mainSectionHeight, alignment: .topLeading)
        .background {
          mainBackgroundLayer
        }

      if hasFooter {
        VStack(spacing: 0) {
          Rectangle()
            .fill(SubStorePalette.lineSubtle)
            .frame(height: SubStoreMetrics.Size.hairline)

          footer()
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: SubStoreResourceCardHeight.footer - SubStoreMetrics.Size.hairline)
            .disabled(isReordering)
            .allowsHitTesting(!isReordering)
            .opacity(isReordering ? 0.42 : 1)
        }
        .frame(height: SubStoreResourceCardHeight.footer)
        .background(
          isPureLiquidGlass
            ? (colorScheme == .dark ? Color.black.opacity(0.10) : Color.white.opacity(0.14))
            : SubStorePalette.cardFooter,
          in: footerSectionShape
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .frame(height: resolvedTotalHeight, alignment: .topLeading)
    .subStoreThemedSurface(
      in: cardShape,
      solidFill: Color.clear,
      isMainSheet: false,
      allowsNativeGlass: isPureLiquidGlass
    )
    .overlay {
      if isDropTargeted {
        cardShape.strokeBorder(
          SubStorePalette.control,
          style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
        )
        .allowsHitTesting(false)
      } else if isReordering {
        cardShape.strokeBorder(
          borderColor,
          style: StrokeStyle(lineWidth: 1, dash: [4, 3])
        )
        .allowsHitTesting(false)
      } else if !isPureLiquidGlass {
        cardShape.strokeBorder(borderColor, lineWidth: borderWidth)
          .allowsHitTesting(false)
      }
    }
  }

  @ViewBuilder
  private var mainBackgroundLayer: some View {
    if Background.self == Color.self {
      ZStack {
        if !isPureLiquidGlass {
          mainSectionShape.fill(SubStorePalette.card)
        }
        if isSelected || isDropTargeted {
          mainSectionShape.fill(SubStorePalette.controlTint)
        }
      }
    } else if clipsCardBackground {
      ZStack {
        cardBackground()
          .clipShape(mainSectionShape)
        if isSelected || isDropTargeted {
          mainSectionShape.fill(SubStorePalette.controlTint)
        }
      }
    } else {
      ZStack {
        if !isPureLiquidGlass {
          mainSectionShape.fill(SubStorePalette.card)
        }
        if isSelected || isDropTargeted {
          mainSectionShape.fill(SubStorePalette.controlTint)
        }
      }
    }
  }

  @ViewBuilder
  private var mainBodySection: some View {
    let content = VStack(alignment: .leading, spacing: 7) {
      if isReordering {
        HStack(spacing: 5) {
          Image(systemName: "line.3.horizontal")
            .font(SubStoreTypography.icon(10, .semibold))
            .foregroundStyle(SubStorePalette.control)
          Text(L10n.tr("按住拖动排序"))
            .font(SubStoreTypography.scaled(10.5, .medium, relativeTo: .caption2))
            .foregroundStyle(SubStorePalette.control)
          Spacer(minLength: 0)
        }
        .frame(height: 12)
      }

      header()
        .disabled(isReordering)
        .allowsHitTesting(!isReordering)

      if BodyContent.self != EmptyView.self {
        bodyContent()
          .disabled(isReordering)
          .allowsHitTesting(!isReordering)
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 10)
    .padding(.bottom, 8)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .frame(height: mainSectionHeight, alignment: .topLeading)
    .contentShape(Rectangle())

    if let onPrimaryTap, !isReordering {
      content
        .onTapGesture(perform: onPrimaryTap)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(primaryTapAccessibilityLabel ?? "")
    } else {
      content
    }
  }
}

extension SubStoreResourceCard where Background == Color {
  init(
    fixedHeight: CGFloat = SubStoreResourceCardHeight.subscription,
    isSelected: Bool = false,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onPrimaryTap: (() -> Void)? = nil,
    primaryTapAccessibilityLabel: String? = nil,
    @ViewBuilder header: @escaping () -> Header,
    @ViewBuilder bodyContent: @escaping () -> BodyContent,
    @ViewBuilder footer: @escaping () -> Footer
  ) {
    self.init(
      fixedHeight: fixedHeight,
      clipsCardBackground: false,
      isSelected: isSelected,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onPrimaryTap,
      primaryTapAccessibilityLabel: primaryTapAccessibilityLabel,
      cardBackground: { SubStorePalette.card },
      header: header,
      bodyContent: bodyContent,
      footer: footer
    )
  }
}

extension SubStoreResourceCard where Footer == EmptyView {
  init(
    fixedHeight: CGFloat = SubStoreResourceCardHeight.subscription,
    clipsCardBackground: Bool = false,
    isSelected: Bool = false,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onPrimaryTap: (() -> Void)? = nil,
    primaryTapAccessibilityLabel: String? = nil,
    @ViewBuilder cardBackground: @escaping () -> Background,
    @ViewBuilder header: @escaping () -> Header,
    @ViewBuilder bodyContent: @escaping () -> BodyContent
  ) {
    self.init(
      fixedHeight: fixedHeight,
      clipsCardBackground: clipsCardBackground,
      isSelected: isSelected,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onPrimaryTap,
      primaryTapAccessibilityLabel: primaryTapAccessibilityLabel,
      cardBackground: cardBackground,
      header: header,
      bodyContent: bodyContent,
      footer: { EmptyView() }
    )
  }
}

extension SubStoreResourceCard where Background == Color, Footer == EmptyView {
  init(
    fixedHeight: CGFloat = SubStoreResourceCardHeight.subscription,
    isSelected: Bool = false,
    isReordering: Bool = false,
    isDropTargeted: Bool = false,
    onPrimaryTap: (() -> Void)? = nil,
    primaryTapAccessibilityLabel: String? = nil,
    @ViewBuilder header: @escaping () -> Header,
    @ViewBuilder bodyContent: @escaping () -> BodyContent
  ) {
    self.init(
      fixedHeight: fixedHeight,
      clipsCardBackground: false,
      isSelected: isSelected,
      isReordering: isReordering,
      isDropTargeted: isDropTargeted,
      onPrimaryTap: onPrimaryTap,
      primaryTapAccessibilityLabel: primaryTapAccessibilityLabel,
      cardBackground: { SubStorePalette.card },
      header: header,
      bodyContent: bodyContent,
      footer: { EmptyView() }
    )
  }
}

/// 卡片拖拽排序局部槽位容器：
/// - 默认浏览态（`canReorder == false`）直接透传内容，完全不注册 `.draggable` / `.dropDestination`，消灭大列表 AppKit 拖拽追踪开销；
/// - 仅在用户主动点开「排序」模式且未处于筛选/搜索态时启用，且将 `isDropTargeted` 隔离在单张卡片内。
struct DraggableResourceCardSlot<Content: View>: View {
  let dragPayload: String
  let canReorder: Bool
  let onDropItems: ([String]) -> Bool
  @ViewBuilder let content: (_ isDropTargeted: Bool) -> Content

  @State private var isDropTargeted = false

  @ViewBuilder
  var body: some View {
    if canReorder {
      content(isDropTargeted)
        .draggable(dragPayload)
        .dropDestination(for: String.self) { items, _ in
          isDropTargeted = false
          return onDropItems(items)
        } isTargeted: { targeted in
          if isDropTargeted != targeted {
            isDropTargeted = targeted
          }
        }
    } else {
      content(false)
    }
  }
}

/// 方案 A 卡片微浅底槽操作按钮（高 `25pt`、零独立 `.onHover` 追踪区、轻量原生 `ButtonStyle`）：
/// - `.primary`：轻盈淡蓝主动作（如「导出」「编辑」「立即同步」）；
/// - `.secondary`：常规清透次动作，按压柔和反馈；
/// - `title == nil` 时以紧凑纯图标模式渲染（供 `ViewThatFits` 窄档无截断回落）。
struct ResourceCardFooterButton: View {
  enum Style: Sendable {
    case primary
    case secondary
  }

  let title: String?
  let systemImage: String
  var style: Style = .secondary
  var helpText: String
  var accessibilityLabelText: String
  var isBusy: Bool = false
  var accessibilityIdentifierValue: String?
  let action: () -> Void

  init(
    _ title: String?,
    systemImage: String,
    style: Style = .secondary,
    helpText: String? = nil,
    accessibilityLabelText: String? = nil,
    isBusy: Bool = false,
    accessibilityIdentifierValue: String? = nil,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.systemImage = systemImage
    self.style = style
    self.helpText = helpText ?? title ?? ""
    self.accessibilityLabelText = accessibilityLabelText ?? title ?? helpText ?? ""
    self.isBusy = isBusy
    self.accessibilityIdentifierValue = accessibilityIdentifierValue
    self.action = action
  }

  var body: some View {
    let base = Button(action: action) {
      HStack(spacing: 4) {
        if isBusy {
          ProgressView()
            .controlSize(.mini)
            .frame(width: 11, height: 11)
        } else {
          Image(systemName: systemImage)
            .font(SubStoreTypography.icon(11.5, style == .primary ? .medium : .regular))
        }
        if let title, !title.isEmpty {
          Text(verbatim: title)
            .font(
              SubStoreTypography.scaled(
                11.5,
                style == .primary ? .medium : .regular,
                relativeTo: .caption
              )
            )
            .lineLimit(1)
        }
      }
      .padding(.horizontal, title == nil ? 7 : 8)
      .frame(minWidth: title == nil ? 26 : nil, minHeight: 25, maxHeight: 25)
    }
    .buttonStyle(ResourceCardFooterButtonStyle(style: style))
    .fixedSize()
    .accessibilityLabel(Text(verbatim: accessibilityLabelText))
    .accessibilityIdentifier(accessibilityIdentifierValue ?? "")

    // 仅无文字纯图标模式挂接 AppKit Tooltip，避免 73 张卡片生成 300+ 个隐藏 NSView Tooltip 追踪宿主
    if title == nil, !helpText.isEmpty {
      base.help(helpText)
    } else {
      base
    }
  }
}

private struct ResourceCardFooterButtonStyle: ButtonStyle {
  let style: ResourceCardFooterButton.Style
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    configuration.label
      .foregroundStyle(foregroundColor(isPressed: configuration.isPressed))
      .background {
        switch style {
        case .primary:
          shape
            .fill(SubStorePalette.primaryBg)
            .strokeBorder(
              SubStorePalette.primaryBorder,
              lineWidth: SubStoreMetrics.Size.hairline
            )
        case .secondary:
          if configuration.isPressed {
            shape.fill(SubStorePalette.hover)
          }
        }
      }
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.76 : (isEnabled ? 1 : 0.45))
  }

  private func foregroundColor(isPressed: Bool) -> Color {
    switch style {
    case .primary:
      SubStorePalette.primaryInk
    case .secondary:
      isPressed ? SubStorePalette.ink : SubStorePalette.ink2
    }
  }
}

/// 筛选栏右侧轻量「排序 / 完成排序」模式开关按钮（默认关闭拖拽追踪器，按需开启）。
struct MacReorderToggleButton: View {
  @Binding var isReordering: Bool
  var isDisabled: Bool = false

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    Button {
      isReordering.toggle()
    } label: {
      HStack(spacing: 4) {
        Image(systemName: isReordering ? "checkmark" : "arrow.up.arrow.down")
          .font(SubStoreTypography.icon(11.5, .medium))
        Text(isReordering ? L10n.tr("完成排序") : L10n.tr("排序"))
          .font(SubStoreTypography.scaled(12, .medium, relativeTo: .caption))
          .lineLimit(1)
      }
      .foregroundStyle(isReordering ? SubStorePalette.primaryInk : SubStorePalette.ink2)
      .padding(.horizontal, 9)
      .frame(height: 26)
      .background {
        if isReordering {
          shape.fill(SubStorePalette.primaryBg)
        } else if isPureLiquidGlass {
          Color.clear.subStoreThemedSurface(
            in: shape,
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true,
            interactive: true
          )
        } else {
          shape.fill(SubStorePalette.card)
        }
      }
      .overlay {
        if isReordering {
          shape.strokeBorder(
            SubStorePalette.control.opacity(0.35),
            lineWidth: SubStoreMetrics.Size.hairline
          )
        } else if !isPureLiquidGlass {
          shape.strokeBorder(
            SubStorePalette.line,
            lineWidth: SubStoreMetrics.Size.hairline
          )
        }
      }
      .contentShape(shape)
      .opacity(isDisabled ? 0.45 : 1)
    }
    .buttonStyle(.plain)
    .fixedSize()
    .disabled(isDisabled)
    .help(isReordering ? L10n.tr("退出拖拽排序模式") : L10n.tr("开启卡片拖拽排序模式"))
    .accessibilityIdentifier("列表排序模式开关")
  }
}

/// 资源卡片微型快捷按钮（保留给次级界面兼容）。
struct ResourceCardIconButton: View {
  let systemImage: String
  let accessibilityLabelText: String
  var helpText: String
  var isBusy: Bool = false
  var accessibilityIdentifierValue: String?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      if isBusy {
        ProgressView()
          .controlSize(.mini)
          .frame(width: 12, height: 12)
      } else {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(11.5, .medium))
      }
    }
    .buttonStyle(ResourceCardIconButtonStyle())
    .help(helpText)
    .accessibilityLabel(Text(verbatim: accessibilityLabelText))
    .accessibilityIdentifier(accessibilityIdentifierValue ?? "")
  }
}

private struct ResourceCardIconButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    configuration.label
      .foregroundStyle(configuration.isPressed ? SubStorePalette.ink : SubStorePalette.ink3)
      .frame(width: 24, height: 24)
      .background(configuration.isPressed ? SubStorePalette.hover : Color.clear, in: shape)
      .contentShape(shape)
      .opacity(isEnabled ? 1 : 0.45)
  }
}
