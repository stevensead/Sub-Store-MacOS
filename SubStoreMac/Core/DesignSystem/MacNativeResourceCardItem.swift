import AppKit

// MARK: - SF Symbol 进程内轻量缓存

@MainActor
private enum MacNativeSymbolCache {
  private struct Key: Hashable {
    let name: String
    let sizeTenths: Int
    let weightRaw: CGFloat
  }

  private static var cache: [Key: NSImage] = [:]

  static func image(
    systemName: String,
    pointSize: CGFloat,
    weight: NSFont.Weight
  ) -> NSImage? {
    let key = Key(
      name: systemName,
      sizeTenths: Int((pointSize * 10).rounded()),
      weightRaw: weight.rawValue
    )
    if let existing = cache[key] {
      return existing
    }
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    guard
      let image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
    else {
      return nil
    }
    image.isTemplate = true
    cache[key] = image
    return image
  }
}

// MARK: - 静态字体与段落样式缓存（0 帧内重复分配）

@MainActor
private enum MacNativeCardTypography {
  static let titleFont = SubStoreTypography.systemNSFont(13.5, weight: .semibold)
  static let subtitleFont = SubStoreTypography.systemNSFont(11.5, weight: .regular)
  static let tagFont = SubStoreTypography.systemNSFont(11, weight: .medium)
  static let metricPrimaryFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
  static let metricFaintFont = SubStoreTypography.systemNSFont(11, weight: .regular)
  static let metricTrailingFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
  static let buttonPrimaryFont = SubStoreTypography.systemNSFont(11.5, weight: .medium)
  static let buttonSecondaryFont = SubStoreTypography.systemNSFont(11.5, weight: .regular)
  static let reorderFont = SubStoreTypography.systemNSFont(10.5, weight: .medium)

  static let truncatingParagraph: NSParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    style.alignment = .left
    return style
  }()

  static let clippingParagraph: NSParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byClipping
    style.alignment = .left
    return style
  }()
}

// MARK: - 原生 NSMenu 便捷构造辅助

@MainActor
final class MacNativeClosureMenuItem: NSMenuItem {
  private let handler: () -> Void

