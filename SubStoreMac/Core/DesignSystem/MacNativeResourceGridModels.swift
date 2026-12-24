import AppKit
import SwiftUI

// MARK: - 原生复用网格纯值类型数据模型（Sendable + Equatable）

nonisolated enum MacNativeMetricTextTone: Equatable, Sendable {
  case normal
  case faint
  case ok
  case warn
  case bad
}

nonisolated enum MacNativeProgressColorKind: Equatable, Sendable {
  case limitOk
  case limitWarn
  case limitBad
  case validGreen
}

nonisolated enum MacNativeBadgeStyle: Equatable, Sendable {
  case tag
  case pill(SubStoreTone)
}

nonisolated struct MacNativeCardTagModel: Equatable, Sendable {
  let text: String
  var systemImage: String? = nil
}

nonisolated struct MacNativeCardFooterButtonModel: Equatable, Sendable {
  let id: String
  let title: String?
  let systemImage: String
  var isPrimary: Bool = false
  var isBusy: Bool = false
  var isEnabled: Bool = true
  var helpText: String = ""
  var accessibilityIdentifier: String = ""
  var expandedOnly: Bool = false
  var compactWhenStandard: Bool = false
  var alignsTrailing: Bool = false
}

nonisolated struct MacNativeCardMetricBand: Equatable, Sendable {
  let primaryText: String
  let primaryTone: MacNativeMetricTextTone
  let trailingText: String?
  let progress: Double?
  let progressColorKind: MacNativeProgressColorKind
  let isLoading: Bool
}

nonisolated struct MacNativeCardProgressBackground: Equatable, Sendable {
  let remainingFraction: Double?
}

nonisolated struct MacNativeCardModel: Equatable, Sendable {
  let id: String
  let accessibilityIdentifier: String
  let title: String
  let subtitle: String
  let tags: [MacNativeCardTagModel]
  let iconURL: String?
  let isIconColor: Bool
  let iconFit: ImageFitMode
  let fallbackSystemImage: String
  let trailingBadgeText: String
  let trailingBadgeStyle: MacNativeBadgeStyle
  var toggleState: Bool? = nil
  var toggleAccessibilityIdentifier: String? = nil
  var selectionIndicator: Bool? = nil
  var selectionFooterHint: String? = nil
  var metricBand: MacNativeCardMetricBand? = nil
  var progressBackground: MacNativeCardProgressBackground? = nil
  let footerButtons: [MacNativeCardFooterButtonModel]
  var isSelected: Bool = false
  var isReordering: Bool = false
  let fixedHeight: CGFloat
  var dragPayload: String? = nil

  var resolvedHeight: CGFloat {
    isReordering ? fixedHeight + SubStoreResourceCardHeight.reorderBannerExtra : fixedHeight
  }
}

nonisolated struct MacNativeGridSectionModel: Equatable, Sendable {
  let id: String
  let title: String
  let count: Int
  var isCollapsed: Bool = false
  var showsCollapseToggle: Bool = false
  var topPadding: CGFloat = SubStoreMetrics.Spacing.sectionTopFirst
  var trailingActionTitle: String? = nil
  var trailingActionSystemImage: String? = nil
  var trailingActionIsActive: Bool = false
  var trailingActionAccessibilityIdentifier: String? = nil
  var canReorderItems: Bool = false
  let items: [MacNativeCardModel]
}

@MainActor
struct MacNativeResourceGridCallbacks {
  var onPrimaryTap: (String) -> Void = { _ in }
  var onFooterButtonTap: (String, String) -> Void = { _, _ in }
  var onToggleSwitch: (String, Bool) -> Void = { _, _ in }
  var onToggleSectionCollapse: (String) -> Void = { _ in }
  var onSectionTrailingAction: (String) -> Void = { _ in }
  var onContextMenu: (String) -> NSMenu? = { _ in nil }
  var onItemAppear: (String) -> Void = { _ in }
  var onMoveItem: (String, Int, Int) -> Void = { _, _, _ in }
}

// MARK: - 零开销 O(1) 原生多列网格布局引擎（滚动期间 0 Layout 重算）

@MainActor
final class MacAdaptiveGridCollectionLayout: NSCollectionViewLayout {
  static let headerElementKind: NSCollectionView.SupplementaryElementKind =
    NSCollectionView.elementKindSectionHeader

  var sections: [MacNativeGridSectionModel] = []
  var topContentInset: CGFloat = 8
  var bottomContentInset: CGFloat = SubStoreMetrics.Spacing.tabBottomClearance
  var horizontalPadding: CGFloat = SubStoreAdaptiveCardGridLayout.horizontalPadding
  var columnSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.columnSpacing
  var rowSpacing: CGFloat = SubStoreAdaptiveCardGridLayout.rowSpacing

  private struct SectionGridGeometry {
    let sectionIndex: Int
    let headerFrame: NSRect
    let itemsOriginY: CGFloat
    let itemsMaxY: CGFloat
    let itemCount: Int
    let columns: Int
    let rowCount: Int
    let itemHeight: CGFloat
  }

  private(set) var currentCardWidth: CGFloat = SubStoreAdaptiveCardGridLayout.minCardWidth
  private(set) var currentFooterDensity: CardFooterDensity = .standard
  private(set) var currentColumnCount: Int = 1

  private var preparedWidth: CGFloat = -1
  private var totalContentSize: NSSize = .zero
  private var headerAttributes: [NSCollectionViewLayoutAttributes] = []
  private var itemAttributesBySection: [[NSCollectionViewLayoutAttributes]] = []
  private var sectionGeometries: [SectionGridGeometry] = []
  private var allAttributes: [NSCollectionViewLayoutAttributes] = []

  func invalidateForDataChange() {
    preparedWidth = -1
    invalidateLayout()
  }

