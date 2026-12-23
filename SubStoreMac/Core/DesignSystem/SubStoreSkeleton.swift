import SwiftUI

// MARK: - 页面与骨架屏过渡修饰符

private struct SubStoreContentRevealModifier<V: Equatable>: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let value: V

  func body(content: Content) -> some View {
    content.animation(
      reduceMotion ? nil : SubStoreMetrics.Motion.contentReveal,
      value: value
    )
  }
}

private struct SubStorePageCrossFadeModifier<V: Equatable>: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let value: V

  func body(content: Content) -> some View {
    content.animation(
      reduceMotion ? nil : SubStoreMetrics.Motion.pageFade,
      value: value
    )
  }
}

extension View {
  /// 骨架屏与真实内容之间的短时交叉淡入淡出过渡（0.26s `.easeOut`，自动遵循 `accessibilityReduceMotion`）。
  func subStoreContentReveal<V: Equatable>(value: V) -> some View {
    modifier(SubStoreContentRevealModifier(value: value))
  }

  /// 页面/设置分区切换时的柔和淡入淡出过渡（0.22s `.easeInOut`，自动遵循 `accessibilityReduceMotion`）。
  func subStorePageCrossFade<V: Equatable>(value: V) -> some View {
    modifier(SubStorePageCrossFadeModifier(value: value))
  }
}

// MARK: - 扫光骨架基元

enum SubStoreSkeletonShimmerPolicy {
  nonisolated static let frameInterval: TimeInterval = 1.0 / 30.0
  nonisolated static let cycleDuration: TimeInterval = 1.4

  nonisolated static func shouldAnimate(
    controlActiveState: ControlActiveState,
    isWindowVisible: Bool,
    reduceMotion: Bool,
    isLowPowerMode: Bool
  ) -> Bool {
    controlActiveState == .key
      && isWindowVisible
      && !reduceMotion
      && !isLowPowerMode
  }

  nonisolated static func shimmerPhase(for date: Date) -> CGFloat {
    let seconds = date.timeIntervalSinceReferenceDate
    let remainder = seconds.truncatingRemainder(dividingBy: cycleDuration)
    let normalized = (remainder < 0 ? remainder + cycleDuration : remainder) / cycleDuration
    return CGFloat(-1.0 + 2.0 * normalized)
  }
}

/// 统一平滑扫光修饰符（仅在窗口为 key 且可见时运行，失焦 / 遮挡 / 隐藏 / 低电量 / 减弱动态效果时彻底暂停为静态占位）。
private struct SubStoreSkeletonShimmerModifier: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var controlActiveState
  @Environment(\.macWindowVisible) private var isWindowVisible
  @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

  private var shouldAnimate: Bool {
    SubStoreSkeletonShimmerPolicy.shouldAnimate(
      controlActiveState: controlActiveState,
      isWindowVisible: isWindowVisible,
      reduceMotion: reduceMotion,
      isLowPowerMode: isLowPowerMode
    )
  }

  func body(content: Content) -> some View {
    if reduceMotion {
      content
    } else {
      content
        .overlay {
          if shouldAnimate {
            TimelineView(.animation(minimumInterval: SubStoreSkeletonShimmerPolicy.frameInterval)) {
              timeline in
              let phase = SubStoreSkeletonShimmerPolicy.shimmerPhase(for: timeline.date)
              GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let bandWidth = max(96, width * 0.58)
                LinearGradient(
                  colors: [
                    Color.clear,
                    SubStorePalette.skeletonHighlight,
                    Color.clear,
                  ],
                  startPoint: .leading,
                  endPoint: .trailing
                )
                .frame(width: bandWidth)
                .offset(x: phase * (width + bandWidth))
              }
            }
            .allowsHitTesting(false)
          }
        }
        .clipped()
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) {
          _ in
          isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
  }
}

/// 单个骨架占位块（自动应用连续圆角与平滑扫光动画）。
struct SubStoreSkeletonBlock: View {
  var width: CGFloat?
  var height: CGFloat
  var cornerRadius: CGFloat = 6

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    shape
      .fill(SubStorePalette.skeletonBase)
      .frame(width: width, height: height)
      .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
      .modifier(SubStoreSkeletonShimmerModifier())
      .clipShape(shape)
      .accessibilityHidden(true)
  }
}