  init(
    title: String,
    systemImage: String? = nil,
    isEnabled: Bool = true,
    isDestructive: Bool = false,
    action handler: @escaping () -> Void
  ) {
    self.handler = handler
    super.init(title: title, action: #selector(handleInvoke), keyEquivalent: "")
    self.target = self
    self.isEnabled = isEnabled
    if let systemImage {
      self.image = MacNativeSymbolCache.image(
        systemName: systemImage,
        pointSize: 13,
        weight: .regular
      )
    }
    if isDestructive {
      let attrs: [NSAttributedString.Key: Any] = [
        .foregroundColor: SubStorePalette.nsDanger,
        .font: NSFont.menuFont(ofSize: 0),
      ]
      self.attributedTitle = NSAttributedString(string: title, attributes: attrs)
    }
  }

  required init(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func handleInvoke() {
    handler()
  }
}

// MARK: - 原生硬件级复用卡片 Item（整卡 1 个 NSView，0 子视图树膨胀）

/// 卡片底槽按钮布局快照（供测试精确校验固定槽位顺序、可见性与几何坐标）。
nonisolated struct MacNativeCardFooterButtonLayoutSnapshot: Equatable, Sendable {
  let id: String
  let title: String?
  let isPrimary: Bool
  let isEnabled: Bool
  let alignsTrailing: Bool
  let frame: NSRect
}

@MainActor
final class MacNativeResourceCardItem: NSCollectionViewItem {
  static let reuseIdentifier = NSUserInterfaceItemIdentifier("MacNativeResourceCardItem")

  private let containerView = MacNativeCardContainerView()
  private var cardView: MacNativeCardView { containerView.cardView }

  var currentItemID: String? {
    cardView.currentModel?.id
  }

  var isReordering: Bool {
    cardView.currentModel?.isReordering == true
  }

  var currentFooterDensity: CardFooterDensity {
    cardView.resolvedDensity
  }

  var footerButtonLayoutSnapshots: [MacNativeCardFooterButtonLayoutSnapshot] {
    cardView.footerButtonLayoutSnapshots
  }

  override var isSelected: Bool {
    get { super.isSelected }
    set {
      // 卡片视觉选中态完全由业务模型 model.isSelected 控制，避免 NSCollectionView 拖拽启用 isSelectable 后产生异常系统高亮底色
      super.isSelected = newValue
    }
  }

  override var draggingImageComponents: [NSDraggingImageComponent] {
    let bounds = view.bounds
    guard bounds.width > 1, bounds.height > 1 else { return [] }
    let previousAlpha = view.alphaValue
    if previousAlpha < 0.99 {
      view.alphaValue = 1.0
    }
    defer {
      if previousAlpha < 0.99 {
        view.alphaValue = previousAlpha
      }
    }
    let image = NSImage(size: bounds.size)
    if let rep = view.bitmapImageRepForCachingDisplay(in: bounds) {
      view.cacheDisplay(in: bounds, to: rep)
      image.addRepresentation(rep)
    }
    let component = NSDraggingImageComponent(key: .icon)
    component.contents = image
    component.frame = NSRect(origin: .zero, size: bounds.size)
    return [component]
  }

  func setDragSourceDimmed(_ dimmed: Bool) {
    view.alphaValue = dimmed ? 0.45 : 1.0
  }

  override func loadView() {
    self.view = containerView
  }

  func configure(
    model: MacNativeCardModel,
    footerDensity: CardFooterDensity,
    callbacks: MacNativeResourceGridCallbacks
  ) {
    view.alphaValue = 1.0
    containerView.refreshGlassSurfaceIfNeeded()
    cardView.configure(model: model, footerDensity: footerDensity, callbacks: callbacks)
  }

  func refreshAppearanceForThemeChange() {
    containerView.refreshGlassSurfaceIfNeeded()
    cardView.needsDisplay = true
  }

  override func apply(_ layoutAttributes: NSCollectionViewLayoutAttributes) {
    super.apply(layoutAttributes)
    cardView.updateDensityForWidth(layoutAttributes.frame.width)
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    view.alphaValue = 1.0
    cardView.prepareForReuse()
  }
}

/// 卡片容器视图：
/// - 默认纯色/渐变/亚克力模式下零额外玻璃层，保持单层极速渲染；
/// - 流光 + 液态玻璃模式下，底层挂载原生 `NSGlassEffectView`（macOS 26+，macOS 15 回退 `NSVisualEffectView`）
///   直接折射背后的 4×4 丝绸流光，上层 `MacNativeCardView` 负责高光折射边框、内容文字与交互。
@MainActor
private final class MacNativeCardContainerView: NSView {
  let cardView = MacNativeCardView()
  private var glassBackdropView: NSView?
  private var isForwardingMouseEvent = false

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override var isOpaque: Bool {
    !SubStoreThemeRuntime.snapshot.backdrop.isThemed
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    clipsToBounds = true
    layer?.masksToBounds = true
    cardView.autoresizingMask = [.width, .height]
    addSubview(cardView)
    refreshGlassSurfaceIfNeeded()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func mouseDown(with event: NSEvent) {
    if cardView.currentModel?.isReordering == true {
      cardView.clearInteractionTracking()
      super.mouseDown(with: event)
      return
    }
    guard !isForwardingMouseEvent else {
      super.mouseDown(with: event)
      return
    }
    isForwardingMouseEvent = true
    defer { isForwardingMouseEvent = false }
    cardView.mouseDown(with: event)
  }

  override func mouseDragged(with event: NSEvent) {
    if cardView.currentModel?.isReordering == true {
      super.mouseDragged(with: event)
      return
    }
    guard !isForwardingMouseEvent else {
      super.mouseDragged(with: event)
      return
    }
    isForwardingMouseEvent = true
    defer { isForwardingMouseEvent = false }
    cardView.mouseDragged(with: event)
  }

  override func mouseUp(with event: NSEvent) {
    if cardView.currentModel?.isReordering == true {
      cardView.clearInteractionTracking()
      super.mouseUp(with: event)
      return
    }
    guard !isForwardingMouseEvent else {
      super.mouseUp(with: event)
      return
    }
    isForwardingMouseEvent = true
    defer { isForwardingMouseEvent = false }
    cardView.mouseUp(with: event)
  }

  override func rightMouseDown(with event: NSEvent) {
    if cardView.currentModel?.isReordering == true {
      return
    }
    guard !isForwardingMouseEvent else {
      super.rightMouseDown(with: event)
      return
    }
    isForwardingMouseEvent = true
    defer { isForwardingMouseEvent = false }
    cardView.rightMouseDown(with: event)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    if cardView.currentModel?.isReordering == true {
      return nil
    }
    return cardView.menu(for: event)
  }

  override func accessibilityIdentifier() -> String {
    cardView.accessibilityIdentifier()
  }

  override func accessibilityLabel() -> String? {
    cardView.accessibilityLabel()
  }

  override func layout() {
    super.layout()
    glassBackdropView?.frame = bounds
    cardView.frame = bounds
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshGlassSurfaceIfNeeded()
    cardView.needsDisplay = true
  }

  func refreshGlassSurfaceIfNeeded() {
    let snap = SubStoreThemeRuntime.snapshot
    let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    let wantsPureGlass =
      snap.backdrop.isThemed && snap.material == .liquidGlass && !reduceTransparency
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

    if wantsPureGlass {
      let glassView: NSView
      if let existing = glassBackdropView {
        glassView = existing
      } else {
        let created = makeGlassBackdropView()
        created.autoresizingMask = [.width, .height]
        created.frame = bounds
        addSubview(created, positioned: .below, relativeTo: cardView)
        glassBackdropView = created
        glassView = created
      }
      glassView.isHidden = false
      if #available(macOS 26.0, *), let nativeGlass = glassView as? NSGlassEffectView {
        nativeGlass.cornerRadius = SubStoreMetrics.Radius.resourceCard
        nativeGlass.tintColor =
          isDark
          ? NSColor.black.withAlphaComponent(0.14)
          : NSColor.white.withAlphaComponent(0.18)
      }
    } else {
      glassBackdropView?.isHidden = true
    }
  }

  private func makeGlassBackdropView() -> NSView {
    if #available(macOS 26.0, *) {
      let glass = NSGlassEffectView(frame: bounds)
      glass.cornerRadius = SubStoreMetrics.Radius.resourceCard
      return glass
    }
    let effect = NSVisualEffectView(frame: bounds)
    effect.material = .hudWindow
    effect.blendingMode = .withinWindow
    effect.state = .followsWindowActiveState
    effect.wantsLayer = true
    effect.layer?.cornerRadius = SubStoreMetrics.Radius.resourceCard
    effect.layer?.masksToBounds = true
    return effect
  }
}

// MARK: - 单层极速自绘方案 A 卡片视图（isOpaque = true，0 子 NSView，0 离屏裁剪）

@MainActor
private final class MacNativeCardView: NSView {
  private struct CachedFooterButton {
    let model: MacNativeCardFooterButtonModel
    let displayTitle: String?
    let width: CGFloat
    let frame: NSRect
  }

  private(set) var currentModel: MacNativeCardModel?
  private var currentDensity: CardFooterDensity = .standard
  private var callbacks = MacNativeResourceGridCallbacks()

  var resolvedDensity: CardFooterDensity {
    currentDensity
  }

  var footerButtonLayoutSnapshots: [MacNativeCardFooterButtonLayoutSnapshot] {
    recomputeHitRectsIfNeeded()
    return layoutButtons.map {
      MacNativeCardFooterButtonLayoutSnapshot(
        id: $0.model.id,
        title: $0.displayTitle,
        isPrimary: $0.model.isPrimary,
        isEnabled: $0.model.isEnabled,
        alignsTrailing: $0.model.alignsTrailing,
        frame: $0.frame
      )
    }
  }

  // 图标异步加载状态
  private var currentIconURL: URL?
  private var remoteIconImage: NSImage?
  private var iconLoadTask: Task<Void, Never>?

  // 仅在 configure 时计算一次的测量缓存（缩放帧 0 次文本测量！）
  private var cachedBadgeWidth: CGFloat = 24
  private var cachedSubtitleWidth: CGFloat = 0
  private var cachedTagWidths: [CGFloat] = []
  private var cachedMetricTrailingWidth: CGFloat = 0
  private var cachedVisibleButtons:
    [(model: MacNativeCardFooterButtonModel, title: String?, width: CGFloat)] = []

