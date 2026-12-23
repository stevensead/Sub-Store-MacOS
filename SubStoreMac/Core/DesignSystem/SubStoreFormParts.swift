import SwiftUI

// MARK: - 表单密度与容器环境值

/// 分组表单行密度：`.regular`（42pt，标准设置与编辑器）与 `.compact`（38pt，信息密集页）。
enum FormDensity: Sendable {
  case regular
  case compact

  var minHeight: CGFloat {
    self == .regular
      ? SubStoreMetrics.Size.formRegularRowHeight
      : SubStoreMetrics.Size.formCompactRowHeight
  }

  var padding: CGFloat { self == .regular ? 10 : 8 }

  var font: Font {
    self == .regular ? SubStoreTypography.body : SubStoreTypography.compactRow
  }
}

extension EnvironmentValues {
  @Entry var formDensity = FormDensity.regular
  /// 表单行左侧图标是否预留 30pt 宽槽位（承载自定义资源图标/徽章）。
  @Entry var formWideIcons = false
}

extension ContainerValues {
  @Entry var formBare = false
  @Entry var formBareTop: CGFloat = 0
  @Entry var formBareBottom: CGFloat = 0
  @Entry var formRowInsets: EdgeInsets?
  @Entry var formRowFill: Color?
  @Entry var formFootnote = false
}

/// 标记置于卡片下方渲染的分组脚注。
struct FormFootnoteMark<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      content
    }
    .containerValue(\.formFootnote, true)
  }
}

// MARK: - View 便捷修饰符

extension View {
  /// Grouped Desk 风格表单页：微灰底 + 发丝白卡 + 窗口标题。
  func formPage(
    _ title: Text,
    density: FormDensity = .regular,
    wideIcons: Bool = false,
    bottomMargin: CGFloat = 32
  ) -> some View {
    deskForm(density, wideIcons: wideIcons, bottomMargin: bottomMargin)
      .navigationTitle(title)
  }

  /// 带副标题的 Grouped Desk 表单页。
  func formPage(
    _ title: Text,
    subtitle: Text,
    density: FormDensity = .regular,
    wideIcons: Bool = false,
    bottomMargin: CGFloat = 32
  ) -> some View {
    deskForm(density, wideIcons: wideIcons, bottomMargin: bottomMargin)
      .subStoreNavigationTitle(title, subtitle: subtitle)
  }

  /// 将 `Form` 渲染为微灰工作台 + 发丝圆角白卡风格。
  func deskForm(
    _ density: FormDensity = .regular,
    wideIcons: Bool = false,
    bottomMargin: CGFloat = 32
  ) -> some View {
    formStyle(DeskFormStyle(bottomMargin: bottomMargin))
      .scrollContentBackground(.hidden)
      .background(SubStorePalette.desk.ignoresSafeArea())
      .subStoreScrollEdgeSoftBottom()
      .labelStyle(FormRowLabelStyle())
      .labeledContentStyle(FormValueStyle())
      .environment(\.formDensity, density)
      .environment(\.formWideIcons, wideIcons)
  }

  /// 裸露在微灰工作台上的独立行（无白卡包裹，与实体卡片严格对齐左右边界，可指定额外上下留白）。
  func formBareRow(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .containerValue(\.formBare, true)
      .containerValue(\.formBareTop, top)
      .containerValue(\.formBareBottom, bottom)
  }

  /// 覆盖单行在卡片内的自定义内边距。
  func formRowInsets(_ insets: EdgeInsets) -> some View {
    containerValue(\.formRowInsets, insets)
  }

  /// 覆盖单行在卡片内的浅色高亮底色（如警告提示行）。
  func formRowFill(_ fill: Color) -> some View {
    containerValue(\.formRowFill, fill)
  }
}

// MARK: - DeskFormStyle 与实体圆角卡片容器

/// 桌面分组表单样式：基于 `ScrollView` + `VStack` + 真正实体 12pt 圆角卡片，
/// 彻底消除 `List` 切片导致的分隔线越界、高度截断与右侧对齐偏移。
struct DeskFormStyle: FormStyle {
  var bottomMargin: CGFloat = 32

  func makeBody(configuration: Configuration) -> some View {
    DeskFormList(content: configuration.content, bottomMargin: bottomMargin)
  }
}