  override func prepare() {
    super.prepare()
    guard let collectionView else { return }

    let availableWidth = max(
      SubStoreAdaptiveCardGridLayout.minCardWidth + horizontalPadding * 2,
      collectionView.enclosingScrollView?.contentView.bounds.width ?? collectionView.bounds.width
    )
    if abs(availableWidth - preparedWidth) < 0.5 && !allAttributes.isEmpty {
      return
    }
    preparedWidth = availableWidth

    let gridMetrics = SubStoreAdaptiveCardGridLayout.calculate(
      availableWidth: availableWidth,
      columnSpacing: columnSpacing,
      horizontalPadding: horizontalPadding
    )
    let columns = max(1, gridMetrics.columnCount)
    let cardWidth = max(160, gridMetrics.resolvedCardWidth)
    currentColumnCount = columns
    currentCardWidth = cardWidth
    currentFooterDensity = CardFooterDensity.resolve(
      cardWidth: cardWidth,
      current: currentFooterDensity
    )

    headerAttributes.removeAll(keepingCapacity: true)
    itemAttributesBySection.removeAll(keepingCapacity: true)
    sectionGeometries.removeAll(keepingCapacity: true)
    allAttributes.removeAll(keepingCapacity: true)

    var cursorY = topContentInset
    let headerHeight: CGFloat = 28

    for (sectionIndex, section) in sections.enumerated() {
      cursorY += section.topPadding

      let headerIndexPath = IndexPath(item: 0, section: sectionIndex)
      let headerAttr = NSCollectionViewLayoutAttributes(
        forSupplementaryViewOfKind: Self.headerElementKind,
        with: headerIndexPath
      )
      headerAttr.frame = NSRect(
        x: 0,
        y: cursorY,
        width: availableWidth,
        height: headerHeight
      )
      headerAttributes.append(headerAttr)
      allAttributes.append(headerAttr)
      cursorY += headerHeight

      var sectionItemAttrs: [NSCollectionViewLayoutAttributes] = []
      let itemsOriginY: CGFloat
      let itemsMaxY: CGFloat
      let rowCount: Int
      let itemHeight: CGFloat

      if !section.isCollapsed && !section.items.isEmpty {
        cursorY += 6
        itemsOriginY = cursorY
        sectionItemAttrs.reserveCapacity(section.items.count)
        rowCount = (section.items.count + columns - 1) / columns
        itemHeight = section.items[0].resolvedHeight

        for (itemIndex, item) in section.items.enumerated() {
          let row = itemIndex / columns
          let col = itemIndex % columns
          let x = horizontalPadding + CGFloat(col) * (cardWidth + columnSpacing)
          let y = cursorY + CGFloat(row) * (itemHeight + rowSpacing)
          let h = item.resolvedHeight

          let indexPath = IndexPath(item: itemIndex, section: sectionIndex)
          let attr = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
          attr.frame = NSRect(x: x.rounded(), y: y.rounded(), width: cardWidth.rounded(), height: h)
          sectionItemAttrs.append(attr)
          allAttributes.append(attr)
        }

        cursorY += CGFloat(rowCount) * itemHeight + CGFloat(max(0, rowCount - 1)) * rowSpacing
        itemsMaxY = cursorY
      } else {
        itemsOriginY = cursorY + 6
        itemsMaxY = itemsOriginY
        rowCount = 0
        itemHeight = 0
      }

      itemAttributesBySection.append(sectionItemAttrs)
      sectionGeometries.append(
        SectionGridGeometry(
          sectionIndex: sectionIndex,
          headerFrame: headerAttr.frame,
          itemsOriginY: itemsOriginY,
          itemsMaxY: itemsMaxY,
          itemCount: sectionItemAttrs.count,
          columns: columns,
          rowCount: rowCount,
          itemHeight: itemHeight
        )
      )
    }

    cursorY += bottomContentInset
    totalContentSize = NSSize(width: availableWidth, height: max(cursorY, 1))
  }

  override var collectionViewContentSize: NSSize {
    totalContentSize
  }