  // 当前交互布局命中区缓存
  private var layoutButtons: [CachedFooterButton] = []
  private var toggleRect: NSRect = .zero
  private var iconRect: NSRect = NSRect(x: 12, y: 10, width: 32, height: 32)
  private var lastLayoutWidth: CGFloat = -1
  private var lastLayoutHeight: CGFloat = -1

  // 按压交互状态
  private var pressedButtonIndex: Int?
  private var isTrackingToggle = false
  private var isTrackingMainTap = false
  private var needsRedrawAfterReuse = false

  // 按需懒创建的转圈指示器（99.9% 卡片为 nil，0 开销）
  private var lazySpinner: NSProgressIndicator?

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override var isOpaque: Bool {
    !SubStoreThemeRuntime.snapshot.backdrop.isThemed
  }

  override func resetCursorRects() {
    super.resetCursorRects()
    if currentModel?.isReordering == true {
      addCursorRect(bounds, cursor: .openHand)
    }
  }

  func clearInteractionTracking() {
    if let idx = pressedButtonIndex {
      pressedButtonIndex = nil
      if idx < layoutButtons.count {
        setNeedsDisplay(layoutButtons[idx].frame)
      }
    }
    isTrackingToggle = false
    isTrackingMainTap = false
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    clipsToBounds = true
    layer?.masksToBounds = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    iconLoadTask?.cancel()
    iconLoadTask = nil
    pressedButtonIndex = nil
    isTrackingToggle = false
    isTrackingMainTap = false
    needsRedrawAfterReuse = true
    lastLayoutWidth = -1
    lastLayoutHeight = -1
    lazySpinner?.stopAnimation(nil)
    lazySpinner?.isHidden = true
  }

  func updateDensityForWidth(_ width: CGFloat) {
    let nextDensity = CardFooterDensity.resolve(cardWidth: width, current: currentDensity)
    if nextDensity != currentDensity {
      currentDensity = nextDensity
      if let model = currentModel {
        rebuildCachedButtons(for: model)
        lastLayoutWidth = -1
        recomputeHitRectsIfNeeded()
        needsDisplay = true
      }
    }
  }

  func configure(
    model: MacNativeCardModel,
    footerDensity: CardFooterDensity,
    callbacks: MacNativeResourceGridCallbacks
  ) {
    self.callbacks = callbacks
    let densityChanged = currentDensity != footerDensity
    currentDensity = footerDensity

    if currentModel == model && !densityChanged {
      if needsRedrawAfterReuse {
        needsRedrawAfterReuse = false
        recomputeHitRectsIfNeeded()
        needsDisplay = true
      }
      return
    }
    needsRedrawAfterReuse = false
    let oldIconURL = currentModel?.iconURL
    let reorderingChanged = currentModel?.isReordering != model.isReordering
    currentModel = model
    if model.isReordering {
      clearInteractionTracking()
    }
    if reorderingChanged {
      window?.invalidateCursorRects(for: self)
    }

    setAccessibilityIdentifier(model.accessibilityIdentifier)
    setAccessibilityLabel(model.title)

    // 预计算静态文本宽度（仅在数据变化时跑一次，resize 0 次调用！）
    cachedBadgeWidth = Self.measureBadgeWidth(text: model.trailingBadgeText, hasIcon: false)
    cachedSubtitleWidth = Self.measureTextWidth(
      model.subtitle, font: MacNativeCardTypography.subtitleFont)
    cachedTagWidths = model.tags.prefix(4).map { tag in
      Self.measureBadgeWidth(text: tag.text, hasIcon: tag.systemImage != nil)
    }
    if let trailing = model.metricBand?.trailingText, !trailing.isEmpty {
      cachedMetricTrailingWidth = Self.measureTextWidth(
        trailing,
        font: MacNativeCardTypography.metricTrailingFont
      )
    } else {
      cachedMetricTrailingWidth = 0
    }
    rebuildCachedButtons(for: model)

    if oldIconURL != model.iconURL || currentIconURL == nil {
      configureRemoteIcon(urlString: model.iconURL)
    }

    updateSpinnerVisibility(for: model)
    lastLayoutWidth = -1
    recomputeHitRectsIfNeeded()
    needsDisplay = true
  }

  private func rebuildCachedButtons(for model: MacNativeCardModel) {
    guard model.selectionFooterHint == nil else {
      cachedVisibleButtons = []
      return
    }
    cachedVisibleButtons = model.footerButtons.compactMap { btn in
      if btn.expandedOnly && currentDensity != .expanded {
        return nil
      }
      let compact = btn.compactWhenStandard && currentDensity == .standard
      let displayTitle = compact ? nil : btn.title
      let width: CGFloat
      if let title = displayTitle, !title.isEmpty {
        let font =
          btn.isPrimary
          ? MacNativeCardTypography.buttonPrimaryFont
          : MacNativeCardTypography.buttonSecondaryFont
        let textW = Self.measureTextWidth(title, font: font)
        width = 8 + 13 + 4 + textW + 8
      } else {
        width = 26
      }
      return (btn, displayTitle, width)
    }
  }

  private func updateSpinnerVisibility(for model: MacNativeCardModel) {
    let needsMetricSpinner = model.metricBand?.isLoading == true
    let needsButtonSpinner = cachedVisibleButtons.contains { $0.model.isBusy }
    guard needsMetricSpinner || needsButtonSpinner else {
      lazySpinner?.stopAnimation(nil)
      lazySpinner?.isHidden = true
      return
    }
    let spinner: NSProgressIndicator
    if let existing = lazySpinner {
      spinner = existing
    } else {
      let created = NSProgressIndicator()
      created.style = .spinning
      created.controlSize = .mini
      created.isDisplayedWhenStopped = false
      addSubview(created)
      lazySpinner = created
      spinner = created
    }
    spinner.isHidden = false
    spinner.startAnimation(nil)
  }