// MARK: - 1. 桌面端多列方案 A 资源卡片网格骨架屏（订阅 / 文件 / 同步产物 / 分享）

/// 贴合桌面端宽屏自适应多列网格与方案 A 卡片比例的骨架屏：
/// 包含顶部筛选/分段芯片条骨架 + 分组头骨架 + 6~9 张多列方案 A 卡片骨架（顶区 + 指标带 + 底部微浅操作槽）。
struct MacCardGridSkeleton: View {
  var cardHeight: CGFloat = SubStoreResourceCardHeight.subscription
  var cardCount: Int = 9
  var showsFilterBar: Bool = true
  var showsMetricBand: Bool = true
  var accessibilityLabelText: String = L10n.tr("正在加载资源列表")

  private let titleWidths: [CGFloat] = [128, 108, 146, 118, 136, 98, 140, 122, 132]
  private let subtitleWidths: [CGFloat] = [174, 152, 186, 160, 168, 144, 178, 158, 164]

  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 14) {
        if showsFilterBar {
          HStack(spacing: 8) {
            SubStoreSkeletonBlock(width: 68, height: 28, cornerRadius: 8)
            SubStoreSkeletonBlock(width: 78, height: 28, cornerRadius: 8)
            SubStoreSkeletonBlock(width: 64, height: 28, cornerRadius: 8)
            SubStoreSkeletonBlock(width: 84, height: 28, cornerRadius: 8)
            Spacer(minLength: 0)
            SubStoreSkeletonBlock(width: 96, height: 26, cornerRadius: 8)
          }
          .padding(.horizontal, SubStoreAdaptiveCardGridLayout.horizontalPadding)
        }

        // 分组头骨架
        HStack(spacing: 8) {
          SubStoreSkeletonBlock(width: 82, height: 14, cornerRadius: 5)
          SubStoreSkeletonBlock(width: 28, height: 18, cornerRadius: 9)
          Spacer(minLength: 0)
          SubStoreSkeletonBlock(width: 58, height: 13, cornerRadius: 4)
        }
        .padding(.horizontal, SubStoreAdaptiveCardGridLayout.horizontalPadding)
        .padding(.top, 2)

        SubStoreAdaptiveCardGrid {
          ForEach(0..<cardCount, id: \.self) { index in
            skeletonCard(index: index)
          }
        }
      }
      .padding(.top, 14)
      .padding(.bottom, SubStoreMetrics.Spacing.listBottomClearance)
    }
    .scrollDisabled(true)
    .background(SubStorePalette.app)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("卡片网格骨架屏")
  }

  private func skeletonCard(index: Int) -> some View {
    let radius = SubStoreMetrics.Radius.resourceCard
    let cardShape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let titleWidth = titleWidths[index % titleWidths.count]
    let subtitleWidth = subtitleWidths[index % subtitleWidths.count]
    let mainHeight = max(62, cardHeight - SubStoreResourceCardHeight.footer)

    return VStack(spacing: 0) {
      // 主内容区
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .top, spacing: 9) {
          SubStoreSkeletonBlock(width: 32, height: 32, cornerRadius: 8)

          VStack(alignment: .leading, spacing: 5) {
            SubStoreSkeletonBlock(width: titleWidth, height: 13.5, cornerRadius: 5)
            SubStoreSkeletonBlock(width: subtitleWidth, height: 11, cornerRadius: 4)
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          SubStoreSkeletonBlock(width: 40, height: 18, cornerRadius: 6)
        }

        if showsMetricBand {
          Spacer(minLength: 0)
          HStack(spacing: 8) {
            SubStoreSkeletonBlock(width: 116, height: 11, cornerRadius: 4)
            Spacer(minLength: 8)
            SubStoreSkeletonBlock(width: 54, height: 11, cornerRadius: 4)
          }
          SubStoreSkeletonBlock(height: 4, cornerRadius: 2)
        } else {
          Spacer(minLength: 0)
          HStack(spacing: 6) {
            SubStoreSkeletonBlock(width: 52, height: 16, cornerRadius: 5)
            SubStoreSkeletonBlock(width: 64, height: 16, cornerRadius: 5)
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity)
      .frame(height: mainHeight, alignment: .topLeading)
      .background(SubStorePalette.card)

      Rectangle()
        .fill(SubStorePalette.lineSubtle)
        .frame(height: SubStoreMetrics.Size.hairline)

      // 方案 A 底部微浅操作槽
      HStack(spacing: 8) {
        SubStoreSkeletonBlock(width: 60, height: 22, cornerRadius: 6)
        SubStoreSkeletonBlock(width: 48, height: 22, cornerRadius: 6)
        SubStoreSkeletonBlock(width: 48, height: 22, cornerRadius: 6)
        Spacer(minLength: 0)
        SubStoreSkeletonBlock(width: 24, height: 22, cornerRadius: 6)
      }
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity)
      .frame(height: SubStoreResourceCardHeight.footer)
      .background(SubStorePalette.cardFooter)
    }
    .clipShape(cardShape)
    .overlay {
      cardShape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }
}