  override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
    // 滚动只变化 origin.y，完全无需重新计算网格布局！仅在宽度变化时触发 O(N) 数学重排
    abs(newBounds.width - preparedWidth) > 0.5
  }

  override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
    var visible: [NSCollectionViewLayoutAttributes] = []
    visible.reserveCapacity(32)
    for attr in allAttributes where attr.frame.intersects(rect) {
      visible.append(attr)
    }
    return visible
  }

  override func layoutAttributesForItem(at indexPath: IndexPath)
    -> NSCollectionViewLayoutAttributes?
  {
    guard indexPath.section < itemAttributesBySection.count else { return nil }
    let sectionAttrs = itemAttributesBySection[indexPath.section]
    guard indexPath.item < sectionAttrs.count else { return nil }
    return sectionAttrs[indexPath.item]
  }

  override func layoutAttributesForSupplementaryView(
    ofKind elementKind: NSCollectionView.SupplementaryElementKind,
    at indexPath: IndexPath
  ) -> NSCollectionViewLayoutAttributes? {
    if elementKind == NSCollectionView.elementKindInterItemGapIndicator {
      return layoutAttributesForInterItemGap(before: indexPath)
    }
    guard elementKind == Self.headerElementKind, indexPath.section < headerAttributes.count else {
      return nil
    }
    return headerAttributes[indexPath.section]
  }

  override func layoutAttributesForDropTarget(at pointInContentView: NSPoint)
    -> NSCollectionViewLayoutAttributes?
  {
    if sectionGeometries.isEmpty && !sections.isEmpty {
      prepare()
    }
    guard !sectionGeometries.isEmpty else { return nil }

    let sectionIndex = resolveDropSectionIndex(for: pointInContentView)
    guard sectionIndex < sections.count, sectionIndex < sectionGeometries.count else { return nil }
    let section = sections[sectionIndex]
    let geometry = sectionGeometries[sectionIndex]
    guard !section.isCollapsed else { return nil }

    if geometry.itemCount == 0 {
      guard section.canReorderItems else { return nil }
      return layoutAttributesForInterItemGap(before: IndexPath(item: 0, section: sectionIndex))
    }

    let sectionAttrs = itemAttributesBySection[sectionIndex]
    let targetItem: Int

    if pointInContentView.y < geometry.itemsOriginY {
      targetItem = 0
    } else if pointInContentView.y >= geometry.itemsMaxY {
      targetItem = geometry.itemCount
    } else if geometry.columns <= 1 {
      // 单列布局按卡片纵向中线判定前插或后插
      var resolved = geometry.itemCount
      for idx in 0..<geometry.itemCount {
        let frame = sectionAttrs[idx].frame
        if pointInContentView.y < frame.midY {
          resolved = idx
          break
        }
      }
      targetItem = resolved
    } else {
      // 多列网格先定位行，再在行内按卡片横向中线判定插在该卡之前或行尾之后
      let pitchY = max(1, geometry.itemHeight + rowSpacing)
      let rawRow = Int(
        floor((pointInContentView.y - geometry.itemsOriginY + rowSpacing * 0.5) / pitchY))
      let row = min(max(rawRow, 0), max(0, geometry.rowCount - 1))
      let rowStart = row * geometry.columns
      let rowEnd = min(rowStart + geometry.columns, geometry.itemCount)

      var resolved = rowEnd
      for idx in rowStart..<rowEnd {
        let frame = sectionAttrs[idx].frame
        if pointInContentView.x < frame.midX {
          resolved = idx
          break
        }
      }
      targetItem = resolved
    }

    return layoutAttributesForInterItemGap(
      before: IndexPath(item: targetItem, section: sectionIndex)
    )
  }

  override func layoutAttributesForInterItemGap(before indexPath: IndexPath)
    -> NSCollectionViewLayoutAttributes?
  {
    if sectionGeometries.isEmpty && !sections.isEmpty {
      prepare()
    }
    guard indexPath.section >= 0, indexPath.section < sectionGeometries.count else { return nil }
    let geometry = sectionGeometries[indexPath.section]
    guard indexPath.item >= 0, indexPath.item <= geometry.itemCount else { return nil }

    let sectionAttrs = itemAttributesBySection[indexPath.section]
    let attr = NSCollectionViewLayoutAttributes(forInterItemGapBefore: indexPath)
    attr.zIndex = 1000

    let indicatorThickness: CGFloat = 6

    if geometry.itemCount == 0 {
      if geometry.columns <= 1 {
        attr.frame = NSRect(
          x: horizontalPadding.rounded(),
          y: max(2, geometry.itemsOriginY - indicatorThickness * 0.5).rounded(),
          width: max(40, currentCardWidth).rounded(),
          height: indicatorThickness
        )
      } else {
        attr.frame = NSRect(
          x: max(2, horizontalPadding - indicatorThickness * 0.5).rounded(),
          y: geometry.itemsOriginY.rounded(),
          width: indicatorThickness,
          height: 80
        )
      }
      return attr
    }

    if geometry.columns <= 1 {
      // 单列：水平插入指示条
      if indexPath.item < geometry.itemCount {
        let targetFrame = sectionAttrs[indexPath.item].frame
        let gapCenterY =
          indexPath.item == 0
          ? max(indicatorThickness * 0.5 + 1, targetFrame.minY - min(rowSpacing * 0.5, 4))
          : targetFrame.minY - rowSpacing * 0.5
        attr.frame = NSRect(
          x: targetFrame.minX,
          y: (gapCenterY - indicatorThickness * 0.5).rounded(),
          width: targetFrame.width,
          height: indicatorThickness
        )
      } else {
        let lastFrame = sectionAttrs[geometry.itemCount - 1].frame
        let gapCenterY = lastFrame.maxY + rowSpacing * 0.5
        attr.frame = NSRect(
          x: lastFrame.minX,
          y: (gapCenterY - indicatorThickness * 0.5).rounded(),
          width: lastFrame.width,
          height: indicatorThickness
        )
      }
      return attr
    }

    // 多列网格：竖直插入指示条
    if indexPath.item < geometry.itemCount {
      let targetFrame = sectionAttrs[indexPath.item].frame
      let col = indexPath.item % geometry.columns
      let gapCenterX: CGFloat
      if col == 0 {
        gapCenterX = max(
          indicatorThickness * 0.5 + 2,
          targetFrame.minX - min(columnSpacing * 0.5, horizontalPadding * 0.5)
        )
      } else {
        gapCenterX = targetFrame.minX - columnSpacing * 0.5
      }
      attr.frame = NSRect(
        x: (gapCenterX - indicatorThickness * 0.5).rounded(),
        y: targetFrame.minY,
        width: indicatorThickness,
        height: targetFrame.height
      )
    } else {
      let lastFrame = sectionAttrs[geometry.itemCount - 1].frame
      let gapCenterX = min(
        lastFrame.maxX + columnSpacing * 0.5,
        totalContentSize.width - indicatorThickness * 0.5 - 2
      )
      attr.frame = NSRect(
        x: (gapCenterX - indicatorThickness * 0.5).rounded(),
        y: lastFrame.minY,
        width: indicatorThickness,
        height: lastFrame.height
      )
    }
    return attr
  }

  private func resolveDropSectionIndex(for point: NSPoint) -> Int {
    guard !sectionGeometries.isEmpty else { return 0 }
    if point.y <= sectionGeometries[0].headerFrame.minY {
      return 0
    }
    for idx in sectionGeometries.indices {
      let nextHeaderMinY =
        idx + 1 < sectionGeometries.count
        ? sectionGeometries[idx + 1].headerFrame.minY
        : totalContentSize.height
      if point.y < nextHeaderMinY {
        return idx
      }
    }
    return sectionGeometries.count - 1
  }
}