  private func configureRemoteIcon(urlString: String?) {
    iconLoadTask?.cancel()
    iconLoadTask = nil
    let normalized = ResourceIconURLNormalizer.normalize(urlString)
    currentIconURL = normalized

    guard let url = normalized else {
      remoteIconImage = nil
      return
    }
    if let cached = ResourceIconMemoryCache.shared.image(for: url) {
      remoteIconImage = cached
      return
    }
    remoteIconImage = nil
    guard !ResourceIconMemoryCache.shared.isFailed(for: url) else { return }

    iconLoadTask = Task { [weak self] in
      guard let data = await ResourceIconLoader.shared.loadData(for: url) else {
        ResourceIconMemoryCache.shared.markFailed(for: url)
        return
      }
      guard !Task.isCancelled else { return }
      let cgImage = await Task.detached(priority: .utility) {
        ResourceIconURLNormalizer.decodeThumbnailCGImage(from: data, maxPixelSize: 128)
      }.value
      guard !Task.isCancelled else { return }

      let decoded: NSImage?
      if let cgImage {
        decoded = NSImage(
          cgImage: cgImage,
          size: NSSize(width: CGFloat(cgImage.width) / 2, height: CGFloat(cgImage.height) / 2)
        )
      } else {
        decoded = ResourceIconURLNormalizer.decodeFallbackNSImage(from: data)
      }

      guard let decoded else {
        ResourceIconMemoryCache.shared.markFailed(for: url)
        return
      }
      ResourceIconMemoryCache.shared.store(decoded, for: url)
      guard let self, self.currentIconURL == url else { return }
      self.remoteIconImage = decoded
      self.setNeedsDisplay(self.iconRect)
    }
  }