// MARK: - 2. 设置弹窗与桌面分组设置页骨架屏

/// 桌面端双栏设置内容页骨架屏：匹配 `MacSettingsGroup` 的 12pt 圆角分组白卡、行高与右侧控件结构。
struct MacSettingsSkeletonView: View {
  var groupRowCounts: [Int] = [2, 3, 2]
  var showsFooter: Bool = true
  var accessibilityLabelText: String = L10n.tr("正在加载设置配置")

  private let groupTitleWidths: [CGFloat] = [88, 108, 76, 96]
  private let rowTitleWidths: [CGFloat] = [132, 158, 118, 146, 124]
  private let rowDescWidths: [CGFloat] = [238, 206, 260, 192, 224]

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      ForEach(Array(groupRowCounts.enumerated()), id: \.offset) { groupIndex, rowCount in
        skeletonSettingsGroup(groupIndex: groupIndex, rowCount: rowCount)
      }

      if showsFooter {
        HStack(spacing: 12) {
          SubStoreSkeletonBlock(width: 176, height: 12, cornerRadius: 4)
          Spacer(minLength: 8)
          SubStoreSkeletonBlock(width: 112, height: 28, cornerRadius: 8)
        }
        .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("设置页面骨架屏")
  }

  private func skeletonSettingsGroup(groupIndex: Int, rowCount: Int) -> some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.formGroup, style: .continuous)
    let titleWidth = groupTitleWidths[groupIndex % groupTitleWidths.count]

    return VStack(alignment: .leading, spacing: 8) {
      SubStoreSkeletonBlock(width: titleWidth, height: 12.5, cornerRadius: 4)

      VStack(spacing: 0) {
        ForEach(0..<rowCount, id: \.self) { rowIndex in
          if rowIndex > 0 {
            Rectangle()
              .fill(SubStorePalette.lineSubtle)
              .frame(height: SubStoreMetrics.Size.hairline)
              .padding(.horizontal, 14)
          }

          let seed = groupIndex * 3 + rowIndex
          HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
              SubStoreSkeletonBlock(
                width: rowTitleWidths[seed % rowTitleWidths.count],
                height: 13.5,
                cornerRadius: 4
              )
              SubStoreSkeletonBlock(
                width: rowDescWidths[seed % rowDescWidths.count],
                height: 11,
                cornerRadius: 4
              )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if seed.isMultiple(of: 3) {
              SubStoreSkeletonBlock(width: 42, height: 22, cornerRadius: 11)
            } else if seed.isMultiple(of: 2) {
              SubStoreSkeletonBlock(width: 164, height: 30, cornerRadius: 8)
            } else {
              SubStoreSkeletonBlock(width: 116, height: 28, cornerRadius: 8)
            }
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 12)
          .frame(minHeight: 54)
        }
      }
      .background(SubStorePalette.card, in: shape)
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
  }
}

// MARK: - 3. 归档回收站列表骨架屏

/// 归档列表页骨架屏（顶部类型筛选芯片 + 宽屏横向归档卡片行）。
struct MacArchiveListSkeleton: View {
  var rowCount: Int = 6
  var accessibilityLabelText: String = L10n.tr("正在加载归档回收站")

