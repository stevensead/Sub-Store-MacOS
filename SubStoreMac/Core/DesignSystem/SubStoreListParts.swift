import SwiftUI

// MARK: - Flat App 列表修饰符

extension View {
  /// Flat App 列表平铺底色（`SubStorePalette.app`）。
  func listGround() -> some View {
    background(SubStorePalette.app.ignoresSafeArea())
  }

  /// 带 0.5pt 发丝描边与轻投影的白卡（默认圆角 18pt）。
  func hairlineCard(radius: CGFloat = SubStoreMetrics.Radius.card) -> some View {
    raised(.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
  }

  /// 无分割线平铺 `List`，由每行自行控制内边距。
  func plainList(bottomMargin: CGFloat = SubStoreMetrics.Spacing.listBottomClearance) -> some View {
    listStyle(.plain)
      .scrollContentBackground(.hidden)
      .environment(\.defaultMinListRowHeight, 1)
      .contentMargins(.bottom, bottomMargin, for: .scrollContent)
      .listGround()
      .subStoreScrollEdgeSoftBottom()
  }

  /// 平铺列表行：隐藏系统分割线、清零系统内边距与背景。
  func plainRow() -> some View {
    listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets())
      .listRowBackground(Color.clear)
  }
}

// MARK: - 分组标题（非大写）

/// Flat 列表灰色分组标题（13.5pt `.medium`，严禁自动全大写），可选尾部计数、顶部间距与操作区。
struct SubStoreSectionTitle<Trail: View>: View {
  let text: Text
  let count: Int?
  let topPadding: CGFloat
  @ViewBuilder var trail: Trail

  init(
    text: Text,
    count: Int? = nil,
    topPadding: CGFloat = SubStoreMetrics.Spacing.sectionTopFirst,
    @ViewBuilder trail: () -> Trail
  ) {
    self.text = text
    self.count = count
    self.topPadding = topPadding
    self.trail = trail()
  }

  var body: some View {
    HStack(spacing: 8) {
      Group {
        if let count {
          Text(
            "\(text)  \(Text(count, format: .number).monospacedDigit().foregroundStyle(SubStorePalette.faint).fontWeight(.regular))"
          )
        } else {
          text
        }
      }
      .textCase(nil)
      .accessibilityAddTraits(.isHeader)
      // 1.38x 行高呼吸感微距补偿
      .padding(.vertical, SubStoreMetrics.Spacing.lineHeightSectionPad)

      Spacer(minLength: 0)
      trail
    }
    .font(SubStoreTypography.section)
    .foregroundStyle(SubStorePalette.ink3)
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.top, topPadding)
    .padding(.bottom, SubStoreMetrics.Spacing.sectionBottom)
    .listRowInsets(EdgeInsets())
  }
}

extension SubStoreSectionTitle where Trail == EmptyView {
  init(
    _ title: String,
    count: Int? = nil,
    topPadding: CGFloat = SubStoreMetrics.Spacing.sectionTopFirst
  ) {
    self.init(text: Text(verbatim: title), count: count, topPadding: topPadding) { EmptyView() }
  }

  init(
    verbatim title: String,
    count: Int? = nil,
    topPadding: CGFloat = SubStoreMetrics.Spacing.sectionTopFirst
  ) {
    self.init(text: Text(verbatim: title), count: count, topPadding: topPadding) { EmptyView() }
  }
}

// MARK: - 无分割线列表行

/// Flat App 无分割线两行列表行：左侧 30–36pt 图标槽 + 1.38x 行高补偿主副标题 + 右侧元信息/尾标。
struct SubStoreListRow<Lead: View, Trail: View, Extra: View>: View {
  let title: Text
  var note: Text?
  var detail: Text?
  var meta: Text?
  var badge: AnyView?
  var noteLines = 1
  @ViewBuilder var lead: Lead
  @ViewBuilder var trail: Trail
  @ViewBuilder var extra: Extra

  init(
    title: Text,
    note: Text? = nil,
    detail: Text? = nil,
    meta: Text? = nil,
    badge: AnyView? = nil,
    noteLines: Int = 1,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder trail: () -> Trail,
    @ViewBuilder extra: () -> Extra
  ) {
    self.title = title
    self.note = note
    self.detail = detail
    self.meta = meta
    self.badge = badge
    self.noteLines = noteLines
    self.lead = lead()
    self.trail = trail()
    self.extra = extra()
  }