private struct DeskFormList<Content: View>: View {
  let content: Content
  let bottomMargin: CGFloat

  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 18) {
        Group(sections: content) { sections in
          ForEach(sections) { section in
            DeskFormSectionView(section: section)
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.formHorizontalMargin)
      .padding(.top, 16)
      .padding(.bottom, max(16, bottomMargin))
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollContentBackground(.hidden)
    .subStoreScrollEdgeSoftBottom()
  }
}

private struct DeskFormSectionView: View {
  let section: SectionConfiguration

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !section.header.isEmpty {
        FormSectionLabel { section.header }
          .padding(.bottom, SubStoreMetrics.Spacing.formSectionBottom)
      }

      DeskFormSectionBody(rows: section.content)

      if !section.footer.isEmpty {
        FormFootnote { section.footer }
          .padding(.top, SubStoreMetrics.Spacing.formFootnoteTop)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// 分组标题（12.5pt `.medium`，左对齐卡片左边缘，严禁自动全大写）。
struct FormSectionLabel<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    HStack(spacing: 6) {
      content
    }
    .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
    .foregroundStyle(SubStorePalette.ink3)
    .textCase(nil)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityAddTraits(.isHeader)
  }
}

/// 分组脚注（左对齐卡片左边缘，12.5pt `SubStorePalette.ink3`）。
struct FormFootnote<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      content
    }
    .font(SubStoreTypography.footnote)
    .foregroundStyle(SubStorePalette.ink3)
    .lineSpacing(2)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private enum DeskFormSegment {
  case card([Subview])
  case bare(Subview)
  case footnote(Subview)
}

/// 为 `SubviewsCollection` 或 `[Subview]` 构造严格唯一且稳定的行标识序列：
/// - 正常情况下每个子视图拥有独立的 `Subview.ID`，`occurrence` 恒为 `0`，条件行动态插删不会导致兄弟行状态错位；
/// - 即使极端场景下存在重复 `Subview.ID`（如显式重复 `.id(...)` 或跨 macOS/SwiftUI 运行时行为差异），
///   通过 `(baseID, occurrence)` 复合键兜底，杜绝 `ForEach` ID 碰撞与后续行被复用渲染为前一行副本。
enum SubStoreSubviewIdentity {
  struct OccurrenceKey<BaseID: Hashable>: Hashable {
    let baseID: BaseID
    let occurrence: Int
  }

  struct IdentifiedSubview: Identifiable {
    let id: OccurrenceKey<Subview.ID>
    let index: Int
    let subview: Subview
  }

  static func uniqueKeys<ID: Hashable>(for rawIDs: [ID]) -> [OccurrenceKey<ID>] {
    var seenCounts: [ID: Int] = [:]
    seenCounts.reserveCapacity(rawIDs.count)
    return rawIDs.map { rawID in
      let occurrence = seenCounts[rawID, default: 0]
      seenCounts[rawID] = occurrence + 1
      return OccurrenceKey(baseID: rawID, occurrence: occurrence)
    }
  }

  static func identifiedSubviews<S: Sequence>(from subviews: S) -> [IdentifiedSubview]
  where S.Element == Subview {
    let array = Array(subviews)
    let keys = uniqueKeys(for: array.map(\.id))
    return zip(array.indices, zip(keys, array)).map { index, pair in
      IdentifiedSubview(id: pair.0, index: index, subview: pair.1)
    }
  }
}

private struct DeskFormSectionBody: View {
  let rows: SubviewsCollection
  @Environment(\.formDensity) private var density