// MARK: - 拖拽排序插入位置指示条视图

@MainActor
final class MacNativeDropGapIndicatorView: NSView, NSCollectionViewElement {
  static let reuseIdentifier = NSUserInterfaceItemIdentifier("MacNativeDropGapIndicatorView")

  override var isFlipped: Bool { true }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.zPosition = 1000
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func draw(_ dirtyRect: NSRect) {
    guard bounds.width > 1, bounds.height > 1 else { return }
    let color = SubStorePalette.nsControl
    color.setFill()

    if bounds.width > bounds.height {
      // 单列水平插入线 + 左右圆点
      let dotSize: CGFloat = min(6, bounds.height)
      let lineH: CGFloat = 2.5
      let lineY = (bounds.midY - lineH * 0.5).rounded()
      let leftDot = NSRect(
        x: 0,
        y: (bounds.midY - dotSize * 0.5).rounded(),
        width: dotSize,
        height: dotSize
      )
      let rightDot = NSRect(
        x: max(0, bounds.width - dotSize),
        y: (bounds.midY - dotSize * 0.5).rounded(),
        width: dotSize,
        height: dotSize
      )
      NSBezierPath(ovalIn: leftDot).fill()
      NSBezierPath(ovalIn: rightDot).fill()

      let lineRect = NSRect(
        x: dotSize * 0.5,
        y: lineY,
        width: max(0, bounds.width - dotSize),
        height: lineH
      )
      NSBezierPath(roundedRect: lineRect, xRadius: lineH * 0.5, yRadius: lineH * 0.5).fill()
    } else {
      // 多列竖直插入线 + 上下圆点
      let dotSize: CGFloat = min(6, bounds.width)
      let lineW: CGFloat = 2.5
      let lineX = (bounds.midX - lineW * 0.5).rounded()
      let topDot = NSRect(
        x: (bounds.midX - dotSize * 0.5).rounded(),
        y: 0,
        width: dotSize,
        height: dotSize
      )
      let bottomDot = NSRect(
        x: (bounds.midX - dotSize * 0.5).rounded(),
        y: max(0, bounds.height - dotSize),
        width: dotSize,
        height: dotSize
      )
      NSBezierPath(ovalIn: topDot).fill()
      NSBezierPath(ovalIn: bottomDot).fill()

      let lineRect = NSRect(
        x: lineX,
        y: dotSize * 0.5,
        width: lineW,
        height: max(0, bounds.height - dotSize)
      )
      NSBezierPath(roundedRect: lineRect, xRadius: lineW * 0.5, yRadius: lineW * 0.5).fill()
    }
  }
}

// MARK: - 原生分区标题 Supplementary View

@MainActor
final class MacNativeSectionHeaderView: NSView, NSCollectionViewElement {
  static let reuseIdentifier = NSUserInterfaceItemIdentifier("MacNativeSectionHeaderView")

  private let titleLabel = NSTextField(labelWithString: "")
  private let countLabel = NSTextField(labelWithString: "")
  private let collapseButton = NSButton()
  private let trailingActionButton = MacNativeHeaderActionPillButton()

  private var sectionID: String = ""
  private var showsCollapseToggle = false
  private var showsTrailingAction = false

  var onToggleCollapse: ((String) -> Void)?
  var onTrailingAction: ((String) -> Void)?

  override var isFlipped: Bool { true }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setupViews()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func setupViews() {
    wantsLayer = true
    clipsToBounds = true

    titleLabel.font = SubStoreTypography.systemNSFont(13.5, weight: .medium)
    titleLabel.textColor = SubStorePalette.nsInk2
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    addSubview(titleLabel)

    countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    countLabel.textColor = SubStorePalette.nsFaint
    countLabel.lineBreakMode = .byClipping
    countLabel.maximumNumberOfLines = 1
    addSubview(countLabel)

    collapseButton.isBordered = false
    collapseButton.bezelStyle = .regularSquare
    collapseButton.imagePosition = .imageOnly
    collapseButton.contentTintColor = SubStorePalette.nsFaint
    collapseButton.target = self
    collapseButton.action = #selector(handleCollapseTapped)
    addSubview(collapseButton)

    trailingActionButton.onTap = { [weak self] in
      guard let self else { return }
      self.onTrailingAction?(self.sectionID)
    }
    addSubview(trailingActionButton)
  }

  func configure(with section: MacNativeGridSectionModel) {
    sectionID = section.id
    titleLabel.stringValue = section.title
    countLabel.stringValue = "\(section.count)"
    showsCollapseToggle = section.showsCollapseToggle

    if showsCollapseToggle {
      collapseButton.isHidden = false
      let symbolName = section.isCollapsed ? "chevron.right" : "chevron.down"
      let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
      collapseButton.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
      collapseButton.setAccessibilityLabel(
        section.isCollapsed ? L10n.tr("展开分组") : L10n.tr("折叠分组"))
    } else {
      collapseButton.isHidden = true
    }

    if let actionTitle = section.trailingActionTitle {
      showsTrailingAction = true
      trailingActionButton.isHidden = false
      trailingActionButton.configure(
        title: actionTitle,
        systemImage: section.trailingActionSystemImage,
        isActive: section.trailingActionIsActive,
        accessibilityIdentifier: section.trailingActionAccessibilityIdentifier
      )
    } else {
      showsTrailingAction = false
      trailingActionButton.isHidden = true
    }

    needsLayout = true
  }