  var body: some View {
    HStack(alignment: .center, spacing: SubStoreMetrics.Spacing.rowIconGap) {
      HStack(alignment: .top, spacing: SubStoreMetrics.Spacing.rowIconGap) {
        lead.padding(.top, 2)

        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            title
              .font(SubStoreTypography.rowTitle)
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)

            if let badge {
              badge.fixedSize()
            }

            Spacer(minLength: 0)

            if let meta {
              meta
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink3)
                .monospacedDigit()
                .fixedSize()
            }
          }
          // 1.38x 行高补偿，避免双行列表显得局促
          .padding(.vertical, SubStoreMetrics.Spacing.lineHeightTitlePad)

          if let secondLine {
            secondLine
              .font(SubStoreTypography.facts)
              .lineLimit(noteLines)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.top, 1)
              .padding(.vertical, SubStoreMetrics.Spacing.lineHeightFactsPad)
          }

          if Extra.self != EmptyView.self {
            extra.padding(.vertical, SubStoreMetrics.Spacing.lineHeightFactsPad)
          }
        }
      }

      trail
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, SubStoreMetrics.Spacing.flatRowVertical)
    .contentShape(Rectangle())
  }

  private var secondLine: Text? {
    switch (note, detail) {
    case (let note?, let detail?):
      Text("\(note.foregroundStyle(SubStorePalette.ink3))  \(detail)")
    case (let note?, nil):
      note.foregroundStyle(SubStorePalette.ink3)
    case (nil, let detail?):
      detail
    case (nil, nil):
      nil
    }
  }
}

extension SubStoreListRow where Trail == EmptyView, Extra == EmptyView {
  init(
    title: Text,
    note: Text? = nil,
    detail: Text? = nil,
    meta: Text? = nil,
    badge: AnyView? = nil,
    noteLines: Int = 1,
    @ViewBuilder lead: () -> Lead
  ) {
    self.init(
      title: title,
      note: note,
      detail: detail,
      meta: meta,
      badge: badge,
      noteLines: noteLines,
      lead: lead,
      trail: { EmptyView() },
      extra: { EmptyView() }
    )
  }
}

extension SubStoreListRow where Extra == EmptyView {
  init(
    title: Text,
    note: Text? = nil,
    detail: Text? = nil,
    meta: Text? = nil,
    badge: AnyView? = nil,
    noteLines: Int = 1,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder trail: () -> Trail
  ) {
    self.init(
      title: title,
      note: note,
      detail: detail,
      meta: meta,
      badge: badge,
      noteLines: noteLines,
      lead: lead,
      trail: trail,
      extra: { EmptyView() }
    )
  }
}

extension SubStoreListRow where Trail == EmptyView {
  init(
    title: Text,
    note: Text? = nil,
    detail: Text? = nil,
    meta: Text? = nil,
    badge: AnyView? = nil,
    noteLines: Int = 1,
    @ViewBuilder lead: () -> Lead,
    @ViewBuilder extra: () -> Extra
  ) {
    self.init(
      title: title,
      note: note,
      detail: detail,
      meta: meta,
      badge: badge,
      noteLines: noteLines,
      lead: lead,
      trail: { EmptyView() },
      extra: extra
    )
  }
}

// MARK: - 圆形发丝图标徽章与顶栏渐隐底板

/// 30pt 圆形发丝徽章，承载列表行前置图标。
struct SubStoreBubble<Content: View>: View {
  var size: CGFloat = SubStoreMetrics.Size.listBubble
  var fill: Color = SubStorePalette.card
  @ViewBuilder var content: Content

  var body: some View {
    content
      .frame(width: size, height: size)
      .raised(.card, in: Circle(), fill: fill)
  }
}

/// 顶部导航条在列表向下滚动后渐隐浮现的实体过渡底板。
struct SubStoreTopBarGround: View {
  let shown: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 0) {
      SubStorePalette.app.ignoresSafeArea(edges: .top).frame(height: 0)
      LinearGradient(
        colors: [SubStorePalette.app, SubStorePalette.app.opacity(0)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 18)
    }
    .opacity(shown ? 1 : 0)
    .animation(
      reduceMotion ? nil : .easeOut(duration: SubStoreMetrics.Motion.barFadeDuration), value: shown
    )
    .allowsHitTesting(false)
  }
}