  private let titleWidths: [CGFloat] = [154, 126, 178, 138, 162, 118]
  private let metaWidths: [CGFloat] = [232, 196, 248, 212, 184, 220]

  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          SubStoreSkeletonBlock(width: 56, height: 28, cornerRadius: 8)
          SubStoreSkeletonBlock(width: 68, height: 28, cornerRadius: 8)
          SubStoreSkeletonBlock(width: 72, height: 28, cornerRadius: 8)
          SubStoreSkeletonBlock(width: 64, height: 28, cornerRadius: 8)
          Spacer(minLength: 0)
        }

        VStack(spacing: 8) {
          ForEach(0..<rowCount, id: \.self) { index in
            let shape = RoundedRectangle(
              cornerRadius: SubStoreMetrics.Radius.card, style: .continuous)
            HStack(spacing: 12) {
              SubStoreSkeletonBlock(width: 34, height: 34, cornerRadius: 9)

              VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                  SubStoreSkeletonBlock(
                    width: titleWidths[index % titleWidths.count],
                    height: 14,
                    cornerRadius: 4
                  )
                  SubStoreSkeletonBlock(width: 48, height: 18, cornerRadius: 6)
                }
                SubStoreSkeletonBlock(
                  width: metaWidths[index % metaWidths.count],
                  height: 11.5,
                  cornerRadius: 4
                )
              }
              .frame(maxWidth: .infinity, alignment: .leading)

              HStack(spacing: 6) {
                SubStoreSkeletonBlock(width: 64, height: 26, cornerRadius: 7)
                SubStoreSkeletonBlock(width: 64, height: 26, cornerRadius: 7)
              }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(SubStorePalette.card, in: shape)
            .overlay {
              shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 14)
    }
    .scrollDisabled(true)
    .background(SubStorePalette.app)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("归档列表骨架屏")
  }
}

// MARK: - 4. 代码 / 快照 / 日志行骨架屏

/// 代码快照、后端日志或预览正文骨架屏。
struct MacCodeLinesSkeleton: View {
  var lineCount: Int = 12
  var cardStyle: Bool = false
  var accessibilityLabelText: String = L10n.tr("正在加载内容")

  private let fractions: [CGFloat] = [
    0.74, 0.88, 0.56, 0.92, 0.64, 0.80, 0.48, 0.86, 0.68, 0.78, 0.60, 0.84,
  ]

  var body: some View {
    let linesView = VStack(alignment: .leading, spacing: 11) {
      ForEach(0..<lineCount, id: \.self) { index in
        GeometryReader { proxy in
          let ratio = fractions[index % fractions.count]
          HStack(spacing: 10) {
            SubStoreSkeletonBlock(width: 32, height: 11, cornerRadius: 4)
            SubStoreSkeletonBlock(
              width: max(80, (proxy.size.width - 42) * ratio),
              height: 12,
              cornerRadius: 4
            )
            Spacer(minLength: 0)
          }
        }
        .frame(height: 14)
      }
    }

    if cardStyle {
      linesView
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .subStoreCard(padding: 16, radius: SubStoreMetrics.Radius.card)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityIdentifier("代码行骨架屏")
    } else {
      ScrollView(.vertical) {
        linesView
          .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
          .padding(.vertical, 16)
      }
      .scrollDisabled(true)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(accessibilityLabelText)
      .accessibilityIdentifier("代码行骨架屏")
    }
  }
}

// MARK: - 5. 编辑器与表单弹窗骨架屏