  override func setFrameSize(_ newSize: NSSize) {
    let sizeChanged =
      abs(newSize.width - bounds.width) > 0.5 || abs(newSize.height - bounds.height) > 0.5
    super.setFrameSize(newSize)
    if sizeChanged {
      updateDensityForWidth(newSize.width)
      recomputeHitRectsIfNeeded()
      needsDisplay = true
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  private func recomputeHitRectsIfNeeded() {
    let w = bounds.width
    let h = bounds.height
    guard w > 1, h > 1 else { return }
    if abs(w - lastLayoutWidth) < 0.5 && abs(h - lastLayoutHeight) < 0.5 {
      return
    }
    lastLayoutWidth = w
    lastLayoutHeight = h

    guard let model = currentModel else {
      layoutButtons = []
      toggleRect = .zero
      return
    }

    let footerH = SubStoreResourceCardHeight.footer
    let mainH = max(44, h - footerH)
    let padX: CGFloat = 12
    let topY: CGFloat = model.isReordering ? 27 : 10

    iconRect = NSRect(x: padX, y: topY, width: 32, height: 32)

    if model.toggleState != nil {
      let rightInset: CGFloat = model.selectionIndicator != nil ? (16 + 6) : 0
      toggleRect = NSRect(x: w - padX - rightInset - 30, y: topY + 1, width: 30, height: 17)
    } else {
      toggleRect = .zero
    }

    // 底槽按钮位置
    let footerInnerY = mainH + SubStoreMetrics.Size.hairline
    let footerInnerH = footerH - SubStoreMetrics.Size.hairline
    let btnH: CGFloat = 25
    let btnY = (footerInnerY + (footerInnerH - btnH) * 0.5).rounded()
    let footerPadX: CGFloat = 8
    let spacing: CGFloat = 4

    var trailingX = w - footerPadX
    var trailingBuilt: [CachedFooterButton] = []
    for item in cachedVisibleButtons.reversed() where item.model.alignsTrailing {
      trailingX -= item.width
      let rect = NSRect(x: trailingX, y: btnY, width: item.width, height: btnH)
      trailingBuilt.append(
        CachedFooterButton(
          model: item.model, displayTitle: item.title, width: item.width, frame: rect)
      )
      trailingX -= spacing
    }

    let maxLeadingX = trailingBuilt.isEmpty ? (w - footerPadX) : trailingX
    var leadingX = footerPadX
    var built: [CachedFooterButton] = []
    built.reserveCapacity(cachedVisibleButtons.count)
    for item in cachedVisibleButtons where !item.model.alignsTrailing {
      if leadingX + item.width <= maxLeadingX {
        let rect = NSRect(x: leadingX, y: btnY, width: item.width, height: btnH)
        built.append(
          CachedFooterButton(
            model: item.model, displayTitle: item.title, width: item.width, frame: rect)
        )
        leadingX += item.width + spacing
      }
    }
    built.append(contentsOf: trailingBuilt.reversed())
    layoutButtons = built

    // 按需定位转圈指示器
    if let spinner = lazySpinner, !spinner.isHidden {
      if let busyBtn = layoutButtons.first(where: { $0.model.isBusy }) {
        spinner.frame = NSRect(
          x: busyBtn.frame.minX + 8,
          y: (busyBtn.frame.midY - 5.5).rounded(),
          width: 11,
          height: 11
        )
      } else if model.metricBand?.isLoading == true {
        spinner.frame = NSRect(x: padX, y: topY + 46, width: 12, height: 12)
      }
    }
  }

  // MARK: - 极速单层绘制（0 子 NSView、0 离屏 Pass、100% 方案 A 还原）

  override func draw(_ dirtyRect: NSRect) {
    let clippedDirty = dirtyRect.intersection(bounds)
    guard !clippedDirty.isEmpty else { return }

    guard let model = currentModel, let ctx = NSGraphicsContext.current?.cgContext else {
      SubStorePalette.nsDesk.setFill()
      clippedDirty.fill()
      return
    }
    recomputeHitRectsIfNeeded()

    let w = bounds.width
    let h = bounds.height
    let r = SubStoreMetrics.Radius.resourceCard
    let footerH = SubStoreResourceCardHeight.footer
    let mainH = max(44, h - footerH)
    let padX: CGFloat = 12

    let themeSnapshot = SubStoreThemeRuntime.snapshot
    let isThemed = themeSnapshot.backdrop.isThemed
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    let isPureLiquidGlass =
      isThemed && themeSnapshot.material == .liquidGlass && !reduceTransparency

    // 1. 工作台底色填充（流光模式下保持透明以透出主浮卡与底层丝绸流光，默认模式严格裁剪在 bounds 内）
    if !isThemed {
      SubStorePalette.nsSolidDesk.setFill()
      clippedDirty.fill()
    }

    // 2. 卡片圆角剪裁路径（仅在当前 2D 上下文内轻路径裁切，不触发 CoreAnimation 离屏缓冲！）
    let cardPath = NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r)
    ctx.saveGState()
    cardPath.addClip()

    // 主体区背景（支持普通白/暗卡、三档剩余流量进度底色与纯液态玻璃透明底）
    let mainRect = NSRect(x: 0, y: 0, width: w, height: mainH)
    if let progressBg = model.progressBackground {
      if !isPureLiquidGlass {
        SubStorePalette.nsProgressCardBase.setFill()
        mainRect.fill()
      }
      if let remaining = progressBg.remainingFraction, remaining > 0 {
        let clamped = CGFloat(min(max(remaining, 0), 1))
        let fillRect = NSRect(x: 0, y: 0, width: (w * clamped).rounded(), height: mainH)
        Self.progressBackgroundColor(for: remaining).setFill()
        fillRect.fill()
      }
    } else if !isPureLiquidGlass {
      SubStorePalette.nsCard.setFill()
      mainRect.fill()
    }

    // 流光模式下按四档卡片材质叠加质感（纯液态玻璃底层交由原生 NSGlassEffectView 折射）
    if isThemed {
      let accent = themeSnapshot.palette.resolvedControlNSColor(dark: isDark)
      switch themeSnapshot.material {
      case .solid:
        break
      case .gradient:
        if let gradient = NSGradient(colors: [
          accent.withAlphaComponent(isDark ? 0.14 : 0.09),
          accent.withAlphaComponent(isDark ? 0.03 : 0.02),
          .clear,
        ]) {
          gradient.draw(in: mainRect, angle: 315)
        }
      case .acrylic:
        accent.withAlphaComponent(isDark ? 0.05 : 0.03).setFill()
        mainRect.fill()
      case .liquidGlass:
        if !reduceTransparency {
          // 仅叠极微弱的对角折射光泽，绝不用闷白/闷黑遮住原生液态玻璃透镜效果
          if let specular = NSGradient(colors: [
            NSColor.white.withAlphaComponent(isDark ? 0.10 : 0.24),
            .clear,
            accent.withAlphaComponent(isDark ? 0.06 : 0.05),
          ]) {
            specular.draw(in: bounds, angle: 315)
          }
        }
      }
    }

    if model.isSelected {
      SubStorePalette.nsControlTint.setFill()
      mainRect.fill()
    }

    // 底部操作槽背景 + 0.5pt 顶分割线（纯液态玻璃下仅叠加极轻薄玻璃分隔层）
    let footerRect = NSRect(x: 0, y: mainH, width: w, height: footerH)
    if isPureLiquidGlass {
      (isDark
        ? NSColor.black.withAlphaComponent(0.10)
        : NSColor.white.withAlphaComponent(0.14))
        .setFill()
      footerRect.fill()
    } else {
      SubStorePalette.nsCardFooter.setFill()
      footerRect.fill()
    }

    (isPureLiquidGlass
      ? (isDark ? NSColor.white.withAlphaComponent(0.12) : NSColor.white.withAlphaComponent(0.45))
      : SubStorePalette.nsLineSubtle)
      .setFill()
    NSRect(x: 0, y: mainH, width: w, height: SubStoreMetrics.Size.hairline).fill()

    ctx.restoreGState()

    // 3. 卡片外描边（正常 0.5pt 发丝线 / 纯液态玻璃镜面折射高光边 / 选中 1pt 主题色 / 排序虚线）
    let strokeRect = bounds.insetBy(dx: 0.5, dy: 0.5)
    let strokePath = NSBezierPath(roundedRect: strokeRect, xRadius: r - 0.5, yRadius: r - 0.5)
    if model.isReordering {
      SubStorePalette.nsControl.multiplyingAlpha(by: 0.45).setStroke()
      strokePath.lineWidth = 1
      let dash: [CGFloat] = [4, 3]
      strokePath.setLineDash(dash, count: 2, phase: 0)
      strokePath.stroke()
    } else if model.isSelected {
      SubStorePalette.nsControl.setStroke()
      strokePath.lineWidth = 1.0
      strokePath.stroke()
    } else if isPureLiquidGlass {
      let accent = themeSnapshot.palette.resolvedControlNSColor(dark: isDark)
      (isDark
        ? NSColor.white.withAlphaComponent(0.28)
        : NSColor.white.withAlphaComponent(0.86))
        .setStroke()
      strokePath.lineWidth = 0.9
      strokePath.stroke()

      let innerRect = bounds.insetBy(dx: 1.0, dy: 1.0)
      let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: r - 1.0, yRadius: r - 1.0)
      accent.withAlphaComponent(isDark ? 0.22 : 0.18).setStroke()
      innerPath.lineWidth = 0.5
      innerPath.stroke()
    } else if isThemed, themeSnapshot.material == .gradient {
      let accent = themeSnapshot.palette.resolvedControlNSColor(dark: isDark)
      accent.withAlphaComponent(isDark ? 0.24 : 0.20).setStroke()
      strokePath.lineWidth = 0.75
      strokePath.stroke()
    } else {
      SubStorePalette.nsLine.setStroke()
      strokePath.lineWidth = SubStoreMetrics.Size.hairline
      strokePath.stroke()
    }

    // 4. 拖拽排序提示栏
    var cursorY: CGFloat = 10
    if model.isReordering {
      if let icon = MacNativeSymbolCache.image(
        systemName: "line.3.horizontal", pointSize: 10, weight: .semibold
      ) {
        drawTintedImage(
          icon,
          in: NSRect(x: padX, y: cursorY + 1, width: 11, height: 11),
          color: SubStorePalette.nsControl
        )
      }
      drawText(
        L10n.tr("按住拖动排序"),
        in: NSRect(x: padX + 16, y: cursorY - 1, width: w - padX * 2 - 16, height: 14),
        font: MacNativeCardTypography.reorderFont,
        color: SubStorePalette.nsControl,
        paragraph: MacNativeCardTypography.truncatingParagraph
      )
      cursorY += 17
    }

    // 5. 顶区：32×32 图标 + 标题 + 右侧徽章/开关/勾选 + 副标题 + 标签
    drawIconTile(model: model, in: iconRect, ctx: ctx)

    let textStartX = padX + 32 + 9
    var trailingX = w - padX

    if let isChecked = model.selectionIndicator {
      let checkSize: CGFloat = 16
      trailingX -= checkSize
      if let img = MacNativeSymbolCache.image(
        systemName: isChecked ? "checkmark.circle.fill" : "circle",
        pointSize: 15,
        weight: .medium
      ) {
        drawTintedImage(
          img,
          in: NSRect(x: trailingX, y: cursorY + 1, width: checkSize, height: checkSize),
          color: isChecked ? SubStorePalette.nsControl : SubStorePalette.nsFaint
        )
      }
      trailingX -= 6
    }

    if let toggleOn = model.toggleState {
      let switchW: CGFloat = 30
      let switchH: CGFloat = 17
      trailingX -= switchW
      drawSoftSwitch(
        isOn: toggleOn,
        in: NSRect(x: trailingX, y: cursorY + 1, width: switchW, height: switchH),
        isDisabled: model.isReordering
      )
      trailingX -= 6
    }

    // 右侧类型/状态徽章
    trailingX -= cachedBadgeWidth
    drawBadge(
      text: model.trailingBadgeText,
      systemImage: nil,
      style: model.trailingBadgeStyle,
      in: NSRect(x: trailingX, y: cursorY, width: cachedBadgeWidth, height: 18)
    )

    // 标题
    let titleWidth = max(40, trailingX - 6 - textStartX)
    drawText(
      model.title,
      in: NSRect(x: textStartX, y: cursorY, width: titleWidth, height: 18),
      font: MacNativeCardTypography.titleFont,
      color: SubStorePalette.nsInk,
      paragraph: MacNativeCardTypography.truncatingParagraph
    )

    // 副标题 + 最多 4 枚标签胶囊
    let secondRowY = cursorY + 20
    let secondRowMaxX = w - padX
    var visibleTagCount = 0
    var totalTagsWidth: CGFloat = 0
    for tagW in cachedTagWidths {
      let nextTotal = totalTagsWidth + (visibleTagCount == 0 ? 0 : 4) + tagW
      if textStartX + 64 + 6 + nextTotal <= secondRowMaxX {
        visibleTagCount += 1
        totalTagsWidth = nextTotal
      } else {
        break
      }
    }

    let maxSubW =
      visibleTagCount == 0
      ? max(40, secondRowMaxX - textStartX)
      : max(40, secondRowMaxX - textStartX - totalTagsWidth - 5)
    let actualSubW = min(maxSubW, cachedSubtitleWidth)
    drawText(
      model.subtitle,
      in: NSRect(x: textStartX, y: secondRowY + 1.5, width: actualSubW, height: 15),
      font: MacNativeCardTypography.subtitleFont,
      color: SubStorePalette.nsInk3,
      paragraph: MacNativeCardTypography.truncatingParagraph
    )

    var tagX = textStartX + actualSubW + 5
    for idx in 0..<visibleTagCount {
      let tag = model.tags[idx]
      let tagW = cachedTagWidths[idx]
      drawBadge(
        text: tag.text,
        systemImage: tag.systemImage,
        style: .tag,
        in: NSRect(x: tagX, y: secondRowY, width: tagW, height: 18)
      )
      tagX += tagW + 4
    }

    // 6. 中区数据带（订阅流量 / 分享有效期）
    if let metric = model.metricBand {
      let metricY = cursorY + 44
      let metricWidth = w - padX * 2
      let textX = padX + (metric.isLoading ? 17 : 0)

      if let trailing = metric.trailingText, !trailing.isEmpty {
        drawText(
          trailing,
          in: NSRect(
            x: w - padX - cachedMetricTrailingWidth,
            y: metricY + 0.5,
            width: cachedMetricTrailingWidth,
            height: 15
          ),
          font: MacNativeCardTypography.metricTrailingFont,
          color: SubStorePalette.nsInk3,
          paragraph: MacNativeCardTypography.clippingParagraph
        )
      }

      let primaryW = max(
        40,
        (w - padX) - textX - (cachedMetricTrailingWidth > 0 ? cachedMetricTrailingWidth + 6 : 0)
      )
      let primaryFont =
        metric.primaryTone == .faint
        ? MacNativeCardTypography.metricFaintFont
        : MacNativeCardTypography.metricPrimaryFont
      let primaryColor: NSColor =
        switch metric.primaryTone {
        case .normal: SubStorePalette.nsInk2
        case .faint: SubStorePalette.nsFaint
        case .ok: SubStorePalette.nsSuccess
        case .warn: SubStorePalette.nsWarning
        case .bad: SubStorePalette.nsDanger
        }
      drawText(
        metric.primaryText,
        in: NSRect(x: textX, y: metricY, width: primaryW, height: 15),
        font: primaryFont,
        color: primaryColor,
        paragraph: MacNativeCardTypography.truncatingParagraph
      )

      if let progress = metric.progress {
        let barY = metricY + 18
        let barH: CGFloat = 4
        let trackRect = NSRect(x: padX, y: barY, width: metricWidth, height: barH)
        SubStorePalette.nsRingTrack.setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2).fill()

        let clamped = CGFloat(min(max(progress, 0), 1))
        if clamped > 0 {
          let fillW = max(4, (metricWidth * clamped).rounded())
          let fillRect = NSRect(x: padX, y: barY, width: fillW, height: barH)
          Self.progressBarNSColor(for: metric.progressColorKind).setFill()
          NSBezierPath(roundedRect: fillRect, xRadius: 2, yRadius: 2).fill()
        }
      }
    }