  override func layout() {
    super.layout()
    let h = bounds.height
    let paddingX: CGFloat = SubStoreMetrics.Spacing.flatListHorizontal

    let titleSize = titleLabel.sizeThatFits(NSSize(width: 300, height: h))
    let countSize = countLabel.sizeThatFits(NSSize(width: 80, height: h))

    titleLabel.frame = NSRect(
      x: paddingX,
      y: ((h - titleSize.height) * 0.5).rounded(),
      width: ceil(titleSize.width),
      height: ceil(titleSize.height)
    )
    countLabel.frame = NSRect(
      x: titleLabel.frame.maxX + 6,
      y: ((h - countSize.height) * 0.5).rounded(),
      width: ceil(countSize.width),
      height: ceil(countSize.height)
    )

    var trailingX = bounds.width - paddingX
    if showsCollapseToggle {
      let btnSize: CGFloat = 24
      trailingX -= btnSize
      collapseButton.frame = NSRect(
        x: trailingX,
        y: ((h - btnSize) * 0.5).rounded(),
        width: btnSize,
        height: btnSize
      )
      trailingX -= 6
    }

    if showsTrailingAction {
      let btnSize = trailingActionButton.intrinsicWidth
      let btnH: CGFloat = 26
      trailingX -= btnSize
      trailingActionButton.frame = NSRect(
        x: trailingX,
        y: ((h - btnH) * 0.5).rounded(),
        width: btnSize,
        height: btnH
      )
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    titleLabel.textColor = SubStorePalette.nsInk2
    countLabel.textColor = SubStorePalette.nsFaint
    collapseButton.contentTintColor = SubStorePalette.nsFaint
    needsDisplay = true
  }

  @objc private func handleCollapseTapped() {
    onToggleCollapse?(sectionID)
  }
}

@MainActor
private final class MacNativeHeaderActionPillButton: NSView {
  private let iconView = NSImageView()
  private let label = NSTextField(labelWithString: "")
  private var isActive = false
  private var isPressed = false
  private var hasIcon = false
  var onTap: (() -> Void)?

  override var isFlipped: Bool { true }

  var intrinsicWidth: CGFloat {
    let textW = ceil(label.sizeThatFits(NSSize(width: 140, height: 26)).width)
    let iconW: CGFloat = hasIcon ? 14 + 4 : 0
    return max(52, 18 + iconW + textW)
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    clipsToBounds = true
    layer?.cornerRadius = 7
    layer?.cornerCurve = .continuous
    layer?.borderWidth = SubStoreMetrics.Size.hairline

    iconView.imageScaling = .scaleProportionallyDown
    addSubview(iconView)

    label.font = SubStoreTypography.systemNSFont(12, weight: .medium)
    label.lineBreakMode = .byClipping
    label.maximumNumberOfLines = 1
    addSubview(label)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(
    title: String,
    systemImage: String?,
    isActive: Bool,
    accessibilityIdentifier: String?
  ) {
    self.isActive = isActive
    label.stringValue = title
    if let systemImage {
      hasIcon = true
      iconView.isHidden = false
      let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
    } else {
      hasIcon = false
      iconView.isHidden = true
    }
    if let accessibilityIdentifier {
      setAccessibilityIdentifier(accessibilityIdentifier)
    }
    setAccessibilityRole(.button)
    setAccessibilityTitle(title)
    applyColors()
    needsLayout = true
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  private func applyColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      let fg = isActive ? SubStorePalette.nsPrimaryInk : SubStorePalette.nsInk2
      label.textColor = fg
      iconView.contentTintColor = fg
      layer?.backgroundColor =
        (isActive ? SubStorePalette.nsPrimaryBg : SubStorePalette.nsCard)
        .cgColor
      layer?.borderColor =
        (isActive
        ? SubStorePalette.nsControl.multiplyingAlpha(by: 0.35)
        : SubStorePalette.nsLine).cgColor
      alphaValue = isPressed ? 0.76 : 1.0
    }
  }

  override func layout() {
    super.layout()
    let h = bounds.height
    var x: CGFloat = 9
    if hasIcon {
      let iconSize: CGFloat = 13
      iconView.frame = NSRect(
        x: x, y: ((h - iconSize) * 0.5).rounded(), width: iconSize, height: iconSize)
      x += iconSize + 4
    }
    let textSize = label.sizeThatFits(NSSize(width: bounds.width - x - 9, height: h))
    label.frame = NSRect(
      x: x,
      y: ((h - textSize.height) * 0.5).rounded(),
      width: ceil(textSize.width),
      height: ceil(textSize.height)
    )
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    applyColors()
  }

  override func mouseUp(with event: NSEvent) {
    let location = convert(event.locationInWindow, from: nil)
    let inside = bounds.contains(location)
    isPressed = false
    applyColors()
    if inside {
      onTap?()
    }
  }
}

// MARK: - SwiftUI 桥接容器（真正硬件级 Cell 复用池 + 120Hz NSScrollView）

struct MacNativeResourceGridView: NSViewRepresentable {
  let sections: [MacNativeGridSectionModel]
  var topContentInset: CGFloat = 8
  var bottomContentInset: CGFloat = SubStoreMetrics.Spacing.tabBottomClearance
  let callbacks: MacNativeResourceGridCallbacks

  @Environment(AppPreferences.self) private var preferences: AppPreferences?