/// 订阅 / 文件 / Artifact / 分享编辑器弹窗加载态骨架屏。
struct MacFormEditorSkeleton: View {
  var showsSegmented: Bool = true
  var showsIconCard: Bool = true
  var accessibilityLabelText: String = L10n.tr("正在加载配置表单")

  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 18) {
        if showsSegmented {
          SubStoreSkeletonBlock(height: 34, cornerRadius: SubStoreMetrics.Radius.segmentedTrack)
        }

        if showsIconCard {
          let shape = RoundedRectangle(
            cornerRadius: SubStoreMetrics.Radius.formGroup,
            style: .continuous
          )
          HStack(spacing: 14) {
            SubStoreSkeletonBlock(width: 52, height: 52, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 8) {
              SubStoreSkeletonBlock(width: 142, height: 14, cornerRadius: 4)
              SubStoreSkeletonBlock(width: 224, height: 11.5, cornerRadius: 4)
            }
            Spacer(minLength: 0)
            SubStoreSkeletonBlock(width: 84, height: 28, cornerRadius: 8)
          }
          .padding(14)
          .background(SubStorePalette.card, in: shape)
          .overlay {
            shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }

        MacSettingsSkeletonView(
          groupRowCounts: [3, 2],
          showsFooter: false,
          accessibilityLabelText: accessibilityLabelText
        )
      }
      .frame(maxWidth: 680, alignment: .leading)
      .padding(.horizontal, 24)
      .padding(.vertical, 20)
      .frame(maxWidth: .infinity, alignment: .center)
    }
    .scrollDisabled(true)
    .background(SubStorePalette.desk)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("表单编辑器骨架屏")
  }
}

// MARK: - 6. 图标仓库自适应多列骨架屏

/// 图标仓库宽屏多列图标网格骨架屏。
struct MacIconGridSkeleton: View {
  var itemCount: Int = 18
  var accessibilityLabelText: String = L10n.tr("正在加载图标仓库")

  private let columns = [
    GridItem(.adaptive(minimum: 96, maximum: 124), spacing: 10)
  ]

  var body: some View {
    ScrollView(.vertical) {
      LazyVGrid(columns: columns, spacing: 10) {
        ForEach(0..<itemCount, id: \.self) { _ in
          let shape = RoundedRectangle(
            cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          VStack(spacing: 8) {
            SubStoreSkeletonBlock(width: 44, height: 44, cornerRadius: 11)
            SubStoreSkeletonBlock(width: 56, height: 10, cornerRadius: 4)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .background(SubStorePalette.card, in: shape)
          .overlay {
            shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }
      }
      .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
      .padding(.vertical, 14)
    }
    .scrollDisabled(true)
    .background(SubStorePalette.app)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("图标网格骨架屏")
  }
}

// MARK: - 7. 卡片键值对行骨架屏（GeoIP 节点信息等）

/// 弹窗卡片内的键值列表骨架屏（如节点 GeoIP 信息查询加载态）。
struct MacCardRowsSkeleton: View {
  var rowCount: Int = 5
  var accessibilityLabelText: String = L10n.tr("正在加载详情信息")

  private let labelWidths: [CGFloat] = [74, 86, 68, 92, 80]
  private let valueWidths: [CGFloat] = [148, 196, 124, 172, 138]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<rowCount, id: \.self) { index in
        if index > 0 {
          Rectangle()
            .fill(SubStorePalette.lineSubtle)
            .frame(height: SubStoreMetrics.Size.hairline)
        }

        HStack(spacing: 12) {
          SubStoreSkeletonBlock(
            width: labelWidths[index % labelWidths.count],
            height: 12.5,
            cornerRadius: 4
          )
          Spacer(minLength: 12)
          SubStoreSkeletonBlock(
            width: valueWidths[index % valueWidths.count],
            height: 12.5,
            cornerRadius: 4
          )
        }
        .padding(.vertical, 11)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .subStoreCard(padding: 16, radius: SubStoreMetrics.Radius.card)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabelText)
    .accessibilityIdentifier("卡片行骨架屏")
  }
}

// MARK: - Store 加载态视觉阶段映射（仅在骨架屏 ↔ 失败 ↔ 内容间触发淡入淡出，避免刷新态闪烁）

extension SubscriptionsStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .empty, .refreshing: 2
    }
  }
}

extension FilesStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .empty, .refreshing: 2
    }
  }
}

extension ArtifactsStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .empty, .refreshing: 2
    }
  }
}

extension SharesStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .empty, .refreshing: 2
    }
  }
}

extension ArchivesStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .empty, .refreshing: 2
    }
  }
}

extension LogsStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .empty: 2
    case .loaded: 3
    }
  }
}

extension IconLibraryStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .empty: 2
    case .loaded: 3
    }
  }
}

extension SettingsStore.LoadState {
  var skeletonVisualStage: Int {
    switch self {
    case .idle, .loading: 0
    case .failed: 1
    case .loaded, .refreshing: 2
    }
  }
}