  private var segments: [DeskFormSegment] {
    var result: [DeskFormSegment] = []
    var currentCard: [Subview] = []

    func flushCard() {
      guard !currentCard.isEmpty else { return }
      result.append(.card(currentCard))
      currentCard.removeAll(keepingCapacity: true)
    }

    for row in rows {
      if row.containerValues.formFootnote {
        flushCard()
        result.append(.footnote(row))
      } else if row.containerValues.formBare {
        flushCard()
        result.append(.bare(row))
      } else {
        currentCard.append(row)
      }
    }
    flushCard()
    return result
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
        switch segment {
        case .card(let groupRows):
          DeskFormCardGroup(rows: groupRows, density: density)
        case .bare(let row):
          row
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, row.containerValues.formBareTop)
            .padding(.bottom, row.containerValues.formBareBottom)
        case .footnote(let row):
          FormFootnote { row }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// 真正的实体圆角卡片容器：统一 `12pt .continuous` 圆角 + `0.5pt` 外描边 + 严格内置的 `0.5pt` 行间发丝分割线。
private struct DeskFormCardGroup: View {
  let rows: [Subview]
  let density: FormDensity

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.formGroup, style: .continuous)
    let horizontalPad = SubStoreMetrics.Spacing.formCardInnerHorizontal

    VStack(spacing: 0) {
      let items = SubStoreSubviewIdentity.identifiedSubviews(from: rows)
      ForEach(items) { item in
        let row = item.subview
        if item.index > 0 {
          Rectangle()
            .fill(SubStorePalette.lineSubtle)
            .frame(height: SubStoreMetrics.Size.hairline)
            .padding(.horizontal, horizontalPad)
        }

        let insets =
          row.containerValues.formRowInsets
          ?? EdgeInsets(
            top: density.padding,
            leading: horizontalPad,
            bottom: density.padding,
            trailing: horizontalPad
          )

        row
          .font(density.font)
          .frame(
            maxWidth: .infinity,
            minHeight: max(0, density.minHeight - insets.top - insets.bottom),
            alignment: .leading
          )
          .padding(insets)
          .background(row.containerValues.formRowFill ?? Color.clear)
      }
    }
    .subStoreThemedSurface(
      in: shape,
      solidFill: SubStorePalette.solidCard,
      isMainSheet: false,
      allowsNativeGlass: true
    )
  }
}

/// 独立非表单列表卡片单行背景（供新建类型弹窗、节点信息面板等独立容器使用）。
struct FormCardSlice: View {
  let first: Bool
  let last: Bool
  var fill: Color?

  var body: some View {
    let radius = SubStoreMetrics.Radius.formGroup
    let shape = UnevenRoundedRectangle(
      topLeadingRadius: first ? radius : 0,
      bottomLeadingRadius: last ? radius : 0,
      bottomTrailingRadius: last ? radius : 0,
      topTrailingRadius: first ? radius : 0,
      style: .continuous
    )
    Color.clear
      .raised(.card, in: shape)
      .overlay {
        if let fill {
          shape.fill(fill)
        }
      }
      .padding(.top, first ? 0 : -1)
      .padding(.bottom, last ? 0 : -1)
      .mask {
        Rectangle()
          .padding(.horizontal, -4)
          .padding(.top, first ? -4 : 0)
          .padding(.bottom, last ? -4 : 0)
      }
  }
}

// MARK: - 表单行与常用行组件

/// 标准表单行：自动响应 `formDensity`（regular 50pt / compact 46pt），支持左侧图标、标题/副文与右侧值。
struct FormRow<Lead: View, Trail: View>: View {
  let title: Text
  var note: Text?
  @Environment(\.formWideIcons) private var wide
  @ViewBuilder var lead: Lead
  @ViewBuilder var trail: Trail

  init(
    title: Text,
    note: Text? = nil,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder trail: () -> Trail
  ) {
    self.title = title
    self.note = note
    self.lead = lead()
    self.trail = trail()
  }

  var body: some View {
    HStack(spacing: SubStoreMetrics.Spacing.rowIconGap) {
      if Lead.self != EmptyView.self {
        lead
          .foregroundStyle(SubStorePalette.iconInk)
          .frame(width: wide ? 30 : 22, alignment: .center)
      }

      VStack(alignment: .leading, spacing: 1) {
        title
          .foregroundStyle(SubStorePalette.ink)
        if let note {
          note
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
      }
      .layoutPriority(1)

      Spacer(minLength: 12)

      if Trail.self != EmptyView.self {
        trail
          .font(SubStoreTypography.formValue)
          .foregroundStyle(SubStorePalette.ink2)
          .lineLimit(1)
      }
    }
    .contentShape(Rectangle())
  }
}

extension FormRow where Lead == EmptyView {
  init(
    _ title: String,
    note: Text? = nil,
    @ViewBuilder trail: () -> Trail
  ) {
    self.init(title: Text(verbatim: title), note: note, lead: { EmptyView() }, trail: trail)
  }
}

extension FormRow where Lead == Image, Trail == EmptyView {
  init(
    _ title: String,
    systemImage: String,
    note: Text? = nil
  ) {
    self.init(
      title: Text(verbatim: title),
      note: note,
      lead: { Image(systemName: systemImage) },
      trail: { EmptyView() }
    )
  }
}

extension FormRow where Lead == Image {
  init(
    _ title: String,
    systemImage: String,
    note: Text? = nil,
    @ViewBuilder trail: () -> Trail
  ) {
    self.init(
      title: Text(verbatim: title),
      note: note,
      lead: { Image(systemName: systemImage) },
      trail: trail
    )
  }
}

/// 表单行标准 `LabelStyle`：20pt 线框图标槽（上限受控）+ 12pt 间距 + 对齐分割线。
struct FormRowLabelStyle: LabelStyle {
  @Environment(\.formWideIcons) private var wide

