import SwiftUI

/// 锚点弹出玻璃菜单卡（20pt 连续圆角）：
/// 设置 `maxHeight` 后，短内容通过 `ViewThatFits` 紧贴自然高度，超出上限时自动切为平滑滚动。
struct MenuCard<Content: View, Header: View, Footer: View>: View {
  let maxHeight: CGFloat?
  let scrollToID: AnyHashable?
  let content: Content
  let header: Header
  let footer: Footer

  private static var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.menuCard, style: .continuous)
  }

  init(
    maxHeight: CGFloat? = nil,
    scrollToID: AnyHashable? = nil,
    @ViewBuilder content: () -> Content,
    @ViewBuilder header: () -> Header,
    @ViewBuilder footer: () -> Footer
  ) {
    self.maxHeight = maxHeight
    self.scrollToID = scrollToID
    self.content = content()
    self.header = header()
    self.footer = footer()
  }

  private var hasHeader: Bool { Header.self != EmptyView.self }
  private var hasFooter: Bool { Footer.self != EmptyView.self }

  private var estimatedChromeHeight: CGFloat {
    (hasHeader ? 52 : 0) + (hasFooter ? 48 : 0)
  }

  var body: some View {
    cardBody
      .clipShape(Self.shape)
      .subStoreGlass(.surface, in: Self.shape)
  }

  @ViewBuilder
  private var cardBody: some View {
    if let maxHeight {
      let pinChrome =
        (hasHeader || hasFooter)
        && FloatingMenuLayout.keepsPinnedChrome(
          cardMaxHeight: maxHeight,
          fixedChromeHeight: estimatedChromeHeight
        )
      MenuMaxHeightCapLayout(maxHeight: maxHeight) {
        VStack(alignment: .leading, spacing: 0) {
          if pinChrome {
            if hasHeader { header }
            MenuAdaptiveScroll(scrollToID: scrollToID) { content }
            if hasFooter { footer }
          } else {
            MenuAdaptiveScroll(scrollToID: scrollToID) {
              if hasHeader { header }
              content
              if hasFooter { footer }
            }
          }
        }
        .padding(6)
      }
    } else {
      VStack(alignment: .leading, spacing: 0) {
        if hasHeader { header }
        content
        if hasFooter { footer }
      }
      .padding(6)
    }
  }
}

extension MenuCard where Header == EmptyView, Footer == EmptyView {
  init(
    maxHeight: CGFloat? = nil,
    scrollToID: AnyHashable? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.init(maxHeight: maxHeight, scrollToID: scrollToID, content: content) {
      EmptyView()
    } footer: {
      EmptyView()
    }
  }
}

extension MenuCard where Footer == EmptyView {
  init(
    maxHeight: CGFloat? = nil,
    scrollToID: AnyHashable? = nil,
    @ViewBuilder content: () -> Content,
    @ViewBuilder header: () -> Header
  ) {
    self.init(
      maxHeight: maxHeight,
      scrollToID: scrollToID,
      content: content,
      header: header
    ) {
      EmptyView()
    }
  }
}

extension MenuCard where Header == EmptyView {
  init(
    maxHeight: CGFloat? = nil,
    scrollToID: AnyHashable? = nil,
    @ViewBuilder content: () -> Content,
    @ViewBuilder footer: () -> Footer
  ) {
    self.init(maxHeight: maxHeight, scrollToID: scrollToID, content: content) {
      EmptyView()
    } footer: {
      footer()
    }
  }
}

/// 将子视图的建议高度与最终高度严格钳制在 `maxHeight` 内，确保 `ViewThatFits` 准确触发滚动切换。
struct MenuMaxHeightCapLayout: Layout {
  let maxHeight: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let child = subviews.first else { return .zero }
    let cap = max(0, maxHeight.isFinite ? maxHeight : 0)
    let cappedHeight = proposal.height.map { min($0, cap) } ?? cap
    let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: cappedHeight))
    return CGSize(width: size.width, height: min(size.height, cappedHeight))
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    guard let child = subviews.first else { return }
    child.place(
      at: bounds.origin,
      anchor: .topLeading,
      proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
    )
  }
}

/// 短内容自然贴合高度，超出上限后自动切入 `ScrollView` 并滚动到当前选中项。
struct MenuAdaptiveScroll<Content: View>: View {
  let scrollToID: AnyHashable?
  let content: Content

  init(scrollToID: AnyHashable? = nil, @ViewBuilder content: () -> Content) {
    self.scrollToID = scrollToID
    self.content = content()
  }

  var body: some View {
    ViewThatFits(in: .vertical) {
      VStack(alignment: .leading, spacing: 0) { content }
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) { content }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
          if let scrollToID {
            proxy.scrollTo(scrollToID, anchor: .center)
          }
        }
      }
    }
  }
}

// MARK: - 顶部安全区透传（供底部锚定菜单避让导航栏）

extension EnvironmentValues {
  @Entry var menuSafeTop: CGFloat? = nil
}

private struct ProvideMenuSafeTop: ViewModifier {
  @State private var safeTop: CGFloat?

  func body(content: Content) -> some View {
    content
      .environment(\.menuSafeTop, safeTop)
      .measureMenuSafeTop($safeTop)
  }
}

extension View {
  /// 测量视图顶部安全区全局 Y 坐标（变化小于 0.5pt 时忽略，避免滚动期间高频刷新）。
  func measureMenuSafeTop(_ safeTop: Binding<CGFloat?>) -> some View {
    background {
      Color.clear.onGeometryChange(for: CGFloat.self) { proxy in
        proxy.frame(in: .global).minY + proxy.safeAreaInsets.top
      } action: { next in
        if let current = safeTop.wrappedValue, abs(current - next) < 0.5 { return }
        safeTop.wrappedValue = next
      }
    }
  }

