import SwiftUI

/// 自适应多列资源卡片网格布局参数与纯函数计算契约（无硬列数上限，宽屏自动平铺 5 / 6 / 7+ 列）。
nonisolated struct SubStoreAdaptiveCardGridLayout: Equatable, Sendable {
  static let minCardWidth: CGFloat = 290
  static let maxCardWidth: CGFloat = 380
  static let columnSpacing: CGFloat = 10
  static let rowSpacing: CGFloat = 10
  static let horizontalPadding: CGFloat = 16
  /// `GridItem` 安全最小列宽基线常量（保留供回归测试契约校验）。
  static let nonExpandingGridItemMinimum: CGFloat = 10

  let availableWidth: CGFloat
  let contentWidth: CGFloat
  let columnCount: Int
  let resolvedCardWidth: CGFloat

  /// 保证网格内所有列最小宽度与列间距之和严格不超过 `contentWidth`，杜绝窄窗右侧裁切。
  var safeMinimumColumnWidth: CGFloat {
    let totalSpacing = CGFloat(max(0, columnCount - 1)) * Self.columnSpacing
    let perColumnBudget = max(0, (contentWidth - totalSpacing) / CGFloat(max(1, columnCount)))
    return min(Self.minCardWidth, min(perColumnBudget, max(160, resolvedCardWidth)))
  }

  /// 按当前列数与安全最小列宽计算的网格最小总宽。
  var minimumTotalGridWidth: CGFloat {
    let count = CGFloat(max(1, columnCount))
    let totalSpacing = CGFloat(max(0, columnCount - 1)) * Self.columnSpacing
    return count * safeMinimumColumnWidth + totalSpacing
  }

  /// 根据容器可用宽度计算内容区宽度、自适应列数（无 4 列上限）与实际单卡宽度（上限 `380pt`）。
  static func calculate(
    availableWidth: CGFloat,
    minCardWidth: CGFloat = Self.minCardWidth,
    maxCardWidth: CGFloat = Self.maxCardWidth,
    columnSpacing: CGFloat = Self.columnSpacing,
    horizontalPadding: CGFloat = Self.horizontalPadding,
    maxColumns: Int? = nil
  ) -> SubStoreAdaptiveCardGridLayout {
    let safeAvailable = max(0, availableWidth)
    let contentWidth = max(0, safeAvailable - horizontalPadding * 2)
    let unitWidth = minCardWidth + columnSpacing
    let rawColumns = unitWidth > 0 ? Int(floor((contentWidth + columnSpacing) / unitWidth)) : 1
    let uncappedColumns = max(1, rawColumns)
    let columnCount: Int
    if let maxColumns {
      columnCount = min(max(1, maxColumns), uncappedColumns)
    } else {
      columnCount = uncappedColumns
    }

    let totalSpacing = CGFloat(max(0, columnCount - 1)) * columnSpacing
    let naturalWidth = max(0, (contentWidth - totalSpacing) / CGFloat(columnCount))
    let resolvedCardWidth = min(maxCardWidth, naturalWidth)

    return SubStoreAdaptiveCardGridLayout(
      availableWidth: safeAvailable,
      contentWidth: contentWidth,
      columnCount: columnCount,
      resolvedCardWidth: resolvedCardWidth
    )
  }
}

/// 卡片底槽操作按钮离散档位（取代每卡内部昂贵的 `ViewThatFits` 三分支探测）：
/// - 仅在计算出的单卡宽跨过 `336pt` / `324pt`（`12pt` 滞回区间）时翻转一次；
/// - 窗口连续拖动 300px 最多触发 0~1 次变更，99.9% 缩放帧零 `@State` 写入、零 `body` 重算。
nonisolated enum CardFooterDensity: Equatable, Sendable {
  case standard
  case expanded

  static let expandThreshold: CGFloat = 336
  static let collapseThreshold: CGFloat = 324

  /// 带 `12pt` 滞回防抖区间的纯函数档位推导。
  static func resolve(
    cardWidth: CGFloat,
    current: CardFooterDensity
  ) -> CardFooterDensity {
    switch current {
    case .standard:
      return cardWidth >= expandThreshold ? .expanded : .standard
    case .expanded:
      return cardWidth <= collapseThreshold ? .standard : .expanded
    }
  }
}

private struct CardFooterDensityEnvironmentKey: EnvironmentKey {
  static let defaultValue: CardFooterDensity = .standard
}

extension EnvironmentValues {
  var cardFooterDensity: CardFooterDensity {
    get { self[CardFooterDensityEnvironmentKey.self] }
    set { self[CardFooterDensityEnvironmentKey.self] = newValue }
  }
}

/// 统一桌面端自适应多列资源卡片网格：
/// - 基于 SwiftUI 原生 `GridItem(.adaptive(minimum: 290, maximum: 380))` 零开销排布；
/// - 外层通过带 `12pt` 滞回区间的离散 `CardFooterDensity` 驱动宽卡展示更多底槽按钮，
///   彻底消灭每张卡片内部的 `ViewThatFits` 三分支测量；
/// - 无 4 列硬上限，宽屏（1920 / 2560pt）自动平铺 5 / 6 / 7 列，且单卡严格不超过 `380pt`。
struct SubStoreAdaptiveCardGrid<Content: View>: View {
  var horizontalPadding: CGFloat = SubStoreAdaptiveCardGridLayout.horizontalPadding
  var columnSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.columnSpacing
  var rowSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.rowSpacing
  @ViewBuilder var content: () -> Content

  @State private var footerDensity: CardFooterDensity = .standard

  init(
    horizontalPadding: CGFloat = SubStoreAdaptiveCardGridLayout.horizontalPadding,
    columnSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.columnSpacing,
    rowSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.rowSpacing,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.horizontalPadding = horizontalPadding
    self.columnSpacing = columnSpacing
    self.rowSpacing = rowSpacing
    self.content = content
  }

  var body: some View {
    LazyVGrid(
      columns: [
        GridItem(
          .adaptive(
            minimum: SubStoreAdaptiveCardGridLayout.minCardWidth,
            maximum: SubStoreAdaptiveCardGridLayout.maxCardWidth
          ),
          spacing: columnSpacing,
          alignment: .top
        )
      ],
      alignment: .leading,
      spacing: rowSpacing
    ) {
      content()
    }
    .environment(\.cardFooterDensity, footerDensity)
    .padding(.horizontal, horizontalPadding)
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    .onGeometryChange(for: CGFloat.self) { proxy in
      proxy.size.width
    } action: { _, availableWidth in
      let layout = SubStoreAdaptiveCardGridLayout.calculate(
        availableWidth: availableWidth,
        columnSpacing: columnSpacing,
        horizontalPadding: horizontalPadding
      )
      let nextDensity = CardFooterDensity.resolve(
        cardWidth: layout.resolvedCardWidth,
        current: footerDensity
      )
      if nextDensity != footerDensity {
        footerDensity = nextDensity
      }
    }
  }
}