  func makeBody(configuration: Configuration) -> some View {
    let side = SubStoreTypography.iconSpace(20)
    HStack(spacing: SubStoreMetrics.Spacing.rowIconGap) {
      configuration.icon
        .foregroundStyle(SubStorePalette.iconInk)
        .font(SubStoreTypography.icon(18, .medium))
        .frame(width: side, height: side)
        .padding(.horizontal, wide ? 5 : 1)
      configuration.title
    }
  }
}

/// 表单右侧值标准 `LabeledContentStyle`：15pt 次文字色右对齐。
struct FormValueStyle: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 0) {
      configuration.label.layoutPriority(1)
      Spacer(minLength: 12)
      configuration.content
        .font(SubStoreTypography.formValue)
        .foregroundStyle(SubStorePalette.ink2)
        .lineLimit(1)
    }
  }
}

/// 带计数尾标的表单分组标题。
struct FormCountedHeader: View {
  let title: Text
  let count: Int

  var body: some View {
    HStack(spacing: 6) {
      title
      Text(count, format: .number)
        .monospacedDigit()
        .fontWeight(.regular)
        .foregroundStyle(SubStorePalette.faint)
    }
    .accessibilityElement(children: .combine)
  }
}

/// 单选勾选行。
struct FormChoiceRow: View {
  let title: Text
  var note: Text?
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack {
        VStack(alignment: .leading, spacing: 1) {
          title.foregroundStyle(SubStorePalette.ink)
          if let note {
            note.font(SubStoreTypography.facts).foregroundStyle(SubStorePalette.ink3)
          }
        }
        Spacer(minLength: 12)
        if selected {
          Image(systemName: "checkmark")
            .font(SubStoreTypography.icon(15, .semibold))
            .foregroundStyle(SubStorePalette.control)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// 单选圆环行（可选展开附属区域）。
struct FormRadioRow<Extra: View>: View {
  let title: Text
  var note: Text?
  let selected: Bool
  let action: () -> Void
  @ViewBuilder var extra: Extra

  init(
    title: Text,
    note: Text? = nil,
    selected: Bool,
    action: @escaping () -> Void,
    @ViewBuilder extra: () -> Extra
  ) {
    self.title = title
    self.note = note
    self.selected = selected
    self.action = action
    self.extra = extra()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button(action: action) {
        HStack(alignment: .top, spacing: SubStoreMetrics.Spacing.rowIconGap) {
          Circle()
            .fill(selected ? SubStorePalette.control : Color.clear)
            .overlay {
              if selected {
                Circle().fill(SubStorePalette.onAccent).frame(width: 8, height: 8)
              } else {
                Circle().strokeBorder(SubStorePalette.lineStrong, lineWidth: 1.5)
              }
            }
            .frame(width: 20, height: 20)
            .padding(.top, 1)

          VStack(alignment: .leading, spacing: 1) {
            title.foregroundStyle(SubStorePalette.ink)
            if let note {
              note.font(SubStoreTypography.facts).foregroundStyle(SubStorePalette.ink3)
            }
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(selected ? .isSelected : [])

      if selected, Extra.self != EmptyView.self {
        extra.padding(.leading, 32)
      }
    }
    .padding(.vertical, 2)
  }
}

extension FormRadioRow where Extra == EmptyView {
  init(title: Text, note: Text? = nil, selected: Bool, action: @escaping () -> Void) {
    self.init(title: title, note: note, selected: selected, action: action) { EmptyView() }
  }
}

/// 表单卡片内标准折叠行：替代原生系统折叠容器，避免 macOS `List` 在卡片外侧绘制凸出箭头。
/// 全宽可点击，右侧展示自定义尾标与旋转 90° 的折叠箭头，严格对齐卡片内边界。
struct FormDisclosureRow<Trailing: View>: View {
  let title: Text
  var note: Text?
  @Binding var isExpanded: Bool
  @ViewBuilder var trailing: Trailing
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isHovered = false

  init(
    title: Text,
    note: Text? = nil,
    isExpanded: Binding<Bool>,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.note = note
    _isExpanded = isExpanded
    self.trailing = trailing()
  }

  init(
    _ title: String,
    note: String? = nil,
    isExpanded: Binding<Bool>,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.init(
      title: Text(verbatim: title),
      note: note.map { Text(verbatim: $0) },
      isExpanded: isExpanded,
      trailing: trailing
    )
  }

  init(
    title: String,
    note: String? = nil,
    isExpanded: Binding<Bool>,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.init(
      title: Text(verbatim: title),
      note: note.map { Text(verbatim: $0) },
      isExpanded: isExpanded,
      trailing: trailing
    )
  }

  var body: some View {
    Button {
      if reduceMotion {
        isExpanded.toggle()
      } else {
        withAnimation(.easeOut(duration: 0.18)) {
          isExpanded.toggle()
        }
      }
    } label: {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          title
            .font(SubStoreTypography.body.weight(.medium))
            .foregroundStyle(SubStorePalette.ink)
            .multilineTextAlignment(.leading)
          if let note {
            note
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
              .multilineTextAlignment(.leading)
          }
        }
        .layoutPriority(1)

        Spacer(minLength: 8)

        if Trailing.self != EmptyView.self {
          trailing
        }

        Image(systemName: "chevron.right")
          .font(SubStoreTypography.icon(12, .semibold))
          .foregroundStyle(isHovered ? SubStorePalette.ink2 : SubStorePalette.faint)
          .rotationEffect(.degrees(isExpanded ? 90 : 0))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isExpanded)
          .frame(width: 16, height: 16)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
    .accessibilityAddTraits(.isButton)
    .accessibilityValue(isExpanded ? L10n.tr("已展开") : L10n.tr("已折叠"))
  }
}

extension FormDisclosureRow where Trailing == EmptyView {
  init(
    title: Text,
    note: Text? = nil,
    isExpanded: Binding<Bool>
  ) {
    self.init(title: title, note: note, isExpanded: isExpanded) { EmptyView() }
  }

  init(
    _ title: String,
    note: String? = nil,
    isExpanded: Binding<Bool>
  ) {
    self.init(title, note: note, isExpanded: isExpanded) { EmptyView() }
  }

  init(
    title: String,
    note: String? = nil,
    isExpanded: Binding<Bool>
  ) {
    self.init(title: title, note: note, isExpanded: isExpanded) { EmptyView() }
  }
}

/// 带右箭头的触发行（用于点击打开 Sheet 的操作行）。
struct FormChevronRow<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    HStack(spacing: 4) {
      HStack { content }
        .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(SubStoreTypography.icon(13, .semibold))
        .foregroundStyle(SubStorePalette.faint)
    }
    .contentShape(Rectangle())
  }
}

/// 居中红色危险操作行。
struct FormDestructiveRow: View {
  let title: Text
  let action: () -> Void

  var body: some View {
    Button(role: .destructive, action: action) {
      title
        .foregroundStyle(SubStorePalette.dangerStrong)
        .frame(maxWidth: .infinity)
    }
  }
}

/// 蓝色动作行 `LabelStyle`。
struct FormTintedLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    Label {
      configuration.title.foregroundStyle(SubStorePalette.primaryInk)
    } icon: {
      configuration.icon.foregroundStyle(SubStorePalette.primaryInk)
    }
  }
}

/// 红色危险行 `LabelStyle`。
struct FormDangerLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    Label {
      configuration.title.foregroundStyle(SubStorePalette.dangerStrong)
    } icon: {
      configuration.icon.foregroundStyle(SubStorePalette.dangerStrong)
    }
  }
}

/// 表单底部实色操作托盘（配合 `.safeAreaInset(edge: .bottom, spacing: 0)` 使用）：
/// 贴合 `SubStorePalette.desk` 底板延展至安全区底缘 + 顶部 0.5pt `SubStorePalette.line` 分隔线，
/// 彻底消除悬浮玻璃胶囊套娃与表单底缘文字透出被遮挡的问题。
struct FormBottomActionBar<Content: View>: View {
  var spacing: CGFloat = 10
  @ViewBuilder var content: Content

  init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
    self.spacing = spacing
    self.content = content()
  }

  var body: some View {
    HStack(spacing: spacing) {
      content
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.formHorizontalMargin)
    .padding(.top, 12)
    .padding(.bottom, 10)
    .frame(maxWidth: .infinity)
    .background {
      SubStorePalette.desk
        .ignoresSafeArea(edges: .bottom)
    }
    .overlay(alignment: .top) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }
}