  func makeCoordinator() -> Coordinator {
    Coordinator(callbacks: callbacks)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let isThemed =
      preferences?.backdropMode.isThemed ?? SubStoreThemeRuntime.snapshot.backdrop.isThemed
    let scrollView = NSScrollView()
    scrollView.wantsLayer = true
    scrollView.contentView.wantsLayer = true
    scrollView.drawsBackground = !isThemed
    scrollView.backgroundColor = isThemed ? .clear : SubStorePalette.nsSolidDesk
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder

    let layout = MacAdaptiveGridCollectionLayout()
    layout.topContentInset = topContentInset
    layout.bottomContentInset = bottomContentInset
    layout.sections = sections

    let collectionView = MacNativeCollectionView()
    collectionView.wantsLayer = true
    collectionView.collectionViewLayout = layout
    // AppKit NSCollectionView 仅在 isSelectable == true 时触发内置拖拽排序判定；浏览态保持 false 避免选中开销
    collectionView.isSelectable = sections.contains(where: \.canReorderItems)
    collectionView.allowsMultipleSelection = false
    collectionView.backgroundColors = [isThemed ? .clear : SubStorePalette.nsSolidDesk]
    collectionView.register(
      MacNativeResourceCardItem.self,
      forItemWithIdentifier: MacNativeResourceCardItem.reuseIdentifier
    )
    collectionView.register(
      MacNativeSectionHeaderView.self,
      forSupplementaryViewOfKind: MacAdaptiveGridCollectionLayout.headerElementKind,
      withIdentifier: MacNativeSectionHeaderView.reuseIdentifier
    )
    collectionView.register(
      MacNativeDropGapIndicatorView.self,
      forSupplementaryViewOfKind: NSCollectionView.elementKindInterItemGapIndicator,
      withIdentifier: MacNativeDropGapIndicatorView.reuseIdentifier
    )
    collectionView.registerForDraggedTypes([.string])
    collectionView.setDraggingSourceOperationMask(.move, forLocal: true)

    let coordinator = context.coordinator
    coordinator.scrollView = scrollView
    coordinator.collectionView = collectionView
    coordinator.layout = layout
    coordinator.sections = sections
    collectionView.dataSource = coordinator
    collectionView.delegate = coordinator
    collectionView.contextMenuProvider = { [weak coordinator] itemID in
      coordinator?.callbacks.onContextMenu(itemID)
    }

    scrollView.documentView = collectionView
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    let coordinator = context.coordinator
    coordinator.callbacks = callbacks
    let isThemed =
      preferences?.backdropMode.isThemed ?? SubStoreThemeRuntime.snapshot.backdrop.isThemed
    scrollView.drawsBackground = !isThemed
    scrollView.backgroundColor = isThemed ? .clear : SubStorePalette.nsSolidDesk
    coordinator.collectionView?.backgroundColors = [isThemed ? .clear : SubStorePalette.nsSolidDesk]
    coordinator.update(
      sections: sections,
      topContentInset: topContentInset,
      bottomContentInset: bottomContentInset
    )
    let revision = preferences?.themeRevision ?? 0
    if coordinator.lastThemeRevision != revision {
      coordinator.lastThemeRevision = revision
      coordinator.refreshVisibleItemsAppearance()
    }
  }

  // MARK: - Coordinator（增量 Diff，避免无谓 reloadData）

  @MainActor
  final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
    var callbacks: MacNativeResourceGridCallbacks
    weak var scrollView: NSScrollView?
    weak var collectionView: MacNativeCollectionView?
    weak var layout: MacAdaptiveGridCollectionLayout?
    var sections: [MacNativeGridSectionModel] = []
    var lastThemeRevision: Int = -1
    private var draggingIndexPath: IndexPath?

    init(callbacks: MacNativeResourceGridCallbacks) {
      self.callbacks = callbacks
    }

    func refreshVisibleItemsAppearance() {
      guard let collectionView else { return }
      for item in collectionView.visibleItems() {
        if let cardItem = item as? MacNativeResourceCardItem {
          cardItem.refreshAppearanceForThemeChange()
        } else {
          item.view.needsDisplay = true
        }
      }
      for supplementary in collectionView.visibleSupplementaryViews(
        ofKind: MacAdaptiveGridCollectionLayout.headerElementKind
      ) {
        supplementary.needsDisplay = true
      }
      collectionView.needsDisplay = true
    }

    private func syncCollectionViewSelectionMode(for sections: [MacNativeGridSectionModel]) {
      guard let collectionView else { return }
      let wantsReorder = sections.contains(where: \.canReorderItems)
      if collectionView.isSelectable != wantsReorder {
        collectionView.isSelectable = wantsReorder
      }
      if !wantsReorder {
        if !collectionView.selectionIndexPaths.isEmpty {
          collectionView.selectionIndexPaths = []
        }
        clearDragVisualState()
      }
    }

    private func setDragSourceAppearance(at indexPath: IndexPath?, isDragging: Bool) {
      guard let collectionView, let indexPath else { return }
      if let cardItem = collectionView.item(at: indexPath) as? MacNativeResourceCardItem {
        cardItem.setDragSourceDimmed(isDragging)
      }
    }

    private func clearDragVisualState() {
      if let previous = draggingIndexPath {
        setDragSourceAppearance(at: previous, isDragging: false)
      }
      draggingIndexPath = nil
      collectionView?.hideDropGapIndicator()
    }

    func update(
      sections newSections: [MacNativeGridSectionModel],
      topContentInset: CGFloat,
      bottomContentInset: CGFloat
    ) {
      guard let collectionView, let layout else {
        self.sections = newSections
        return
      }
      syncCollectionViewSelectionMode(for: newSections)
      let insetsChanged =
        abs(layout.topContentInset - topContentInset) > 0.5
        || abs(layout.bottomContentInset - bottomContentInset) > 0.5
      if !insetsChanged && newSections == self.sections {
        return
      }

      let oldSections = self.sections
      self.sections = newSections
      layout.sections = newSections
      layout.topContentInset = topContentInset
      layout.bottomContentInset = bottomContentInset

      if !insetsChanged && hasSameStructureAndHeights(oldSections, newSections) {
        // 仅原地刷新内容发生变化的可见卡片与分区头，彻底避免 reloadData() 闪烁与全量重建
        for (sectionIndex, newSection) in newSections.enumerated() {
          let oldSection = oldSections[sectionIndex]
          if sectionHeaderChanged(oldSection, newSection) {
            let headerIP = IndexPath(item: 0, section: sectionIndex)
            if let header = collectionView.supplementaryView(
              forElementKind: MacAdaptiveGridCollectionLayout.headerElementKind,
              at: headerIP
            ) as? MacNativeSectionHeaderView {
              header.configure(with: newSection)
            }
          }
          for (itemIndex, newItem) in newSection.items.enumerated() {
            if oldSection.items[itemIndex] != newItem {
              let ip = IndexPath(item: itemIndex, section: sectionIndex)
              if let cell = collectionView.item(at: ip) as? MacNativeResourceCardItem {
                cell.configure(
                  model: newItem,
                  footerDensity: layout.currentFooterDensity,
                  callbacks: dispatchedCallbacks()
                )
              }
            }
          }
        }
        return
      }

      layout.invalidateForDataChange()
      collectionView.reloadData()
      collectionView.needsLayout = true
      collectionView.needsDisplay = true
    }

