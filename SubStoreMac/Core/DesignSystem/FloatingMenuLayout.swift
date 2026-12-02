import CoreGraphics

/// 悬浮菜单在最大允许高度内的垂直适配结果。
nonisolated struct FloatingMenuFit: Equatable, Sendable {
  /// 最终卡片高度，严格不超过可用高度。
  let height: CGFloat
  /// 内容是否超出可用高度而需要启用内部滚动。
  let scrolls: Bool
}

/// 无状态纯几何悬浮菜单布局引擎：计算上下方向最大高度、水平宽度钳制与防屏幕溢出偏移。
nonisolated enum FloatingMenuLayout {
  /// 向上弹出菜单与顶部安全区/导航栏之间的留白。
  static let defaultTopMargin: CGFloat = 8
  /// 向下弹出菜单与底部安全区之间的留白。
  static let defaultBottomMargin: CGFloat = 16
  /// 几何尚未完成测量时的顶部保守内边距。
  static let fallbackTopInset: CGFloat = 116
  /// 容器尚未测量时的安全默认最大高度。
  static let unmeasuredFallbackHeight: CGFloat = 320
  /// `MenuCard` 默认上下内边距总和（6pt + 6pt）。
  static let defaultCardVerticalPadding: CGFloat = 12
  /// 固定 Header/Footer 外置时，中间滚动列表所需的最小可读高度。
  static let minimumPinnedListHeight: CGFloat = 88

  /// 计算向上弹出菜单的最大可用高度（位于锚点上方、顶部安全区之下）。
  static func maxHeightAbove(
    anchorY: CGFloat,
    containerTop: CGFloat?,
    topMargin: CGFloat = defaultTopMargin,
    fallbackTopInset: CGFloat = fallbackTopInset,
    unmeasuredFallback: CGFloat = unmeasuredFallbackHeight,
    maxCap: CGFloat? = nil
  ) -> CGFloat {
    let safeFallback = max(
      0,
      unmeasuredFallback.isFinite ? unmeasuredFallback : unmeasuredFallbackHeight
    )
    guard anchorY.isFinite, anchorY > 0 else {
      return applyCap(safeFallback, cap: maxCap)
    }
    let resolvedTop: CGFloat
    if let containerTop, containerTop.isFinite {
      resolvedTop = max(0, containerTop)
    } else {
      resolvedTop = max(0, fallbackTopInset.isFinite ? fallbackTopInset : Self.fallbackTopInset)
    }
    let safeMargin = max(0, topMargin.isFinite ? topMargin : 0)
    let room = max(0, anchorY - (resolvedTop + safeMargin))
    return applyCap(room, cap: maxCap)
  }

  /// 计算向下弹出菜单的最大可用高度（位于锚点下方、底部安全区之上）。
  static func maxHeightBelow(
    containerHeight: CGFloat,
    topOffset: CGFloat,
    bottomInset: CGFloat = 0,
    bottomMargin: CGFloat = defaultBottomMargin,
    unmeasuredFallback: CGFloat = unmeasuredFallbackHeight,
    maxCap: CGFloat? = nil
  ) -> CGFloat {
    let safeFallback = max(
      0,
      unmeasuredFallback.isFinite ? unmeasuredFallback : unmeasuredFallbackHeight
    )
    guard containerHeight.isFinite, containerHeight > 0 else {
      return applyCap(safeFallback, cap: maxCap)
    }
    let safeTopOffset = max(0, topOffset.isFinite ? topOffset : 0)
    let safeBottomInset = max(0, bottomInset.isFinite ? bottomInset : 0)
    let safeBottomMargin = max(0, bottomMargin.isFinite ? bottomMargin : 0)
    let room = max(0, containerHeight - safeTopOffset - safeBottomInset - safeBottomMargin)
    return applyCap(room, cap: maxCap)
  }

  /// 在 `maxHeight` 约束下适配自然内容高度：短内容紧贴，长内容滚动。
  static func fit(contentHeight: CGFloat, maxHeight: CGFloat) -> FloatingMenuFit {
    let safeContent = contentHeight.isFinite ? max(0, contentHeight) : 0
    let safeMax = maxHeight.isFinite ? max(0, maxHeight) : 0
    if safeContent <= safeMax {
      return FloatingMenuFit(height: safeContent, scrolls: false)
    }
    return FloatingMenuFit(height: safeMax, scrolls: true)
  }

  /// 扣除卡片内边距与固定 Header/Footer 后，留给中间滚动区域的可用高度。
  static func scrollRegionMaxHeight(
    cardMaxHeight: CGFloat,
    verticalPadding: CGFloat = defaultCardVerticalPadding,
    fixedHeaderHeight: CGFloat = 0,
    fixedFooterHeight: CGFloat = 0
  ) -> CGFloat {
    guard cardMaxHeight.isFinite, cardMaxHeight > 0 else { return 0 }
    let padding = verticalPadding.isFinite ? max(0, verticalPadding) : 0
    let header = fixedHeaderHeight.isFinite ? max(0, fixedHeaderHeight) : 0
    let footer = fixedFooterHeight.isFinite ? max(0, fixedFooterHeight) : 0
    return max(0, cardMaxHeight - padding - header - footer)
  }

  /// 判断当前剩余空间是否足以固定 Header/Footer；极端压缩时将整体放入滚动区以保证行可读。
  static func keepsPinnedChrome(
    cardMaxHeight: CGFloat,
    verticalPadding: CGFloat = defaultCardVerticalPadding,
    fixedChromeHeight: CGFloat,
    minimumListHeight: CGFloat = minimumPinnedListHeight
  ) -> Bool {
    let minList = minimumListHeight.isFinite ? max(0, minimumListHeight) : minimumPinnedListHeight
    return scrollRegionMaxHeight(
      cardMaxHeight: cardMaxHeight,
      verticalPadding: verticalPadding,
      fixedHeaderHeight: fixedChromeHeight
    ) >= minList
  }

  /// 将菜单宽度钳制在 `[minWidth, maxWidth]` 与容器水平安全边距内。
  static func clampedWidth(
    naturalWidth: CGFloat,
    minWidth: CGFloat,
    maxWidth: CGFloat,
    containerWidth: CGFloat,
    horizontalMargin: CGFloat = 12
  ) -> CGFloat {
    let safeMin = minWidth.isFinite ? max(0, minWidth) : 0
    let safeMax = maxWidth.isFinite ? max(safeMin, maxWidth) : safeMin
    let safeNatural = naturalWidth.isFinite ? max(0, naturalWidth) : 0
    let target = min(safeMax, max(safeMin, safeNatural))
    guard containerWidth.isFinite, containerWidth > 0 else { return target }
    let margin = horizontalMargin.isFinite ? max(0, horizontalMargin) : 0
    let available = max(0, containerWidth - margin * 2)
    return min(target, available)
  }

  /// 计算菜单左侧起始偏移，使其贴近锚点同时绝不溢出左右屏幕安全边距。
  static func leadingOffset(
    anchorMinX: CGFloat,
    anchorLeadInset: CGFloat,
    menuWidth: CGFloat,
    containerWidth: CGFloat,
    horizontalMargin: CGFloat = 12
  ) -> CGFloat {
    let margin = horizontalMargin.isFinite ? max(0, horizontalMargin) : 0
    guard containerWidth.isFinite, containerWidth > 0 else { return margin }
    let safeAnchorX = anchorMinX.isFinite ? anchorMinX : margin
    let safeLeadInset = anchorLeadInset.isFinite ? anchorLeadInset : 0
    let safeWidth = menuWidth.isFinite ? max(0, menuWidth) : 0
    let maxLeading = max(margin, containerWidth - margin - safeWidth)
    return max(margin, min(safeAnchorX - safeLeadInset, maxLeading))
  }

  private static func applyCap(_ value: CGFloat, cap: CGFloat?) -> CGFloat {
    guard let cap, cap.isFinite else { return value }
    return min(value, max(0, cap))
  }
}