    // 7. 底槽操作按钮组（或多选态提示）
    if let selectionHint = model.selectionFooterHint {
      let footerMidY =
        mainH + SubStoreMetrics.Size.hairline + (footerH - SubStoreMetrics.Size.hairline) * 0.5
      let tint = model.isSelected ? SubStorePalette.nsControl : SubStorePalette.nsInk3
      if let img = MacNativeSymbolCache.image(
        systemName: model.isSelected ? "checkmark.circle.fill" : "circle",
        pointSize: 11.5,
        weight: .medium
      ) {
        drawTintedImage(
          img,
          in: NSRect(x: 12, y: (footerMidY - 6).rounded(), width: 12, height: 12),
          color: tint
        )
      }
      drawText(
        selectionHint,
        in: NSRect(x: 30, y: (footerMidY - 7.5).rounded(), width: w - 42, height: 15),
        font: MacNativeCardTypography.subtitleFont,
        color: tint,
        paragraph: MacNativeCardTypography.truncatingParagraph
      )
    } else {
      for (idx, btn) in layoutButtons.enumerated() {
        drawFooterButton(
          btn,
          isPressed: !model.isReordering && pressedButtonIndex == idx,
          isDisabledByReordering: model.isReordering
        )
      }
    }
  }

  // MARK: - 轻量绘制辅助