    private func hasSameStructureAndHeights(
      _ lhs: [MacNativeGridSectionModel],
      _ rhs: [MacNativeGridSectionModel]
    ) -> Bool {
      guard lhs.count == rhs.count else { return false }
      for idx in lhs.indices {
        let a = lhs[idx]
        let b = rhs[idx]
        if a.id != b.id || a.isCollapsed != b.isCollapsed || a.topPadding != b.topPadding {
          return false
        }
        if a.items.count != b.items.count {
          return false
        }
        for itemIdx in a.items.indices {
          if a.items[itemIdx].id != b.items[itemIdx].id
            || a.items[itemIdx].resolvedHeight != b.items[itemIdx].resolvedHeight
          {
            return false
          }
        }
      }
      return true
    }

    private func sectionHeaderChanged(
      _ lhs: MacNativeGridSectionModel,
      _ rhs: MacNativeGridSectionModel
    ) -> Bool {
      lhs.title != rhs.title
        || lhs.count != rhs.count
        || lhs.isCollapsed != rhs.isCollapsed
        || lhs.showsCollapseToggle != rhs.showsCollapseToggle
        || lhs.trailingActionTitle != rhs.trailingActionTitle
        || lhs.trailingActionSystemImage != rhs.trailingActionSystemImage
        || lhs.trailingActionIsActive != rhs.trailingActionIsActive
    }

    // MARK: NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int {
      sections.count
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      numberOfItemsInSection section: Int
    ) -> Int {
      guard section < sections.count else { return 0 }
      let sec = sections[section]
      return sec.isCollapsed ? 0 : sec.items.count
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
      let item = collectionView.makeItem(
        withIdentifier: MacNativeResourceCardItem.reuseIdentifier,
        for: indexPath
      )
      guard
        let cardItem = item as? MacNativeResourceCardItem,
        indexPath.section < sections.count,
        indexPath.item < sections[indexPath.section].items.count
      else {
        return item
      }
      let model = sections[indexPath.section].items[indexPath.item]
      let density = layout?.currentFooterDensity ?? .standard
      cardItem.configure(
        model: model,
        footerDensity: density,
        callbacks: dispatchedCallbacks()
      )
      return cardItem
    }

    private func dispatchedCallbacks() -> MacNativeResourceGridCallbacks {
      MacNativeResourceGridCallbacks(
        onPrimaryTap: { [weak self] itemID in
          self?.callbacks.onPrimaryTap(itemID)
        },
        onFooterButtonTap: { [weak self] itemID, buttonID in
          self?.collectionView?.recordFooterButtonTap(itemID: itemID, buttonID: buttonID)
          self?.callbacks.onFooterButtonTap(itemID, buttonID)
        },
        onToggleSwitch: { [weak self] itemID, enabled in
          self?.callbacks.onToggleSwitch(itemID, enabled)
        },
        onToggleSectionCollapse: { [weak self] sectionID in
          self?.callbacks.onToggleSectionCollapse(sectionID)
        },
        onSectionTrailingAction: { [weak self] sectionID in
          self?.callbacks.onSectionTrailingAction(sectionID)
        },
        onContextMenu: { [weak self] itemID in
          self?.callbacks.onContextMenu(itemID)
        },
        onItemAppear: { [weak self] itemID in
          self?.callbacks.onItemAppear(itemID)
        },
        onMoveItem: { [weak self] sectionID, fromIndex, toIndex in
          self?.callbacks.onMoveItem(sectionID, fromIndex, toIndex)
        }
      )
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
      at indexPath: IndexPath
    ) -> NSView {
      if kind == NSCollectionView.elementKindInterItemGapIndicator {
        let view = collectionView.makeSupplementaryView(
          ofKind: kind,
          withIdentifier: MacNativeDropGapIndicatorView.reuseIdentifier,
          for: indexPath
        )
        // 插入指示条由 MacNativeCollectionView 统一顶层绘制，此处保持隐藏避免双层重影
        view.isHidden = true
        return view
      }
      let view = collectionView.makeSupplementaryView(
        ofKind: kind,
        withIdentifier: MacNativeSectionHeaderView.reuseIdentifier,
        for: indexPath
      )
      if let header = view as? MacNativeSectionHeaderView, indexPath.section < sections.count {
        header.onToggleCollapse = { [weak self] sectionID in
          self?.callbacks.onToggleSectionCollapse(sectionID)
        }
        header.onTrailingAction = { [weak self] sectionID in
          self?.callbacks.onSectionTrailingAction(sectionID)
        }
        header.configure(with: sections[indexPath.section])
      }
      return view
    }

    // MARK: NSCollectionViewDelegate

    func collectionView(
      _ collectionView: NSCollectionView,
      willDisplay item: NSCollectionViewItem,
      forRepresentedObjectAt indexPath: IndexPath
    ) {
      guard indexPath.section < sections.count,
        indexPath.item < sections[indexPath.section].items.count
      else {
        return
      }
      let model = sections[indexPath.section].items[indexPath.item]
      callbacks.onItemAppear(model.id)
    }