  /// 向子树注入当前页面顶部安全区边界 `\.menuSafeTop`。
  func provideMenuSafeTop() -> some View {
    modifier(ProvideMenuSafeTop())
  }
}

// MARK: - MenuCard 行元素

/// `MenuCard` 内部选项行：前置图标槽 + 主标题 + 可选尾部信息与选中勾选。
struct MenuRow<Lead: View, Trail: View>: View {
  let title: Text
  var selected = false
  var dimmed = false
  var tint: Color?
  @ViewBuilder var lead: Lead
  @ViewBuilder var trail: Trail

  init(
    title: Text,
    selected: Bool = false,
    dimmed: Bool = false,
    tint: Color? = nil,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder trail: () -> Trail
  ) {
    self.title = title
    self.selected = selected
    self.dimmed = dimmed
    self.tint = tint
    self.lead = lead()
    self.trail = trail()
  }

  var body: some View {
    HStack(spacing: 11) {
      if Lead.self != EmptyView.self {
        lead
          .foregroundStyle(tint ?? SubStorePalette.iconInk)
          .frame(width: SubStoreTypography.iconSpace(20))
      }

      title
        .font(SubStoreTypography.body.weight(selected ? .medium : .regular))
        .foregroundStyle(tint ?? SubStorePalette.ink)
        .lineLimit(1)

      Spacer(minLength: 12)

      if Trail.self != EmptyView.self {
        trail
          .font(SubStoreTypography.scaled(14.5, relativeTo: .subheadline))
          .foregroundStyle(SubStorePalette.ink3)
      }

      if selected {
        Image(systemName: "checkmark")
          .font(SubStoreTypography.icon(15, .semibold))
          .foregroundStyle(SubStorePalette.control)
      }
    }
    .opacity(dimmed ? 0.40 : 1)
    .padding(.horizontal, 12)
    .frame(minHeight: SubStoreMetrics.Size.minHitTarget)
    .background(
      selected ? SubStorePalette.hover : Color.clear,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.menuRow, style: .continuous)
    )
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

extension MenuRow where Trail == EmptyView {
  init(
    title: Text,
    selected: Bool = false,
    dimmed: Bool = false,
    tint: Color? = nil,
    @ViewBuilder lead: () -> Lead
  ) {
    self.init(
      title: title,
      selected: selected,
      dimmed: dimmed,
      tint: tint,
      lead: lead
    ) {
      EmptyView()
    }
  }
}

/// `MenuCard` 可点击操作行。
struct MenuButton<Lead: View, Trail: View>: View {
  let title: Text
  var selected = false
  var tint: Color?
  let action: () -> Void
  @ViewBuilder var lead: Lead
  @ViewBuilder var trail: Trail

  init(
    title: Text,
    selected: Bool = false,
    tint: Color? = nil,
    action: @escaping () -> Void,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder trail: () -> Trail
  ) {
    self.title = title
    self.selected = selected
    self.tint = tint
    self.action = action
    self.lead = lead()
    self.trail = trail()
  }

  var body: some View {
    Button(action: action) {
      MenuRow(title: title, selected: selected, tint: tint) {
        lead
      } trail: {
        trail
      }
    }
    .buttonStyle(MenuCardRowStyle())
  }
}

extension MenuButton where Trail == EmptyView {
  init(
    title: Text,
    selected: Bool = false,
    tint: Color? = nil,
    action: @escaping () -> Void,
    @ViewBuilder lead: () -> Lead
  ) {
    self.init(
      title: title,
      selected: selected,
      tint: tint,
      action: action,
      lead: lead
    ) {
      EmptyView()
    }
  }
}

/// `MenuCard` 行按压高亮按钮样式。
struct MenuCardRowStyle: ButtonStyle {
  var lifted = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        configuration.isPressed || lifted ? SubStorePalette.selected : Color.clear,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.menuRow, style: .continuous)
      )
      .opacity(isEnabled ? 1 : 0.45)
      .contentShape(Rectangle())
  }
}

/// `MenuCard` 分组标题。
struct MenuHead: View {
  let text: Text

  init(_ title: String) {
    self.text = Text(verbatim: title)
  }

  init(verbatim title: String) {
    self.text = Text(verbatim: title)
  }

  var body: some View {
    text
      .font(SubStoreTypography.pill)
      .foregroundStyle(SubStorePalette.ink3)
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 12)
      .padding(.top, 8)
      .padding(.bottom, 4)
      .accessibilityAddTraits(.isHeader)
  }
}

/// `MenuCard` 组间 0.5pt 分割线。
struct MenuRule: View {
  var body: some View {
    Rectangle()
      .fill(SubStorePalette.line)
      .frame(height: SubStoreMetrics.Size.hairline)
      .padding(.vertical, 6)
      .padding(.horizontal, 12)
  }
}

/// `MenuCard` 底部辅助说明文字。
struct MenuFoot: View {
  let text: Text

  init(_ title: String) {
    self.text = Text(verbatim: title)
  }

  init(verbatim text: String) {
    self.text = Text(verbatim: text)
  }

  var body: some View {
    text
      .font(SubStoreTypography.pill)
      .foregroundStyle(SubStorePalette.ink3)
      .lineLimit(1)
      .truncationMode(.middle)
      .padding(.horizontal, 12)
      .padding(.top, 3)
      .padding(.bottom, 5)
  }
}