  private func drawIconTile(model: MacNativeCardModel, in rect: NSRect, ctx: CGContext) {
    let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
    SubStorePalette.nsSubtle.setFill()
    path.fill()

    if let img = remoteIconImage {
      ctx.saveGState()
      path.addClip()
      if model.isIconColor {
        img.draw(
          in: rect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true,
          hints: nil)
      } else {
        drawTintedImage(img, in: rect, color: SubStorePalette.nsInk2)
      }
      ctx.restoreGState()
    } else if let symbol = MacNativeSymbolCache.image(
      systemName: model.fallbackSystemImage,
      pointSize: 14,
      weight: .medium
    ) {
      let iconSize: CGFloat = 16
      let symbolRect = NSRect(
        x: rect.minX + ((rect.width - iconSize) * 0.5).rounded(),
        y: rect.minY + ((rect.height - iconSize) * 0.5).rounded(),
        width: iconSize,
        height: iconSize
      )
      drawTintedImage(symbol, in: symbolRect, color: SubStorePalette.nsInk2)
    }

    SubStorePalette.nsLineSubtle.setStroke()
    let borderPath = NSBezierPath(
      roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 7.75, yRadius: 7.75)
    borderPath.lineWidth = SubStoreMetrics.Size.hairline
    borderPath.stroke()
  }

  private func drawBadge(
    text: String,
    systemImage: String?,
    style: MacNativeBadgeStyle,
    in rect: NSRect
  ) {
    let path = NSBezierPath(
      roundedRect: rect.insetBy(dx: 0.25, dy: 0.25),
      xRadius: SubStoreMetrics.Radius.tag,
      yRadius: SubStoreMetrics.Radius.tag
    )
    let fgColor: NSColor
    switch style {
    case .tag:
      fgColor = SubStorePalette.nsInk3
      SubStorePalette.nsLineStrong.setStroke()
      path.lineWidth = SubStoreMetrics.Size.hairline
      path.stroke()
    case .pill(let tone):
      let pair = Self.pillColors(for: tone)
      fgColor = pair.fg
      pair.bg.setFill()
      path.fill()
    }

    var textX = rect.minX + 6
    if let systemImage,
      let img = MacNativeSymbolCache.image(systemName: systemImage, pointSize: 10, weight: .medium)
    {
      drawTintedImage(
        img,
        in: NSRect(x: textX, y: rect.minY + 3.5, width: 11, height: 11),
        color: fgColor
      )
      textX += 14
    }
    drawText(
      text,
      in: NSRect(x: textX, y: rect.minY + 2, width: rect.maxX - textX - 5, height: 14),
      font: MacNativeCardTypography.tagFont,
      color: fgColor,
      paragraph: MacNativeCardTypography.clippingParagraph
    )
  }

  private func drawFooterButton(
    _ button: CachedFooterButton,
    isPressed: Bool,
    isDisabledByReordering: Bool
  ) {
    let rect = button.frame
    let model = button.model
    let effectiveEnabled = model.isEnabled && !isDisabledByReordering
    let effectivePressed = effectiveEnabled && isPressed
    let alphaFactor: CGFloat =
      isDisabledByReordering ? 0.40 : (effectivePressed ? 0.76 : (effectiveEnabled ? 1.0 : 0.45))

    let fg: NSColor
    if model.isPrimary {
      fg = SubStorePalette.nsPrimaryInk.multiplyingAlpha(by: alphaFactor)
      let bgPath = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
      // 保留 nsPrimaryBg 原生浅透明底色（浅色 0.09 / 深色 0.32），按压/禁用态仅按原透明度比例缩放
      let bgColor =
        isDisabledByReordering
        ? SubStorePalette.nsPrimaryBg.multiplyingAlpha(by: 0.40)
        : (effectivePressed
          ? SubStorePalette.nsPrimaryBg.multiplyingAlpha(by: 0.76)
          : (effectiveEnabled
            ? SubStorePalette.nsPrimaryBg
            : SubStorePalette.nsPrimaryBg.multiplyingAlpha(by: 0.45)))
      bgColor.setFill()
      bgPath.fill()
      SubStorePalette.nsPrimaryBorder.multiplyingAlpha(by: alphaFactor).setStroke()
      bgPath.lineWidth = SubStoreMetrics.Size.hairline
      bgPath.stroke()
    } else {
      fg = (effectivePressed ? SubStorePalette.nsInk : SubStorePalette.nsInk2)
        .multiplyingAlpha(by: alphaFactor)
      if effectivePressed {
        let bgPath = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        SubStorePalette.nsHover.setFill()
        bgPath.fill()
      }
    }

    let iconSize: CGFloat = 13
    if let title = button.displayTitle, !title.isEmpty {
      let iconX = rect.minX + 8
      if !model.isBusy,
        let img = MacNativeSymbolCache.image(
          systemName: model.systemImage,
          pointSize: 11.5,
          weight: model.isPrimary ? .medium : .regular
        )
      {
        drawTintedImage(
          img,
          in: NSRect(
            x: iconX, y: (rect.midY - iconSize * 0.5).rounded(), width: iconSize, height: iconSize),
          color: fg
        )
      }
      let textX = iconX + iconSize + 4
      let font =
        model.isPrimary
        ? MacNativeCardTypography.buttonPrimaryFont
        : MacNativeCardTypography.buttonSecondaryFont
      drawText(
        title,
        in: NSRect(
          x: textX, y: (rect.midY - 7.5).rounded(), width: rect.maxX - textX - 6, height: 15),
        font: font,
        color: fg,
        paragraph: MacNativeCardTypography.clippingParagraph
      )
    } else if !model.isBusy,
      let img = MacNativeSymbolCache.image(
        systemName: model.systemImage,
        pointSize: 11.5,
        weight: model.isPrimary ? .medium : .regular
      )
    {
      drawTintedImage(
        img,
        in: NSRect(
          x: (rect.midX - iconSize * 0.5).rounded(),
          y: (rect.midY - iconSize * 0.5).rounded(),
          width: iconSize,
          height: iconSize
        ),
        color: fg
      )
    }
  }

  private func drawSoftSwitch(isOn: Bool, in rect: NSRect, isDisabled: Bool = false) {
    let alphaFactor: CGFloat = isDisabled ? 0.42 : 1.0
    let trackPath = NSBezierPath(
      roundedRect: rect, xRadius: rect.height * 0.5, yRadius: rect.height * 0.5)
    (isOn ? SubStorePalette.nsSwitchOn : SubStorePalette.nsTrack)
      .multiplyingAlpha(by: alphaFactor)
      .setFill()
    trackPath.fill()

    let knobSize: CGFloat = 13
    let knobX = isOn ? rect.maxX - knobSize - 2 : rect.minX + 2
    let knobRect = NSRect(x: knobX, y: rect.minY + 2, width: knobSize, height: knobSize)
    NSColor.white.withAlphaComponent(alphaFactor).setFill()
    NSBezierPath(ovalIn: knobRect).fill()
  }