    // MARK: 原生拖拽排序（仅 isReordering 模式激活，默认浏览态 0 开销）

    func collectionView(
      _ collectionView: NSCollectionView,
      canDragItemsAt indexPaths: Set<IndexPath>,
      with event: NSEvent
    ) -> Bool {
      guard let first = indexPaths.first, first.section < sections.count else { return false }
      return sections[first.section].canReorderItems
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      pasteboardWriterForItemAt indexPath: IndexPath
    ) -> (any NSPasteboardWriting)? {
      guard indexPath.section < sections.count,
        indexPath.item < sections[indexPath.section].items.count,
        sections[indexPath.section].canReorderItems
      else {
        return nil
      }
      let item = sections[indexPath.section].items[indexPath.item]
      return (item.dragPayload ?? item.id) as NSString
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      draggingSession session: NSDraggingSession,
      willBeginAt screenPoint: NSPoint,
      forItemsAt indexPaths: Set<IndexPath>
    ) {
      if let previous = draggingIndexPath {
        setDragSourceAppearance(at: previous, isDragging: false)
      }
      draggingIndexPath = indexPaths.first
      setDragSourceAppearance(at: draggingIndexPath, isDragging: true)
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      draggingSession session: NSDraggingSession,
      endedAt screenPoint: NSPoint,
      dragOperation operation: NSDragOperation
    ) {
      clearDragVisualState()
      if !collectionView.selectionIndexPaths.isEmpty {
        collectionView.selectionIndexPaths = []
      }
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      validateDrop draggingInfo: any NSDraggingInfo,
      proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
      dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
      guard let source = draggingIndexPath,
        source.section < sections.count,
        sections[source.section].canReorderItems
      else {
        self.collectionView?.hideDropGapIndicator()
        return []
      }
      let target = proposedDropIndexPath.pointee as IndexPath
      let itemCount = sections[source.section].items.count
      guard source.section == target.section,
        target.item >= 0,
        target.item <= itemCount
      else {
        self.collectionView?.hideDropGapIndicator()
        return []
      }
      proposedDropOperation.pointee = .before
      if target.item == source.item || target.item == source.item + 1 {
        self.collectionView?.hideDropGapIndicator()
        return []
      }
      if let gapFrame = layout?.layoutAttributesForInterItemGap(before: target)?.frame {
        self.collectionView?.showDropGapIndicator(in: gapFrame)
      }
      return .move
    }

    func collectionView(
      _ collectionView: NSCollectionView,
      acceptDrop draggingInfo: any NSDraggingInfo,
      indexPath: IndexPath,
      dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
      let source = draggingIndexPath
      clearDragVisualState()
      if !collectionView.selectionIndexPaths.isEmpty {
        collectionView.selectionIndexPaths = []
      }
      guard let source,
        source.section == indexPath.section,
        source.section < sections.count,
        sections[source.section].canReorderItems
      else {
        return false
      }
      let itemCount = sections[source.section].items.count
      let sectionID = sections[source.section].id
      let fromIndex = source.item
      let toIndex = indexPath.item
      guard fromIndex >= 0, fromIndex < itemCount, toIndex >= 0, toIndex <= itemCount else {
        return false
      }
      guard fromIndex != toIndex && fromIndex + 1 != toIndex else { return false }
      callbacks.onMoveItem(sectionID, fromIndex, toIndex)
      return true
    }
  }
}

/// 支持右键精准按需弹出卡片 `NSMenu` 与拖拽排序插入指示条的轻量 `NSCollectionView` 子类。
@MainActor
final class MacNativeCollectionView: NSCollectionView {
  var contextMenuProvider: ((String) -> NSMenu?)?
  private(set) var lastFooterButtonTap: (itemID: String, buttonID: String)?
  private lazy var dropGapIndicatorView: MacNativeDropGapIndicatorView = {
    let indicator = MacNativeDropGapIndicatorView(frame: .zero)
    indicator.isHidden = true
    return indicator
  }()

  var isDropGapIndicatorVisible: Bool {
    !dropGapIndicatorView.isHidden && dropGapIndicatorView.superview === self
  }

  var dropGapIndicatorFrame: NSRect {
    dropGapIndicatorView.frame
  }

  func showDropGapIndicator(in frame: NSRect) {
    if dropGapIndicatorView.superview !== self {
      addSubview(dropGapIndicatorView, positioned: .above, relativeTo: nil)
    }
    dropGapIndicatorView.frame = frame
    dropGapIndicatorView.isHidden = false
    dropGapIndicatorView.needsDisplay = true
  }

  func hideDropGapIndicator() {
    dropGapIndicatorView.isHidden = true
  }

  func recordFooterButtonTap(itemID: String, buttonID: String) {
    lastFooterButtonTap = (itemID, buttonID)
  }

  func resetFooterButtonTapRecord() {
    lastFooterButtonTap = nil
  }

  override func draggingExited(_ sender: (any NSDraggingInfo)?) {
    hideDropGapIndicator()
    super.draggingExited(sender)
  }

  override func draggingEnded(_ sender: any NSDraggingInfo) {
    hideDropGapIndicator()
    super.draggingEnded(sender)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    backgroundColors = [SubStorePalette.nsDesk]
    enclosingScrollView?.backgroundColor = SubStorePalette.nsDesk
    for subview in subviews {
      subview.needsDisplay = true
    }
    needsDisplay = true
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let point = convert(event.locationInWindow, from: nil)
    guard
      let indexPath = indexPathForItem(at: point),
      let cardItem = item(at: indexPath) as? MacNativeResourceCardItem,
      !cardItem.isReordering,
      let itemID = cardItem.currentItemID
    else {
      return nil
    }
    return contextMenuProvider?(itemID)
  }
}