  private func drawText(
    _ text: String,
    in rect: NSRect,
    font: NSFont,
    color: NSColor,
    paragraph: NSParagraphStyle
  ) {
    guard !text.isEmpty, rect.width > 1 else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: color,
      .paragraphStyle: paragraph,
    ]
    (text as NSString).draw(
      with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
  }

  private func drawTintedImage(_ image: NSImage, in rect: NSRect, color: NSColor) {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let ctx = NSGraphicsContext.current?.cgContext
    else {
      return
    }
    // 保持图标原始宽高比居中绘制（避免 SF Symbol 拉伸）
    let imgSize = image.size
    let drawRect: NSRect
    if imgSize.width > 0 && imgSize.height > 0 {
      let scale = min(rect.width / imgSize.width, rect.height / imgSize.height)
      let drawW = imgSize.width * scale
      let drawH = imgSize.height * scale
      drawRect = NSRect(
        x: rect.minX + (rect.width - drawW) * 0.5,
        y: rect.minY + (rect.height - drawH) * 0.5,
        width: drawW,
        height: drawH
      )
    } else {
      drawRect = rect
    }

    ctx.saveGState()
    // flipped 坐标系下 CGContext.clip(to:mask:) 需要翻转局部 Y 轴以正向绘制图标
    ctx.translateBy(x: drawRect.minX, y: drawRect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    let localRect = CGRect(x: 0, y: 0, width: drawRect.width, height: drawRect.height)
    ctx.clip(to: localRect, mask: cgImage)
    ctx.setFillColor(color.cgColor)
    ctx.fill(localRect)
    ctx.restoreGState()
  }

  private static func measureTextWidth(_ text: String, font: NSFont) -> CGFloat {
    guard !text.isEmpty else { return 0 }
    return ceil((text as NSString).size(withAttributes: [.font: font]).width)
  }

  private static func measureBadgeWidth(text: String, hasIcon: Bool) -> CGFloat {
    let textW = measureTextWidth(text, font: MacNativeCardTypography.tagFont)
    return max(20, 12 + (hasIcon ? 14 : 0) + textW)
  }

  private static func progressBackgroundColor(for remaining: Double) -> NSColor {
    if remaining < 0.15 { return SubStorePalette.nsProgressFillBad }
    if remaining <= 0.30 { return SubStorePalette.nsProgressFillWarn }
    return SubStorePalette.nsProgressFillOk
  }

  private static func progressBarNSColor(for kind: MacNativeProgressColorKind) -> NSColor {
    switch kind {
    case .limitOk: SubStorePalette.nsLimitOk
    case .limitWarn: SubStorePalette.nsLimitWarn
    case .limitBad: SubStorePalette.nsLimitBad
    case .validGreen: SubStorePalette.nsOk
    }
  }

  private static func pillColors(for tone: SubStoreTone) -> (bg: NSColor, fg: NSColor) {
    switch tone {
    case .ok: (SubStorePalette.nsSuccessTint, SubStorePalette.nsSuccess)
    case .warn: (SubStorePalette.nsWarningTint, SubStorePalette.nsWarning)
    case .bad: (SubStorePalette.nsDangerTint, SubStorePalette.nsDanger)
    case .blue: (SubStorePalette.nsPrimaryBg, SubStorePalette.nsPrimaryInk)
    case .neutral, .attention, .violet: (SubStorePalette.nsSubtle, SubStorePalette.nsInk2)
    }
  }

  // MARK: - 精确 CGRect 命中测试（按钮 / 开关 / 主体区点击）

  override func menu(for event: NSEvent) -> NSMenu? {
    if currentModel?.isReordering == true {
      return nil
    }
    return super.menu(for: event)
  }

  override func mouseDown(with event: NSEvent) {
    if currentModel?.isReordering == true {
      // 排序模式下整张卡片（含底槽按钮与开关区）均禁止操作点击，直接透传给 NSCollectionView 启动拖拽排序
      clearInteractionTracking()
      super.mouseDown(with: event)
      return
    }

    let point = convert(event.locationInWindow, from: nil)
    recomputeHitRectsIfNeeded()

    if let idx = layoutButtons.firstIndex(where: { $0.frame.contains(point) }) {
      if layoutButtons[idx].model.isEnabled {
        pressedButtonIndex = idx
        setNeedsDisplay(layoutButtons[idx].frame)
      }
      return
    }

    if !toggleRect.isEmpty && toggleRect.insetBy(dx: -4, dy: -4).contains(point) {
      isTrackingToggle = true
      return
    }

    let mainH = bounds.height - SubStoreResourceCardHeight.footer
    if point.y <= mainH {
      isTrackingMainTap = true
    } else {
      super.mouseDown(with: event)
    }
  }

  override func mouseUp(with event: NSEvent) {
    if currentModel?.isReordering == true {
      clearInteractionTracking()
      super.mouseUp(with: event)
      return
    }

    let point = convert(event.locationInWindow, from: nil)

    if let idx = pressedButtonIndex {
      pressedButtonIndex = nil
      if idx < layoutButtons.count {
        let btn = layoutButtons[idx]
        setNeedsDisplay(btn.frame)
        if btn.frame.contains(point), let itemID = currentModel?.id {
          callbacks.onFooterButtonTap(itemID, btn.model.id)
        }
      }
      return
    }

    if isTrackingToggle {
      isTrackingToggle = false
      if !toggleRect.isEmpty && toggleRect.insetBy(dx: -4, dy: -4).contains(point),
        let model = currentModel, let currentOn = model.toggleState
      {
        callbacks.onToggleSwitch(model.id, !currentOn)
      }
      return
    }

    if isTrackingMainTap {
      isTrackingMainTap = false
      let mainH = bounds.height - SubStoreResourceCardHeight.footer
      if point.y >= 0 && point.y <= mainH && point.x >= 0 && point.x <= bounds.width,
        let itemID = currentModel?.id
      {
        callbacks.onPrimaryTap(itemID)
      }
      return
    }

    super.mouseUp(with: event)
  }
}
