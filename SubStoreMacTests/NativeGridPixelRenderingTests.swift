import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

/// 原生 `NSCollectionView` 卡片网格全量像素与交互回归测试套件：
/// - 同时校验整窗 `bitmapImageRepForCachingDisplay` 与 `CALayer.render(in:)` CoreAnimation 合成输出；
/// - 覆盖订阅（预加载 / 进度条背景模式 / 空转满异步加载）、文件、同步产物、公开分享四大模块；
/// - 覆盖滚动往返、连续窗口缩放（零裁切 / 零重叠）、深色模式切换与 6 项核心交互不回归。
@MainActor
struct NativeGridPixelRenderingTests {
  private struct CardPixelAudit {
    let indexPath: IndexPath
    let rectInHost: NSRect
    let totalPixels: Int
    let nonDeskPixels: Int
    let distinctQuantizedColors: Int
    let cardPixels: Int
    let inkPixels: Int
  }

  private struct DualCaptureAudit {
    let bitmapAudit: CardPixelAudit
    let layerAudit: CardPixelAudit
  }

  // MARK: - 1. 订阅模块：预加载 73 条 + 进度条背景模式 + ContentLayer 尺寸防回归

  @Test
  func 订阅网格_预加载与进度条模式_整窗十五张卡片像素与图层尺寸断言() async throws {
    let env = try await Self.makeConnectedEnvironment(
      subscriptions: Self.makeRemoteSubscriptionsWithFlow(count: 60),
      collections: Self.makeSampleCollections(count: 13)
    )
    env.preferences.quotaDisplayMode = .ringAndText
    env.preferences.subscriptionsSectionCollapsed = false
    env.preferences.collectionsSectionCollapsed = false
    env.coordinator.selectedSection = .subscriptions

    await env.tabStores.subscriptions.load(force: true)
    for (name, flow) in env.flowsByName {
      env.tabStores.subscriptions.flowStates[name] = .available(flow)
    }

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: SubscriptionListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)

    // 关键根因防回归断言：每张卡片必须开启 clipsToBounds 且子 ContentLayer 不得膨胀覆盖整窗
    let visibleIndexPaths = collectionView.indexPathsForVisibleItems().sorted()
    #expect(visibleIndexPaths.count >= 15, "1200x800 窗口应至少挂载 15 张可见订阅卡片")
    for ip in visibleIndexPaths {
      let item = try #require(collectionView.item(at: ip))
      let cardView = item.view
      #expect(cardView.clipsToBounds, "卡片 \(ip) 必须启用 clipsToBounds 防止 macOS 14+ 越界覆盖")
      #expect(cardView.layer?.masksToBounds == true, "卡片 \(ip) layer.masksToBounds 必须为 true")
      if let contentSublayer = cardView.layer?.sublayers?.first {
        #expect(
          abs(contentSublayer.frame.width - cardView.bounds.width) < 1.5
            && abs(contentSublayer.frame.height - cardView.bounds.height) < 1.5,
          "卡片 \(ip) ContentLayer 尺寸越界：layer=\(contentSublayer.frame) card=\(cardView.bounds)"
        )
      }
    }

    // 双路径（位图捕获 + CoreAnimation 图层合成）验证前 15 张可见卡片全部清晰可见
    let dualAudits = try Self.auditCardsDualCapture(
      indexPaths: Array(visibleIndexPaths.prefix(15)),
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(
      label: "Subscriptions-Preloaded73-RingMode-Light",
      audits: dualAudits
    )

    // 切换为进度条背景模式，验证前 6 张可见卡片像素仍全部正常渲染
    env.preferences.quotaDisplayMode = .progressBackground
    Self.settleWindow(window: window, hostingView: hostingView)
    let progressAudits = try Self.auditCardsDualCapture(
      indexPaths: Array(visibleIndexPaths.prefix(6)),
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(
      label: "Subscriptions-Preloaded73-ProgressBg-Light",
      audits: progressAudits
    )
  }

  // MARK: - 2. 订阅模块：空转满真实异步加载链路

  @Test
  func 订阅网格_真实空转满异步加载_整窗多卡像素可见性() async throws {
    let subscriptions = Self.makeRemoteSubscriptionsWithFlow(count: 60)
    let collections = Self.makeSampleCollections(count: 13)
    let flowsByName = Self.makeFlows(for: subscriptions)
    let client = NativeGridMockAPIClient(
      subscriptions: [],
      collections: [],
      flowsByName: [:]
    )
    let env = try await Self.makeConnectedEnvironment(client: client, flowsByName: flowsByName)
    env.preferences.quotaDisplayMode = .ringAndText
    env.coordinator.selectedSection = .subscriptions

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: SubscriptionListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    // 先渲染空数据首帧
    await env.tabStores.subscriptions.load(force: true)
    Self.settleWindow(window: window, hostingView: hostingView)
    #expect(env.tabStores.subscriptions.subscriptions.isEmpty)

    // 异步注入 73 条订阅 + 流量并重新拉取
    await client.replaceSubscriptions(
      subscriptions,
      collections: collections,
      flowsByName: flowsByName
    )
    await env.tabStores.subscriptions.load(force: true)
    for (name, flow) in flowsByName {
      env.tabStores.subscriptions.flowStates[name] = .available(flow)
    }
    Self.settleWindow(window: window, hostingView: hostingView)

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)
    let visible = Array(collectionView.indexPathsForVisibleItems().sorted().prefix(6))
    #expect(visible.count == 6, "空转满后应展示至少 6 张首屏可见订阅卡片")

    let audits = try Self.auditCardsDualCapture(
      indexPaths: visible,
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "Subscriptions-EmptyToFull73-Light", audits: audits)
  }

  // MARK: - 3. 文件模块：12 条文件（普通 + Mihomo）

  @Test
  func 文件网格_十二条文件_整窗前六张卡片像素可见性() async throws {
    let files = Self.makeSampleFiles(count: 12)
    let env = try await Self.makeConnectedEnvironment(files: files)
    env.coordinator.selectedSection = .files
    await env.tabStores.files.load(force: true)
    #expect(env.tabStores.files.files.count == 12)

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: FileListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)
    let visible = Array(collectionView.indexPathsForVisibleItems().sorted().prefix(6))
    #expect(visible.count == 6, "文件模块首屏应可见至少 6 张卡片")

    let audits = try Self.auditCardsDualCapture(
      indexPaths: visible,
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "Files-12-Light", audits: audits)
  }

  // MARK: - 4. 同步产物模块：8 条产物

  @Test
  func 同步产物网格_八条产物_整窗全部可见卡片像素可见性() async throws {
    let artifacts = Self.makeSampleArtifacts(count: 8)
    let env = try await Self.makeConnectedEnvironment(artifacts: artifacts)
    env.coordinator.selectedSection = .artifacts
    await env.tabStores.artifacts.load(force: true)
    #expect(env.tabStores.artifacts.artifacts.count == 8)

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: ArtifactListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)
    let visible = Array(collectionView.indexPathsForVisibleItems().sorted().prefix(6))
    #expect(visible.count == 6, "同步产物模块首屏应可见至少 6 张卡片")

    let audits = try Self.auditCardsDualCapture(
      indexPaths: visible,
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "Artifacts-8-Light", audits: audits)
  }

  // MARK: - 5. 公开分享模块：12 条分享

  @Test
  func 公开分享网格_十二条分享_整窗前六张卡片像素可见性() async throws {
    let shares = Self.makeSampleShares(count: 12)
    let env = try await Self.makeConnectedEnvironment(shares: shares)
    env.coordinator.selectedSection = .shares
    await env.tabStores.shares.load(force: true)
    #expect(env.tabStores.shares.shares.count == 12)

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: ShareListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)
    let visible = Array(collectionView.indexPathsForVisibleItems().sorted().prefix(6))
    #expect(visible.count == 6, "公开分享模块首屏应可见至少 6 张卡片")

    let audits = try Self.auditCardsDualCapture(
      indexPaths: visible,
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "Shares-12-Light", audits: audits)
  }

  // MARK: - 6. 滚动往返 + 连续窗口缩放（零裁切/零重叠）+ 深色模式

  @Test
  func 订阅网格_滚动往返与连续窗口缩放与深色模式_像素零裁切零重叠() async throws {
    let env = try await Self.makeConnectedEnvironment(
      subscriptions: Self.makeRemoteSubscriptionsWithFlow(count: 60),
      collections: Self.makeSampleCollections(count: 13)
    )
    env.preferences.quotaDisplayMode = .ringAndText
    env.coordinator.selectedSection = .subscriptions
    await env.tabStores.subscriptions.load(force: true)
    for (name, flow) in env.flowsByName {
      env.tabStores.subscriptions.flowStates[name] = .available(flow)
    }

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: SubscriptionListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.light),
      size: NSSize(width: 1200, height: 800),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, layout) = try Self.requireNativeGrid(in: hostingView)
    let scrollView = try #require(collectionView.enclosingScrollView)

    // 6A. 向下滚动 1000pt，验证中段至少 6 张可见卡片像素正常
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 1000))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    Self.settleWindow(window: window, hostingView: hostingView)

    let midVisible = Self.fullyVisibleIndexPaths(
      in: collectionView, scrollView: scrollView, layout: layout
    )
    #expect(midVisible.count >= 6, "向下滚动 1000pt 后应有至少 6 张完整可见中段卡片")
    let midAudits = try Self.auditCardsDualCapture(
      indexPaths: Array(midVisible.prefix(6)),
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "ScrollDown-1000pt-Light", audits: midAudits)

    // 6B. 滚回顶部 y=0，验证首屏 6 张卡片像素正常
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 0))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    Self.settleWindow(window: window, hostingView: hostingView)

    let topVisible = Self.fullyVisibleIndexPaths(
      in: collectionView, scrollView: scrollView, layout: layout
    )
    #expect(topVisible.count >= 6, "滚回顶部后应有至少 6 张完整可见首屏卡片")
    let topAudits = try Self.auditCardsDualCapture(
      indexPaths: Array(topVisible.prefix(6)),
      hostingView: hostingView,
      collectionView: collectionView,
      layout: layout,
      appearance: lightAppearance
    )
    Self.logAndAssertDualAudits(label: "ScrollBackTop-Light", audits: topAudits)

    // 6C. 连续窗口缩放：960×640 → 1600×900 → 1100×760，每次校验像素 + 零裁切 + 零重叠
    let resizeSteps: [(label: String, size: NSSize, minExpectedColumns: Int)] = [
      ("Resize-960x640", NSSize(width: 960, height: 640), 3),
      ("Resize-1600x900", NSSize(width: 1600, height: 900), 4),
      ("Resize-1100x760", NSSize(width: 1100, height: 760), 3),
    ]
    for step in resizeSteps {
      let targetFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: step.size))
      window.setFrame(targetFrame, display: false)
      hostingView.frame = NSRect(origin: .zero, size: step.size)
      Self.settleWindow(window: window, hostingView: hostingView)

      let stepVisible = Self.fullyVisibleIndexPaths(
        in: collectionView, scrollView: scrollView, layout: layout
      )
      #expect(stepVisible.count >= 6, "\(step.label) 下应有至少 6 张完整可见卡片")

      // 校验列数、零右侧裁切与零两两重叠
      let visibleFrames = stepVisible.compactMap { layout.layoutAttributesForItem(at: $0)?.frame }
      let distinctMinX = Set(visibleFrames.map { Int($0.minX.rounded()) })
      #expect(
        distinctMinX.count >= step.minExpectedColumns,
        "\(step.label) 列数不符合预期：实际 \(distinctMinX.count) < 期望 \(step.minExpectedColumns)"
      )
      for frame in visibleFrames {
        #expect(frame.minX >= 0, "\(step.label) 出现左侧裁切：\(frame)")
        #expect(
          frame.maxX <= collectionView.bounds.width + 0.5,
          "\(step.label) 出现右侧裁切：frame=\(frame) width=\(collectionView.bounds.width)"
        )
      }
      for i in 0..<visibleFrames.count {
        for j in (i + 1)..<visibleFrames.count {
          #expect(
            !visibleFrames[i].intersects(visibleFrames[j]),
            "\(step.label) 出现卡片重叠：\(visibleFrames[i]) vs \(visibleFrames[j])"
          )
        }
      }

      let stepAudits = try Self.auditCardsDualCapture(
        indexPaths: Array(stepVisible.prefix(6)),
        hostingView: hostingView,
        collectionView: collectionView,
        layout: layout,
        appearance: lightAppearance
      )
      Self.logAndAssertDualAudits(label: step.label, audits: stepAudits)
    }

    // 6D. 深色模式切换验证
    let darkAppearance = try #require(NSAppearance(named: .darkAqua))
    let (darkWindow, darkHostingView) = Self.mountInWindow(
      view: SubscriptionListView()
        .environment(env.appState)
        .environment(env.preferences)
        .environment(env.coordinator)
        .environment(env.notifications)
        .environment(env.syncBus)
        .environment(env.tabStores)
        .preferredColorScheme(.dark),
      size: NSSize(width: 1200, height: 800),
      appearance: darkAppearance
    )
    defer { darkWindow.close() }

    let (darkCV, darkLayout) = try Self.requireNativeGrid(in: darkHostingView)
    let darkVisible = Array(darkCV.indexPathsForVisibleItems().sorted().prefix(6))
    #expect(darkVisible.count == 6, "深色模式下首屏应可见至少 6 张卡片")

    let darkAudits = try Self.auditCardsDualCapture(
      indexPaths: darkVisible,
      hostingView: darkHostingView,
      collectionView: darkCV,
      layout: darkLayout,
      appearance: darkAppearance
    )
    Self.logAndAssertDualAudits(label: "Subscriptions-DarkMode", audits: darkAudits)
  }

  // MARK: - 7. 六大核心交互不回归（点击 / 底槽按钮 / 开关 / 右键菜单 / 折叠分区 / 拖拽排序）

  @Test
  func 原生网格_点击底槽按钮开关右键菜单折叠分区与拖拽排序_全量交互不回归() async throws {
    var tappedPrimaryIDs: [String] = []
    var tappedFooterActions: [(String, String)] = []
    var toggledSwitches: [(String, Bool)] = []
    var collapsedSections: [String] = []
    var contextMenuRequestedIDs: [String] = []
    var movedItems: [(String, Int, Int)] = []

    let makeCard: (Int, Bool) -> MacNativeCardModel = { idx, reordering in
      MacNativeCardModel(
        id: "card-\(idx)",
        accessibilityIdentifier: "card-\(idx)",
        title: "交互测试卡片 \(idx)",
        subtitle: "remote · 专线",
        tags: [MacNativeCardTagModel(text: "主力")],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "bolt.horizontal",
        trailingBadgeText: "远程",
        trailingBadgeStyle: .pill(.blue),
        toggleState: idx == 0 ? false : true,
        toggleAccessibilityIdentifier: "toggle-\(idx)",
        metricBand: MacNativeCardMetricBand(
          primaryText: "已用 120 GB / 500 GB",
          primaryTone: .normal,
          trailingText: "30天后过期",
          progress: 0.24,
          progressColorKind: .limitOk,
          isLoading: false
        ),
        footerButtons: [
          MacNativeCardFooterButtonModel(
            id: "export",
            title: "导出",
            systemImage: "square.and.arrow.up",
            isPrimary: true
          ),
          MacNativeCardFooterButtonModel(
            id: "copy",
            title: "复制",
            systemImage: "doc.on.doc"
          ),
        ],
        isSelected: false,
        isReordering: reordering,
        fixedHeight: SubStoreResourceCardHeight.subscription
      )
    }

    let sections = [
      MacNativeGridSectionModel(
        id: "sec-main",
        title: "交互验证分区",
        count: 4,
        isCollapsed: false,
        showsCollapseToggle: true,
        canReorderItems: true,
        items: (0..<4).map { makeCard($0, false) }
      )
    ]

    let callbacks = MacNativeResourceGridCallbacks(
      onPrimaryTap: { tappedPrimaryIDs.append($0) },
      onFooterButtonTap: { tappedFooterActions.append(($0, $1)) },
      onToggleSwitch: { toggledSwitches.append(($0, $1)) },
      onToggleSectionCollapse: { collapsedSections.append($0) },
      onContextMenu: { itemID in
        contextMenuRequestedIDs.append(itemID)
        let menu = NSMenu(title: itemID)
        menu.addItem(MacNativeClosureMenuItem(title: "编辑 \(itemID)") {})
        return menu
      },
      onMoveItem: { movedItems.append(($0, $1, $2)) }
    )

    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: MacNativeResourceGridView(sections: sections, callbacks: callbacks)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity),
      size: NSSize(width: 1100, height: 640),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
    let firstItem = try #require(collectionView.item(at: IndexPath(item: 0, section: 0)))
    let cardView = firstItem.view

    // 1) 主体点击（避开开关与底槽）
    let mainPointInCard = NSPoint(x: 80, y: 40)
    try Self.sendClick(in: window, targetView: cardView, localPoint: mainPointInCard)
    #expect(tappedPrimaryIDs == ["card-0"])

    // 2) 底槽主按钮点击（左下第一个按钮区域：x=30, y=height-18）
    let footerBtnPoint = NSPoint(x: 30, y: cardView.bounds.height - 18)
    try Self.sendClick(in: window, targetView: cardView, localPoint: footerBtnPoint)
    #expect(tappedFooterActions.count == 1)
    #expect(tappedFooterActions.first?.0 == "card-0")
    #expect(tappedFooterActions.first?.1 == "export")

    // 3) 右上角软开关点击（w - 12 - 15, topY + 9）
    let togglePoint = NSPoint(x: cardView.bounds.width - 27, y: 19)
    try Self.sendClick(in: window, targetView: cardView, localPoint: togglePoint)
    #expect(tappedPrimaryIDs == ["card-0"], "点击开关不得误触发主体点击")
    #expect(toggledSwitches.count == 1)
    #expect(toggledSwitches.first?.0 == "card-0")
    #expect(toggledSwitches.first?.1 == true)

    // 4) 右键菜单
    let rightClickPointInWindow = cardView.convert(mainPointInCard, to: nil)
    let rightEvent = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: rightClickPointInWindow,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 100,
        clickCount: 1,
        pressure: 1
      )
    )
    let menu = try #require(collectionView.menu(for: rightEvent), "右键卡片应弹出对应 NSMenu")
    #expect(menu.title == "card-0")
    #expect(contextMenuRequestedIDs == ["card-0"])

    // 5) 分区头折叠按钮点击
    let headerView = try #require(
      Self.findDescendants(ofType: MacNativeSectionHeaderView.self, in: collectionView).first
    )
    let collapseBtn = try #require(
      Self.findDescendants(ofType: NSButton.self, in: headerView).first
    )
    collapseBtn.performClick(nil)
    #expect(collapsedSections == ["sec-main"])

    // 6) 原生拖拽排序回调链路
    let delegate = try #require(collectionView.delegate)
    let dragStartEvent = try #require(
      NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: rightClickPointInWindow,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 101,
        clickCount: 1,
        pressure: 1
      )
    )
    let sourceIP = IndexPath(item: 0, section: 0)
    let targetIP = IndexPath(item: 2, section: 0)
    #expect(
      delegate.collectionView?(collectionView, canDragItemsAt: [sourceIP], with: dragStartEvent)
        == true
    )
    let writer = delegate.collectionView?(collectionView, pasteboardWriterForItemAt: sourceIP)
    #expect((writer as? NSString) == "card-0")

    let dummySession = NSDraggingSession()
    delegate.collectionView?(
      collectionView,
      draggingSession: dummySession,
      willBeginAt: .zero,
      forItemsAt: [sourceIP]
    )
    let mockDragInfo = NativeGridMockDraggingInfo()
    var proposedIP: NSIndexPath = targetIP as NSIndexPath
    var proposedOp: NSCollectionView.DropOperation = .on
    let validatedOp = withUnsafeMutablePointer(to: &proposedOp) { opPtr in
      let autoPtr = AutoreleasingUnsafeMutablePointer<NSIndexPath>(&proposedIP)
      return delegate.collectionView?(
        collectionView,
        validateDrop: mockDragInfo,
        proposedIndexPath: autoPtr,
        dropOperation: opPtr
      )
    }
    #expect(validatedOp == .move)
    #expect(proposedOp == .before)

    let accepted = delegate.collectionView?(
      collectionView,
      acceptDrop: mockDragInfo,
      indexPath: targetIP,
      dropOperation: .before
    )
    #expect(accepted == true)
    #expect(movedItems.count == 1)
    #expect(movedItems.first?.0 == "sec-main")
    #expect(movedItems.first?.1 == 0)
    #expect(movedItems.first?.2 == 2)
  }

  // MARK: - 8. P0 回归：卡片底槽左下角蓝色主按钮（「导出」）透明底色与文字对比度

  @Test
  func 底槽主按钮_浅色与深色模式_背景淡蓝且文字前景清晰可辨() async throws {
    let makeSections: () -> [MacNativeGridSectionModel] = {
      [
        MacNativeGridSectionModel(
          id: "sec-footer-btn",
          title: "底槽主按钮回归",
          count: 1,
          isCollapsed: false,
          showsCollapseToggle: false,
          canReorderItems: false,
          items: [
            MacNativeCardModel(
              id: "card-export-btn",
              accessibilityIdentifier: "card-export-btn",
              title: "导出按钮对比度回归卡片",
              subtitle: "remote · 节点对比度测试",
              tags: [MacNativeCardTagModel(text: "主力")],
              iconURL: nil,
              isIconColor: true,
              iconFit: .contain,
              fallbackSystemImage: "bolt.horizontal",
              trailingBadgeText: "远程",
              trailingBadgeStyle: .pill(.blue),
              toggleState: nil,
              toggleAccessibilityIdentifier: nil,
              metricBand: MacNativeCardMetricBand(
                primaryText: "已用 100 GB / 500 GB",
                primaryTone: .normal,
                trailingText: "30天后过期",
                progress: 0.2,
                progressColorKind: .limitOk,
                isLoading: false
              ),
              footerButtons: [
                MacNativeCardFooterButtonModel(
                  id: "export",
                  title: "导出",
                  systemImage: "square.and.arrow.up",
                  isPrimary: true
                ),
                MacNativeCardFooterButtonModel(
                  id: "copy",
                  title: "复制",
                  systemImage: "doc.on.doc"
                ),
              ],
              isSelected: false,
              isReordering: false,
              fixedHeight: SubStoreResourceCardHeight.subscription
            )
          ]
        )
      ]
    }

    let modes:
      [(label: String, appearanceName: NSAppearance.Name, scheme: ColorScheme, isDark: Bool)] = [
        ("Light", .aqua, .light, false),
        ("Dark", .darkAqua, .dark, true),
      ]

    for mode in modes {
      let appearance = try #require(NSAppearance(named: mode.appearanceName))
      let (window, hostingView) = Self.mountInWindow(
        view: MacNativeResourceGridView(
          sections: makeSections(),
          callbacks: MacNativeResourceGridCallbacks()
        )
        .preferredColorScheme(mode.scheme)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity),
        size: NSSize(width: 960, height: 480),
        appearance: appearance
      )
      defer { window.close() }

      let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
      let firstItem = try #require(collectionView.item(at: IndexPath(item: 0, section: 0)))
      let cardView = firstItem.view

      let bitmap = try #require(cardView.bitmapImageRepForCachingDisplay(in: cardView.bounds))
      cardView.cacheDisplay(in: cardView.bounds, to: bitmap)
      let cgImage = try #require(bitmap.cgImage)

      let scaleX = CGFloat(cgImage.width) / max(cardView.bounds.width, 1)
      let scaleY = CGFloat(cgImage.height) / max(cardView.bounds.height, 1)

      // 底槽第一颗主按钮（「导出」）内部区域：padX=10, 宽约 58pt，底槽高 35pt，避开圆角与描边 2pt
      let buttonRectInCard = NSRect(
        x: 12,
        y: cardView.bounds.height - SubStoreResourceCardHeight.footer + 7,
        width: 52,
        height: 20
      )
      let cropY: CGFloat =
        cardView.isFlipped
        ? buttonRectInCard.minY * scaleY
        : (cardView.bounds.height - buttonRectInCard.maxY) * scaleY
      let pixelRect = CGRect(
        x: floor(buttonRectInCard.minX * scaleX),
        y: floor(cropY),
        width: floor(buttonRectInCard.width * scaleX),
        height: floor(buttonRectInCard.height * scaleY)
      ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

      let cropped = try #require(cgImage.cropping(to: pixelRect))
      let width = cropped.width
      let height = cropped.height
      let bytesPerRow = width * 4
      var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
      let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let ctx = try #require(
        CGContext(
          data: &pixels,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: bytesPerRow,
          space: srgb,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
      )
      ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))

      let total = max(1, width * height)
      var softNeutralBgPixels = 0
      var solidExtremePixels = 0
      var foregroundInkPixels = 0
      var bgLumSum = 0.0
      var fgLumSum = 0.0

      for offset in stride(from: 0, to: pixels.count, by: 4) {
        let r = Double(pixels[offset]) / 255.0
        let g = Double(pixels[offset + 1]) / 255.0
        let b = Double(pixels[offset + 2]) / 255.0
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

        if mode.isDark {
          // 深色极简黑白：nsPrimaryBg(0xFFFFFF @ 0.14) 合成在 cardFooter(0x19191D) 上约为 lum 0.20~0.34
          if lum > 0.90 {
            solidExtremePixels += 1
          }
          if lum > 0.52 {
            foregroundInkPixels += 1
            fgLumSum += lum
          } else if lum >= 0.14 && lum <= 0.42 {
            softNeutralBgPixels += 1
            bgLumSum += lum
          }
        } else {
          // 浅色极简黑白：nsPrimaryBg(0x18181B @ 0.085) 合成在 cardFooter(0xFAFAFB) 上约为 lum 0.85~0.94
          if lum < 0.16 {
            solidExtremePixels += 1
          }
          if lum < 0.62 {
            foregroundInkPixels += 1
            fgLumSum += lum
          } else if lum >= 0.80 && lum <= 0.97 {
            softNeutralBgPixels += 1
            bgLumSum += lum
          }
        }
      }

      let softBgRatio = Double(softNeutralBgPixels) / Double(total)
      let solidExtremeRatio = Double(solidExtremePixels) / Double(total)
      let fgRatio = Double(foregroundInkPixels) / Double(total)
      let meanBgLum = softNeutralBgPixels > 0 ? bgLumSum / Double(softNeutralBgPixels) : 0
      let meanFgLum = foregroundInkPixels > 0 ? fgLumSum / Double(foregroundInkPixels) : 0
      let lumContrast = abs(meanBgLum - meanFgLum)

      print(
        String(
          format:
            "[FooterPrimaryButtonAudit:%@] total=%d softBg=%.1f%% solidExtreme=%.1f%% fgInk=%.1f%% bgLum=%.3f fgLum=%.3f deltaLum=%.3f",
          mode.label,
          total,
          softBgRatio * 100,
          solidExtremeRatio * 100,
          fgRatio * 100,
          meanBgLum,
          meanFgLum,
          lumContrast
        )
      )

      #expect(
        softBgRatio > 0.55,
        "[\(mode.label)] 底槽主按钮背景必须为柔和极简灰（实测 \(softBgRatio * 100)% <= 55%），绝不可糊成纯实心块"
      )
      #expect(
        solidExtremeRatio < 0.25,
        "[\(mode.label)] 底槽主按钮出现大面积不透明实心块（实测 \(solidExtremeRatio * 100)% >= 25%），疑似透明底色被覆写"
      )
      #expect(
        fgRatio >= 0.015,
        "[\(mode.label)] 底槽主按钮缺少清晰文字/图标前景像素（实测 \(fgRatio * 100)% < 1.5%）"
      )
      #expect(
        lumContrast >= 0.25,
        "[\(mode.label)] 底槽主按钮前景与背景亮度对比度不足（deltaLum=\(lumContrast) < 0.25）"
      )
    }
  }

  // MARK: - 9. 四大模块卡片底槽固定槽位统一性与最小卡宽无裁切回归

  @Test
  func 四大模块_真实窗口底槽固定槽位统一性与模拟点击编辑回归() async throws {
    let subscriptions = Self.makeRemoteSubscriptionsWithFlow(count: 2)
    let files = [
      FileDefinition(
        name: "local-file",
        displayName: "本地规则文件",
        remark: "本地可编辑",
        type: "file",
        source: "local",
        content: "# local",
        url: nil,
        tag: ["本地"]
      ),
      FileDefinition(
        name: "remote-file",
        displayName: "远程规则文件",
        remark: "远程只读",
        type: "file",
        source: "remote",
        content: nil,
        url: "https://pixel.substore.local/files/remote.yaml",
        tag: ["远程"]
      ),
    ]
    let artifacts = [
      Artifact(
        name: "artifact-with-url",
        displayName: "带直链产物",
        remark: "同步到 Gist",
        type: .subscription,
        source: "remote-sub-0",
        platform: .clashMeta,
        tag: ["同步"],
        sync: true,
        cron: "0 */6 * * *",
        upload: true,
        updated: Int64(Date.now.timeIntervalSince1970 * 1000),
        url: "https://gist.githubusercontent.com/example/artifact-0"
      ),
      Artifact(
        name: "artifact-no-url",
        displayName: "无直链产物",
        remark: "本地构建",
        type: .subscription,
        source: "remote-sub-0",
        platform: .surge,
        tag: ["本地"],
        sync: false,
        cron: nil,
        upload: false,
        updated: nil,
        url: nil
      ),
    ]
    let shares = [
      ShareRecord(
        type: .subscription,
        name: "share-with-token",
        displayName: "有 Token 分享",
        remark: "可编辑分享",
        tag: ["长期"],
        token: "tok-valid-001",
        mode: .forever,
        createdAt: Int64(Date.now.timeIntervalSince1970 * 1000)
      ),
      ShareRecord(
        type: .subscription,
        name: "share-no-token",
        displayName: "无 Token 分享",
        remark: "缺少 Token",
        tag: ["历史"],
        token: nil,
        mode: .forever,
        createdAt: Int64(Date.now.timeIntervalSince1970 * 1000)
      ),
    ]

    let env = try await Self.makeConnectedEnvironment(
      subscriptions: subscriptions,
      collections: Self.makeSampleCollections(count: 1),
      files: files,
      artifacts: artifacts,
      shares: shares
    )
    await env.tabStores.subscriptions.load(force: true)
    await env.tabStores.files.load(force: true)
    await env.tabStores.artifacts.load(force: true)
    await env.tabStores.shares.load(force: true)

    let appearance = try #require(NSAppearance(named: .aqua))

    struct ModuleSlotAudit {
      let label: String
      let cardWidth: CGFloat
      let firstButtonMinX: CGFloat
      let trailingButtonMaxX: CGFloat
    }

    var moduleAudits: [ModuleSlotAudit] = []

    // 辅助：验证按钮无重叠、不越界、首按钮固定为蓝色「编辑」且支持模拟点击触发编辑
    func inspectAndTapEdit<V: View>(
      label: String,
      section: AppSection,
      rootView: V,
      windowSize: NSSize = NSSize(width: 1200, height: 800),
      expectedItemID: String,
      inspectCards: ([MacNativeResourceCardItem]) throws -> Void
    ) throws -> ModuleSlotAudit {
      env.coordinator.selectedSection = section
      let (window, hostingView) = Self.mountInWindow(
        view:
          rootView
          .environment(env.appState)
          .environment(env.preferences)
          .environment(env.coordinator)
          .environment(env.notifications)
          .environment(env.syncBus)
          .environment(env.tabStores)
          .preferredColorScheme(.light),
        size: windowSize,
        appearance: appearance
      )
      defer { window.close() }

      let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
      let items = collectionView.indexPathsForVisibleItems().sorted().compactMap {
        collectionView.item(at: $0) as? MacNativeResourceCardItem
      }
      #expect(!items.isEmpty, "[\(label)] 应存在至少 1 张可见卡片")
      try inspectCards(items)

      let firstItem = try #require(items.first(where: { $0.currentItemID == expectedItemID }))
      let cardView = firstItem.view
      let buttons = firstItem.footerButtonLayoutSnapshots
      let firstBtn = try #require(buttons.first)
      #expect(firstBtn.id == "edit", "[\(label)] 底槽第 1 槽位必须为 edit，实测 \(firstBtn.id)")
      #expect(firstBtn.title == L10n.tr("编辑"), "[\(label)] 底槽第 1 槽位标题必须为「编辑」")
      #expect(firstBtn.isPrimary == true, "[\(label)] 底槽第 1 槽位必须为蓝色主按钮 isPrimary=true")
      #expect(firstBtn.isEnabled == true, "[\(label)] 首位编辑按钮应处于可点击状态")

      let trailingBtn = try #require(buttons.last)
      #expect(trailingBtn.alignsTrailing == true, "[\(label)] 最右下角按钮必须右对齐")
      #expect(trailingBtn.title == L10n.tr("复制"), "[\(label)] 最右下角按钮标题必须固定为「复制」")
      #expect(
        abs(trailingBtn.frame.maxX - (cardView.bounds.width - 8)) < 0.5,
        "[\(label)] 最右复制按钮应贴合卡片右内边距"
      )

      // 验证全部可见底槽按钮严格不越界、互不重叠
      for idx in buttons.indices {
        let b = buttons[idx]
        #expect(b.frame.minX >= 7.5 && b.frame.maxX <= cardView.bounds.width - 7.5)
        if idx > 0 {
          #expect(
            buttons[idx - 1].frame.maxX <= b.frame.minX + 0.1,
            "[\(label)] 按钮发生重叠：\(buttons[idx - 1]) vs \(b)"
          )
        }
      }

      // 实机模拟点击最左下角第一个按钮坐标，验证准确触发编辑回调
      collectionView.resetFooterButtonTapRecord()
      let tapPoint = NSPoint(x: firstBtn.frame.midX, y: firstBtn.frame.midY)
      try Self.sendClick(in: window, targetView: cardView, localPoint: tapPoint)
      Self.settleWindow(window: window, hostingView: hostingView)

      let tapped = try #require(
        collectionView.lastFooterButtonTap,
        "[\(label)] 模拟点击左下角「编辑」按钮未触发底槽回调"
      )
      #expect(tapped.itemID == expectedItemID)
      #expect(tapped.buttonID == "edit")

      let editorSheet = try #require(
        window.sheets.first,
        "[\(label)] 点击左下角「编辑」按钮应在 NSWindow 上弹出编辑 Sheet"
      )
      window.endSheet(editorSheet)
      Self.settleWindow(window: window, hostingView: hostingView)

      return ModuleSlotAudit(
        label: label,
        cardWidth: cardView.bounds.width,
        firstButtonMinX: firstBtn.frame.minX,
        trailingButtonMaxX: trailingBtn.frame.maxX
      )
    }

    // 1) 订阅页（1200×800 宽卡含「分享」，960×640 标准卡不显示 expandedOnly 但仍保「编辑/导出/预览/复制」）
    let subAudit = try inspectAndTapEdit(
      label: "订阅-1200x800",
      section: .subscriptions,
      rootView: SubscriptionListView(),
      expectedItemID: "sub:remote-sub-0"
    ) { items in
      let subItem = try #require(items.first(where: { $0.currentItemID == "sub:remote-sub-0" }))
      let btns = subItem.footerButtonLayoutSnapshots
      #expect(btns.map(\.id) == ["edit", "export", "preview", "share", "copy"])
      #expect(
        btns.map { $0.title ?? "" }
          == [L10n.tr("编辑"), L10n.tr("导出"), L10n.tr("预览"), L10n.tr("分享"), L10n.tr("复制")]
      )
    }
    moduleAudits.append(subAudit)

    _ = try inspectAndTapEdit(
      label: "订阅-960x640标准宽",
      section: .subscriptions,
      rootView: SubscriptionListView(),
      windowSize: NSSize(width: 960, height: 640),
      expectedItemID: "sub:remote-sub-0"
    ) { items in
      let subItem = try #require(items.first(where: { $0.currentItemID == "sub:remote-sub-0" }))
      let btns = subItem.footerButtonLayoutSnapshots
      #expect(btns.map(\.id) == ["edit", "export", "preview", "copy"])
      #expect(
        btns.map { $0.title ?? "" }
          == [L10n.tr("编辑"), L10n.tr("导出"), L10n.tr("预览"), L10n.tr("复制")]
      )
    }

    // 2) 文件页（本地文件 vs 远程文件：位 1「编辑」/ 位 2「预览」/ 最右「复制」坐标完全一致）
    let fileAudit = try inspectAndTapEdit(
      label: "文件-1200x800",
      section: .files,
      rootView: FileListView(),
      expectedItemID: "file:local-file"
    ) { items in
      let localItem = try #require(items.first(where: { $0.currentItemID == "file:local-file" }))
      let remoteItem = try #require(items.first(where: { $0.currentItemID == "file:remote-file" }))
      let localBtns = localItem.footerButtonLayoutSnapshots
      let remoteBtns = remoteItem.footerButtonLayoutSnapshots
      #expect(localBtns.map(\.id) == ["edit", "preview", "code", "share", "copy"])
      #expect(remoteBtns.map(\.id) == ["edit", "preview", "share", "copy"])
      #expect(abs(localBtns[0].frame.minX - remoteBtns[0].frame.minX) < 0.5)
      #expect(abs(localBtns[1].frame.minX - remoteBtns[1].frame.minX) < 0.5)
      #expect(
        abs(
          (try #require(localBtns.last).frame.maxX) - (try #require(remoteBtns.last).frame.maxX))
          < 0.5
      )
    }
    moduleAudits.append(fileAudit)

    // 3) 同步产物页（去掉 copyConfig 的 expandedOnly，标准宽与宽卡下最右始终完整显示「复制」）
    let artifactAudit = try inspectAndTapEdit(
      label: "同步产物-1200x800",
      section: .artifacts,
      rootView: ArtifactListView(),
      expectedItemID: "artifact:artifact-with-url"
    ) { items in
      let urlItem = try #require(
        items.first(where: { $0.currentItemID == "artifact:artifact-with-url" })
      )
      let noURLItem = try #require(
        items.first(where: { $0.currentItemID == "artifact:artifact-no-url" })
      )
      let urlBtns = urlItem.footerButtonLayoutSnapshots
      let noURLBtns = noURLItem.footerButtonLayoutSnapshots
      #expect(urlBtns.map(\.id) == ["edit", "sync", "directLink", "copyConfig"])
      #expect(
        urlBtns.map { $0.title ?? "" }
          == [L10n.tr("编辑"), L10n.tr("立即同步"), L10n.tr("直链"), L10n.tr("复制")]
      )
      #expect(noURLBtns.map(\.id) == ["edit", "sync", "copyConfig"])
      #expect(
        noURLBtns.map { $0.title ?? "" }
          == [L10n.tr("编辑"), L10n.tr("立即同步"), L10n.tr("复制")]
      )
      #expect(abs(urlBtns[0].frame.minX - noURLBtns[0].frame.minX) < 0.5)
      #expect(abs(urlBtns[1].frame.minX - noURLBtns[1].frame.minX) < 0.5)
    }
    moduleAudits.append(artifactAudit)

    _ = try inspectAndTapEdit(
      label: "同步产物-960x640标准宽",
      section: .artifacts,
      rootView: ArtifactListView(),
      windowSize: NSSize(width: 960, height: 640),
      expectedItemID: "artifact:artifact-with-url"
    ) { items in
      let urlItem = try #require(
        items.first(where: { $0.currentItemID == "artifact:artifact-with-url" })
      )
      let btns = urlItem.footerButtonLayoutSnapshots
      if AppLocalization.isEnglish {
        // 英文按钮文案更宽，960x640 窄卡宽度下按防溢出策略保留首位编辑、立即同步与最右复制
        #expect(btns.map(\.id) == ["edit", "sync", "copyConfig"])
        #expect(
          btns.map { $0.title ?? "" }
            == [L10n.tr("编辑"), L10n.tr("立即同步"), L10n.tr("复制")]
        )
      } else {
        #expect(btns.map(\.id) == ["edit", "sync", "directLink", "copyConfig"])
        #expect(
          btns.map { $0.title ?? "" }
            == [L10n.tr("编辑"), L10n.tr("立即同步"), L10n.tr("直链"), L10n.tr("复制")]
        )
      }
    }

    // 4) 公开分享页（有 token vs 无 token：首位「编辑」与第 2 位「导出」坐标完全稳定，且无 token 禁用不可点）
    let shareAudit = try inspectAndTapEdit(
      label: "公开分享-1200x800",
      section: .shares,
      rootView: ShareListView(),
      expectedItemID: shares[0].id
    ) { items in
      let validItem = try #require(items.first(where: { $0.currentItemID == shares[0].id }))
      let noTokenItem = try #require(items.first(where: { $0.currentItemID == shares[1].id }))
      let validBtns = validItem.footerButtonLayoutSnapshots
      let noTokenBtns = noTokenItem.footerButtonLayoutSnapshots
      #expect(validBtns.map(\.id) == ["edit", "export", "qr", "copy"])
      #expect(
        validBtns.map { $0.title ?? "" }
          == [L10n.tr("编辑"), L10n.tr("导出"), L10n.tr("二维码"), L10n.tr("复制")]
      )
      #expect(validBtns[0].isEnabled == true)
      #expect(noTokenBtns.map(\.id) == ["edit", "export"])
      #expect(noTokenBtns.map { $0.title ?? "" } == [L10n.tr("编辑"), L10n.tr("导出")])
      #expect(noTokenBtns[0].isPrimary == true)
      #expect(noTokenBtns[0].isEnabled == false)
      // 关键契约：无 token 占位后，位 1「编辑」和位 2「导出」坐标不发生挤压偏移
      #expect(abs(validBtns[0].frame.minX - noTokenBtns[0].frame.minX) < 0.5)
      #expect(abs(validBtns[1].frame.minX - noTokenBtns[1].frame.minX) < 0.5)
      #expect(abs(validBtns[1].frame.maxX - noTokenBtns[1].frame.maxX) < 0.5)
    }
    moduleAudits.append(shareAudit)

    // 验证点击无 token 分享卡的禁用「编辑」按钮不会触发编辑回调
    do {
      env.coordinator.selectedSection = .shares
      let (window, hostingView) = Self.mountInWindow(
        view: ShareListView()
          .environment(env.appState)
          .environment(env.preferences)
          .environment(env.coordinator)
          .environment(env.notifications)
          .environment(env.syncBus)
          .environment(env.tabStores)
          .preferredColorScheme(.light),
        size: NSSize(width: 1200, height: 800),
        appearance: appearance
      )
      defer { window.close() }
      let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
      let noTokenItem = try #require(
        collectionView.indexPathsForVisibleItems().sorted()
          .compactMap { collectionView.item(at: $0) as? MacNativeResourceCardItem }
          .first(where: { $0.currentItemID == shares[1].id })
      )
      let disabledEdit = try #require(noTokenItem.footerButtonLayoutSnapshots.first)
      collectionView.resetFooterButtonTapRecord()
      try Self.sendClick(
        in: window,
        targetView: noTokenItem.view,
        localPoint: NSPoint(x: disabledEdit.frame.midX, y: disabledEdit.frame.midY)
      )
      Self.settleWindow(window: window, hostingView: hostingView)
      #expect(collectionView.lastFooterButtonTap == nil, "无 token 禁用的编辑按钮不得触发点击回调")
      #expect(window.sheets.isEmpty)
    }

    // 5) 跨 4 大模块横向对齐一致性：第 1 个按钮 minX 完全一致，最右「复制」贴齐卡片右内边距
    let baselineMinX = moduleAudits[0].firstButtonMinX
    for audit in moduleAudits {
      #expect(
        abs(audit.firstButtonMinX - baselineMinX) < 0.5,
        "[\(audit.label)] 首按钮 minX=\(audit.firstButtonMinX) 与基准 \(baselineMinX) 不一致"
      )
      #expect(
        abs((audit.cardWidth - audit.trailingButtonMaxX) - 8.0) < 0.5,
        "[\(audit.label)] 最右复制按钮距卡片右缘应为 8pt，实测 \(audit.cardWidth - audit.trailingButtonMaxX)"
      )
    }
  }

  @Test
  func 四大模块_最小卡宽290pt与常见卡宽380pt_非expandedOnly按钮全量显示无重叠无裁切() throws {
    let cards: [MacNativeCardModel] = [
      MacNativeCardModel(
        id: "sub-min",
        accessibilityIdentifier: "sub-min",
        title: "订阅卡片",
        subtitle: "远程订阅",
        tags: [],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "link",
        trailingBadgeText: "远程",
        trailingBadgeStyle: .tag,
        footerButtons: [
          MacNativeCardFooterButtonModel(
            id: "edit", title: "编辑", systemImage: "pencil", isPrimary: true),
          MacNativeCardFooterButtonModel(
            id: "export", title: "导出", systemImage: "square.and.arrow.up"),
          MacNativeCardFooterButtonModel(id: "preview", title: "预览", systemImage: "eye"),
          MacNativeCardFooterButtonModel(
            id: "share", title: "分享", systemImage: "paperplane", expandedOnly: true),
          MacNativeCardFooterButtonModel(
            id: "copy", title: "复制", systemImage: "doc.on.doc", alignsTrailing: true),
        ],
        fixedHeight: SubStoreResourceCardHeight.subscription
      ),
      MacNativeCardModel(
        id: "file-min",
        accessibilityIdentifier: "file-min",
        title: "文件卡片",
        subtitle: "本地文件",
        tags: [],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "doc.text",
        trailingBadgeText: "YAML",
        trailingBadgeStyle: .tag,
        footerButtons: [
          MacNativeCardFooterButtonModel(
            id: "edit", title: "编辑", systemImage: "pencil", isPrimary: true),
          MacNativeCardFooterButtonModel(id: "preview", title: "预览", systemImage: "eye"),
          MacNativeCardFooterButtonModel(
            id: "code", title: "代码", systemImage: "chevron.left.forwardslash.chevron.right"),
          MacNativeCardFooterButtonModel(
            id: "share", title: "分享", systemImage: "paperplane", expandedOnly: true),
          MacNativeCardFooterButtonModel(
            id: "copy", title: "复制", systemImage: "doc.on.doc", alignsTrailing: true),
        ],
        fixedHeight: SubStoreResourceCardHeight.file
      ),
      MacNativeCardModel(
        id: "artifact-min",
        accessibilityIdentifier: "artifact-min",
        title: "同步产物卡片",
        subtitle: "订阅「主力」· 刚刚",
        tags: [],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "arrow.triangle.2.circlepath",
        trailingBadgeText: "ClashMeta",
        trailingBadgeStyle: .tag,
        toggleState: true,
        footerButtons: [
          MacNativeCardFooterButtonModel(
            id: "edit", title: "编辑", systemImage: "pencil", isPrimary: true),
          MacNativeCardFooterButtonModel(
            id: "sync", title: "立即同步", systemImage: "arrow.triangle.2.circlepath"),
          MacNativeCardFooterButtonModel(id: "directLink", title: "直链", systemImage: "link"),
          MacNativeCardFooterButtonModel(
            id: "copyConfig", title: "复制", systemImage: "doc.on.doc", alignsTrailing: true),
        ],
        fixedHeight: SubStoreResourceCardHeight.artifact
      ),
      MacNativeCardModel(
        id: "share-min",
        accessibilityIdentifier: "share-min",
        title: "公开分享卡片",
        subtitle: "订阅 · 团队",
        tags: [],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "square.and.arrow.up",
        trailingBadgeText: "有效",
        trailingBadgeStyle: .pill(.ok),
        footerButtons: [
          MacNativeCardFooterButtonModel(
            id: "edit", title: "编辑", systemImage: "pencil", isPrimary: true),
          MacNativeCardFooterButtonModel(
            id: "export", title: "导出", systemImage: "square.and.arrow.up"),
          MacNativeCardFooterButtonModel(id: "qr", title: "二维码", systemImage: "qrcode"),
          MacNativeCardFooterButtonModel(
            id: "copy", title: "复制", systemImage: "doc.on.doc", alignsTrailing: true),
        ],
        fixedHeight: SubStoreResourceCardHeight.share
      ),
    ]

    let expectedAt290: [String: [String]] = [
      "sub-min": ["edit", "export", "preview", "copy"],
      "file-min": ["edit", "preview", "code", "copy"],
      "artifact-min": ["edit", "sync", "directLink", "copyConfig"],
      "share-min": ["edit", "export", "qr", "copy"],
    ]
    let expectedAt380: [String: [String]] = [
      "sub-min": ["edit", "export", "preview", "share", "copy"],
      "file-min": ["edit", "preview", "code", "share", "copy"],
      "artifact-min": ["edit", "sync", "directLink", "copyConfig"],
      "share-min": ["edit", "export", "qr", "copy"],
    ]

    let appearance = try #require(NSAppearance(named: .aqua))
    for (widthLabel, availableWidth, expectedWidth, expectedMap) in [
      ("290pt最小卡宽", CGFloat(322), CGFloat(290), expectedAt290),
      ("380pt常见卡宽", CGFloat(412), CGFloat(380), expectedAt380),
    ] {
      let sections = [
        MacNativeGridSectionModel(
          id: "width-audit",
          title: widthLabel,
          count: cards.count,
          items: cards
        )
      ]
      let (window, hostingView) = Self.mountInWindow(
        view: MacNativeResourceGridView(
          sections: sections,
          callbacks: MacNativeResourceGridCallbacks()
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity),
        size: NSSize(width: availableWidth, height: 640),
        appearance: appearance
      )
      defer { window.close() }

      let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
      for idx in cards.indices {
        let item = try #require(
          collectionView.item(at: IndexPath(item: idx, section: 0)) as? MacNativeResourceCardItem
        )
        let cardID = try #require(item.currentItemID)
        let cardW = item.view.bounds.width
        #expect(abs(cardW - expectedWidth) < 1.0, "[\(widthLabel)] 实测卡宽异常：\(cardW)")

        let buttons = item.footerButtonLayoutSnapshots
        #expect(
          buttons.map(\.id) == expectedMap[cardID],
          "[\(widthLabel)] \(cardID) 底槽按钮被吞掉或未按预期展示：\(buttons.map(\.id))"
        )
        for btnIdx in buttons.indices {
          let btn = buttons[btnIdx]
          #expect(btn.title != nil && !(btn.title?.isEmpty ?? true))
          #expect(btn.frame.minX >= 8.0 - 0.5 && btn.frame.maxX <= cardW - 8.0 + 0.5)
          if btnIdx > 0 {
            #expect(
              buttons[btnIdx - 1].frame.maxX + 3.5 <= btn.frame.minX,
              "[\(widthLabel)] \(cardID) 按钮间距不足或重叠：\(buttons[btnIdx - 1].frame) vs \(btn.frame)"
            )
          }
        }
      }
    }
  }

  // MARK: - 13. 排序模式拖拽落点、协调器语义与卡片交互禁用回归测试

  @Test
  func 自适应网格布局_拖拽落点与插入指示条_单列与多列首中尾精准定位() async throws {
    let makeCard: (String) -> MacNativeCardModel = { id in
      MacNativeCardModel(
        id: id,
        accessibilityIdentifier: id,
        title: id,
        subtitle: "remote",
        tags: [],
        iconURL: nil,
        isIconColor: true,
        iconFit: .contain,
        fallbackSystemImage: "bolt.horizontal",
        trailingBadgeText: "远程",
        trailingBadgeStyle: .tag,
        footerButtons: [],
        isSelected: false,
        isReordering: true,
        fixedHeight: SubStoreResourceCardHeight.subscription
      )
    }

    let sections = [
      MacNativeGridSectionModel(
        id: "sec-a",
        title: "分区 A",
        count: 5,
        isCollapsed: false,
        canReorderItems: true,
        items: (0..<5).map { makeCard("a-\($0)") }
      ),
      MacNativeGridSectionModel(
        id: "sec-b",
        title: "分区 B",
        count: 2,
        isCollapsed: false,
        canReorderItems: true,
        items: (0..<2).map { makeCard("b-\($0)") }
      ),
    ]

    let lightAppearance = try #require(NSAppearance(named: .aqua))

    // 1) 多列网格（1100pt 宽，预期 >= 3 列）
    let (multiWindow, multiHost) = Self.mountInWindow(
      view: MacNativeResourceGridView(
        sections: sections,
        callbacks: MacNativeResourceGridCallbacks()
      )
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity),
      size: NSSize(width: 1100, height: 760),
      appearance: lightAppearance
    )
    defer { multiWindow.close() }

    let (_, multiLayout) = try Self.requireNativeGrid(in: multiHost)
    let cols = multiLayout.currentColumnCount
    #expect(cols >= 3, "1100pt 宽窗口应为多列（>=3列），实际=\(cols)")

    let f0 = try #require(
      multiLayout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame)
    let f1 = try #require(
      multiLayout.layoutAttributesForItem(at: IndexPath(item: 1, section: 0))?.frame)
    let fRowEnd = try #require(
      multiLayout.layoutAttributesForItem(at: IndexPath(item: cols - 1, section: 0))?.frame
    )
    let fLast = try #require(
      multiLayout.layoutAttributesForItem(at: IndexPath(item: 4, section: 0))?.frame)
    let fSecB0 = try #require(
      multiLayout.layoutAttributesForItem(at: IndexPath(item: 0, section: 1))?.frame)

    // 首项前半部 -> index 0
    let drop0Before = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: f0.minX + 12, y: f0.midY))
    )
    #expect(drop0Before.indexPath == IndexPath(item: 0, section: 0))
    #expect(drop0Before.frame.width < drop0Before.frame.height, "多列插入指示条应为竖直条")
    #expect(drop0Before.frame.maxX <= f0.minX + 1)

    // 首项后半部 -> index 1（竖直条落在 f0 与 f1 间距中）
    let drop0After = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: f0.maxX - 12, y: f0.midY))
    )
    #expect(drop0After.indexPath == IndexPath(item: 1, section: 0))
    #expect(drop0After.frame.midX > f0.maxX - 1 && drop0After.frame.midX < f1.minX + 1)

    // 中间项前半部 -> index 1；后半部 -> index 2
    let drop1Before = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: f1.minX + 10, y: f1.midY))
    )
    #expect(drop1Before.indexPath == IndexPath(item: 1, section: 0))
    let drop1After = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: f1.maxX - 10, y: f1.midY))
    )
    #expect(drop1After.indexPath == IndexPath(item: 2, section: 0))

    // 第一行行尾卡后半部 -> index == cols（插在行尾之后 / 下一行之前）
    let dropRowEndAfter = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: fRowEnd.maxX - 8, y: fRowEnd.midY))
    )
    #expect(dropRowEndAfter.indexPath == IndexPath(item: cols, section: 0))

    // 末项后半部与右侧空白 -> index == 5（count）
    let dropLastAfter = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: fLast.maxX + 20, y: fLast.midY))
    )
    #expect(dropLastAfter.indexPath == IndexPath(item: 5, section: 0))
    #expect(dropLastAfter.frame.minX >= fLast.maxX - 1)
    #expect(dropLastAfter.zIndex == 1000)

    // 第二分区首项前半部 -> section 1, item 0
    let dropSecB = try #require(
      multiLayout.layoutAttributesForDropTarget(at: NSPoint(x: fSecB0.minX + 10, y: fSecB0.midY))
    )
    #expect(dropSecB.indexPath == IndexPath(item: 0, section: 1))

    // 2) 单列布局（340pt 宽，预期 1 列）
    let (singleWindow, singleHost) = Self.mountInWindow(
      view: MacNativeResourceGridView(
        sections: [sections[0]],
        callbacks: MacNativeResourceGridCallbacks()
      )
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity),
      size: NSSize(width: 340, height: 820),
      appearance: lightAppearance
    )
    defer { singleWindow.close() }

    let (_, singleLayout) = try Self.requireNativeGrid(in: singleHost)
    #expect(singleLayout.currentColumnCount == 1, "340pt 宽应为单列布局")

    let s0 = try #require(
      singleLayout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame)
    let s1 = try #require(
      singleLayout.layoutAttributesForItem(at: IndexPath(item: 1, section: 0))?.frame)
    let s4 = try #require(
      singleLayout.layoutAttributesForItem(at: IndexPath(item: 4, section: 0))?.frame)

    // 单列：卡片 0 上半部 -> item 0，且为水平插入条
    let singleBefore0 = try #require(
      singleLayout.layoutAttributesForDropTarget(at: NSPoint(x: s0.minX + 16, y: s0.minY + 12))
    )
    #expect(singleBefore0.indexPath == IndexPath(item: 0, section: 0))
    #expect(singleBefore0.frame.width > singleBefore0.frame.height, "单列插入指示条应为水平条")

    // 单列：卡片 0 下半部（偏左 X）-> item 1，水平条落在 s0 与 s1 之间
    let singleAfter0 = try #require(
      singleLayout.layoutAttributesForDropTarget(at: NSPoint(x: s0.minX + 16, y: s0.maxY - 12))
    )
    #expect(singleAfter0.indexPath == IndexPath(item: 1, section: 0))
    #expect(singleAfter0.frame.midY > s0.maxY - 1 && singleAfter0.frame.midY < s1.minY + 1)

    // 单列：末项下半部 -> item 5（count）
    let singleAfterLast = try #require(
      singleLayout.layoutAttributesForDropTarget(at: NSPoint(x: s4.midX, y: s4.maxY - 8))
    )
    #expect(singleAfterLast.indexPath == IndexPath(item: 5, section: 0))
    #expect(singleAfterLast.frame.minY >= s4.maxY - 1)
  }

  @Test
  func 原生网格排序协调器_可选状态拖拽预览跨区拒绝与全模块索引语义() async throws {
    var movedEvents: [(String, Int, Int)] = []

    let makeSections: (Bool) -> [MacNativeGridSectionModel] = { reordering in
      let makeCard: (String) -> MacNativeCardModel = { id in
        MacNativeCardModel(
          id: id,
          accessibilityIdentifier: id,
          title: id,
          subtitle: "remote",
          tags: [],
          iconURL: nil,
          isIconColor: true,
          iconFit: .contain,
          fallbackSystemImage: "bolt.horizontal",
          trailingBadgeText: "远程",
          trailingBadgeStyle: .tag,
          footerButtons: [
            MacNativeCardFooterButtonModel(
              id: "export",
              title: "导出",
              systemImage: "square.and.arrow.up",
              isPrimary: true
            )
          ],
          isSelected: false,
          isReordering: reordering,
          fixedHeight: SubStoreResourceCardHeight.subscription,
          dragPayload: "payload:\(id)"
        )
      }
      return [
        MacNativeGridSectionModel(
          id: "sec-0",
          title: "分区 0",
          count: 4,
          canReorderItems: reordering,
          items: ["A", "B", "C", "D"].map(makeCard)
        ),
        MacNativeGridSectionModel(
          id: "sec-1",
          title: "分区 1",
          count: 2,
          canReorderItems: reordering,
          items: ["X", "Y"].map(makeCard)
        ),
      ]
    }

    let hostState = ReorderTestHostState(isReordering: false)
    let callbacks = MacNativeResourceGridCallbacks(
      onMoveItem: { movedEvents.append(($0, $1, $2)) }
    )
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: ReorderTestHostView(
        state: hostState,
        makeSections: makeSections,
        callbacks: callbacks
      ),
      size: NSSize(width: 1100, height: 680),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
    let delegate = try #require(collectionView.delegate)
    let dragEvent = try #require(
      NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: NSPoint(x: 40, y: 40),
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 200,
        clickCount: 1,
        pressure: 1
      )
    )

    // 1) 非排序模式：isSelectable == false，禁止拖拽
    #expect(collectionView.isSelectable == false)
    #expect(
      delegate.collectionView?(
        collectionView,
        canDragItemsAt: [IndexPath(item: 0, section: 0)],
        with: dragEvent
      ) == false
    )
    #expect(
      delegate.collectionView?(
        collectionView,
        pasteboardWriterForItemAt: IndexPath(item: 0, section: 0)
      ) == nil
    )

    // 2) 开启排序模式：同一个 collectionView 实例通过 updateNSView 动态开启 isSelectable == true，允许拖拽且预览完整
    hostState.isReordering = true
    Self.settleWindow(window: window, hostingView: hostingView)
    #expect(collectionView.isSelectable == true)

    let firstCard = try #require(
      collectionView.item(at: IndexPath(item: 0, section: 0)) as? MacNativeResourceCardItem
    )
    let dragComponents = firstCard.draggingImageComponents
    #expect(dragComponents.count == 1)
    let component = try #require(dragComponents.first)
    #expect(component.frame.origin == .zero)
    #expect(abs(component.frame.width - firstCard.view.bounds.width) < 0.5)
    #expect(abs(component.frame.height - firstCard.view.bounds.height) < 0.5)
    let dragImg = try #require(component.contents as? NSImage)
    #expect(dragImg.size.width > 100 && dragImg.size.height > 80)

    #expect(
      delegate.collectionView?(
        collectionView,
        canDragItemsAt: [IndexPath(item: 0, section: 0)],
        with: dragEvent
      ) == true
    )
    #expect(
      (delegate.collectionView?(
        collectionView,
        pasteboardWriterForItemAt: IndexPath(item: 0, section: 0)
      ) as? NSString) == "payload:A"
    )

    let mockDragInfo = NativeGridMockDraggingInfo()
    let dummySession = NSDraggingSession()

    func simulateDrop(from sourceIP: IndexPath, to targetIP: IndexPath) -> (
      validateOp: NSDragOperation?, dropOp: NSCollectionView.DropOperation, accepted: Bool?
    ) {
      delegate.collectionView?(
        collectionView,
        draggingSession: dummySession,
        willBeginAt: .zero,
        forItemsAt: [sourceIP]
      )
      var proposedNSIP: NSIndexPath = targetIP as NSIndexPath
      var proposedDropOp: NSCollectionView.DropOperation = .on
      let op = delegate.collectionView?(
        collectionView,
        validateDrop: mockDragInfo,
        proposedIndexPath: &proposedNSIP,
        dropOperation: &proposedDropOp
      )
      let accepted: Bool?
      if op == .move {
        #expect(collectionView.isDropGapIndicatorVisible == true)
        accepted = delegate.collectionView?(
          collectionView,
          acceptDrop: mockDragInfo,
          indexPath: targetIP,
          dropOperation: proposedDropOp
        )
      } else {
        #expect(collectionView.isDropGapIndicatorVisible == false)
        accepted = nil
      }
      delegate.collectionView?(
        collectionView,
        draggingSession: dummySession,
        endedAt: .zero,
        dragOperation: op == .move ? .move : []
      )
      return (op, proposedDropOp, accepted)
    }

    // 验证拖起期间源卡片透明降低，结束后恢复
    delegate.collectionView?(
      collectionView,
      draggingSession: dummySession,
      willBeginAt: .zero,
      forItemsAt: [IndexPath(item: 0, section: 0)]
    )
    #expect(firstCard.view.alphaValue < 0.6)
    delegate.collectionView?(
      collectionView,
      draggingSession: dummySession,
      endedAt: .zero,
      dragOperation: []
    )
    #expect(firstCard.view.alphaValue == 1.0)

    // 跨分区拒绝（0 -> section 1）
    let crossResult = simulateDrop(
      from: IndexPath(item: 0, section: 0),
      to: IndexPath(item: 1, section: 1)
    )
    #expect(crossResult.validateOp == [])
    #expect(movedEvents.isEmpty)

    // 原地不动拒绝（0 -> 0 与 0 -> 1）
    #expect(
      simulateDrop(from: IndexPath(item: 0, section: 0), to: IndexPath(item: 0, section: 0))
        .validateOp == []
    )
    #expect(
      simulateDrop(from: IndexPath(item: 0, section: 0), to: IndexPath(item: 1, section: 0))
        .validateOp == []
    )
    #expect(movedEvents.isEmpty)

    // 前移（0 -> 3）、后移至首位（3 -> 0）、拖至末尾（0 -> 4 == count）
    let forward = simulateDrop(
      from: IndexPath(item: 0, section: 0),
      to: IndexPath(item: 3, section: 0)
    )
    #expect(forward.validateOp == .move)
    #expect(forward.dropOp == .before)
    #expect(forward.accepted == true)
    #expect(collectionView.isDropGapIndicatorVisible == false)

    let backward = simulateDrop(
      from: IndexPath(item: 3, section: 0),
      to: IndexPath(item: 0, section: 0)
    )
    #expect(backward.validateOp == .move)
    #expect(backward.accepted == true)

    let toEnd = simulateDrop(
      from: IndexPath(item: 0, section: 0),
      to: IndexPath(item: 4, section: 0)
    )
    #expect(toEnd.validateOp == .move)
    #expect(toEnd.accepted == true)

    #expect(movedEvents.count == 3)
    #expect(movedEvents[0] == ("sec-0", 0, 3))
    #expect(movedEvents[1] == ("sec-0", 3, 0))
    #expect(movedEvents[2] == ("sec-0", 0, 4))

    // 3) 退出排序模式：isSelectable 恢复 false 并清空选中集合
    collectionView.selectionIndexPaths = [IndexPath(item: 0, section: 0)]
    hostState.isReordering = false
    Self.settleWindow(window: window, hostingView: hostingView)
    #expect(collectionView.isSelectable == false)
    #expect(collectionView.selectionIndexPaths.isEmpty)

    // 4) 全仓 4 个业务 Store 排序索引精确语义校验（前移 0->3、后移 3->0、拖至末尾 0->4 绝不差 1 位，含后端 sort API 往返）
    let cases: [(from: Int, to: Int, expected: [String])] = [
      (0, 3, ["item-1", "item-2", "item-0", "item-3"]),
      (3, 0, ["item-3", "item-0", "item-1", "item-2"]),
      (0, 4, ["item-1", "item-2", "item-3", "item-0"]),
    ]

    for moveCase in cases {
      let sampleSubs = (0..<4).map {
        Subscription(name: "item-\($0)", source: .local, process: [])
      }
      let sampleCols = (0..<4).map {
        Collection(name: "item-\($0)", process: [], subscriptions: [])
      }
      let sampleFiles = (0..<4).map { FileDefinition(name: "item-\($0)") }
      let sampleArtifacts = (0..<4).map { Artifact(name: "item-\($0)") }
      let subShares = (0..<4).map {
        ShareRecord(type: .subscription, name: "item-\($0)", token: "tok-\($0)")
      }
      let colShare = ShareRecord(type: .collection, name: "col-0", token: "tok-col")
      let sampleShares = [subShares[0], colShare, subShares[1], subShares[2], subShares[3]]

      let env = try await Self.makeConnectedEnvironment(
        subscriptions: sampleSubs,
        collections: sampleCols,
        files: sampleFiles,
        artifacts: sampleArtifacts,
        shares: sampleShares
      )

      // SubscriptionsStore（单条订阅 + 组合订阅）
      await env.tabStores.subscriptions.load(force: true)
      await env.tabStores.subscriptions.moveSubscriptions(
        from: IndexSet(integer: moveCase.from),
        to: moveCase.to
      )
      #expect(env.tabStores.subscriptions.subscriptions.map(\.name) == moveCase.expected)

      await env.tabStores.subscriptions.moveCollections(
        from: IndexSet(integer: moveCase.from),
        to: moveCase.to
      )
      #expect(env.tabStores.subscriptions.collections.map(\.name) == moveCase.expected)

      // FilesStore
      await env.tabStores.files.load(force: true)
      await env.tabStores.files.move(from: IndexSet(integer: moveCase.from), to: moveCase.to)
      #expect(env.tabStores.files.files.map(\.name) == moveCase.expected)

      // ArtifactsStore
      await env.tabStores.artifacts.load(force: true)
      await env.tabStores.artifacts.move(from: IndexSet(integer: moveCase.from), to: moveCase.to)
      #expect(env.tabStores.artifacts.artifacts.map(\.name) == moveCase.expected)

      // SharesStore（同类型分组内排序，不影响另一类型分组）
      await env.tabStores.shares.load(force: true)
      await env.tabStores.shares.move(
        type: .subscription,
        from: IndexSet(integer: moveCase.from),
        to: moveCase.to
      )
      #expect(
        env.tabStores.shares.shares.filter { $0.type == .subscription }.map(\.name)
          == moveCase.expected
      )
      #expect(
        env.tabStores.shares.shares.filter { $0.type == .collection }.map(\.name) == ["col-0"]
      )
    }
  }

  @Test
  func 排序模式卡片交互禁用_底槽按钮开关主点击与右键菜单全禁且退出后恢复() async throws {
    var tappedPrimary: [String] = []
    var tappedFooter: [(String, String)] = []
    var toggledSwitches: [(String, Bool)] = []
    var contextMenusRequested: [String] = []
    var trailingActions: [String] = []

    let makeSections: (Bool) -> [MacNativeGridSectionModel] = { reordering in
      [
        MacNativeGridSectionModel(
          id: "sec-reorder-guard",
          title: "排序禁用保护分区",
          count: 2,
          trailingActionTitle: reordering ? L10n.tr("完成排序") : L10n.tr("排序"),
          trailingActionSystemImage: reordering ? "checkmark" : "arrow.up.arrow.down",
          trailingActionIsActive: reordering,
          canReorderItems: reordering,
          items: (0..<2).map { idx in
            MacNativeCardModel(
              id: "guard-\(idx)",
              accessibilityIdentifier: "guard-\(idx)",
              title: "保护测试卡片 \(idx)",
              subtitle: "remote · 专线",
              tags: [],
              iconURL: nil,
              isIconColor: true,
              iconFit: .contain,
              fallbackSystemImage: "arrow.triangle.2.circlepath",
              trailingBadgeText: "ClashMeta",
              trailingBadgeStyle: .tag,
              toggleState: false,
              toggleAccessibilityIdentifier: "guard-toggle-\(idx)",
              footerButtons: [
                MacNativeCardFooterButtonModel(
                  id: "edit",
                  title: "编辑",
                  systemImage: "pencil",
                  isPrimary: true
                ),
                MacNativeCardFooterButtonModel(
                  id: "sync",
                  title: "立即同步",
                  systemImage: "arrow.triangle.2.circlepath"
                ),
                MacNativeCardFooterButtonModel(
                  id: "copy",
                  title: "复制",
                  systemImage: "doc.on.doc",
                  alignsTrailing: true
                ),
              ],
              isSelected: false,
              isReordering: reordering,
              fixedHeight: SubStoreResourceCardHeight.artifact
            )
          }
        )
      ]
    }

    let callbacks = MacNativeResourceGridCallbacks(
      onPrimaryTap: { tappedPrimary.append($0) },
      onFooterButtonTap: { tappedFooter.append(($0, $1)) },
      onToggleSwitch: { toggledSwitches.append(($0, $1)) },
      onSectionTrailingAction: { trailingActions.append($0) },
      onContextMenu: { itemID in
        contextMenusRequested.append(itemID)
        return NSMenu(title: itemID)
      }
    )

    let hostState = ReorderTestHostState(isReordering: true)
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let (window, hostingView) = Self.mountInWindow(
      view: ReorderTestHostView(
        state: hostState,
        makeSections: makeSections,
        callbacks: callbacks
      ),
      size: NSSize(width: 1100, height: 640),
      appearance: lightAppearance
    )
    defer { window.close() }

    let (collectionView, _) = try Self.requireNativeGrid(in: hostingView)
    let reorderingItem = try #require(
      collectionView.item(at: IndexPath(item: 0, section: 0)) as? MacNativeResourceCardItem
    )
    let reorderingView = reorderingItem.view
    #expect(reorderingItem.isReordering == true)
    #expect(reorderingItem.footerButtonLayoutSnapshots.count == 3)

    // 1) 排序模式下：点击主体、所有底槽按钮、右上角开关均不得触发回调
    try Self.sendClick(in: window, targetView: reorderingView, localPoint: NSPoint(x: 90, y: 48))
    for btn in reorderingItem.footerButtonLayoutSnapshots {
      let center = NSPoint(x: btn.frame.midX, y: btn.frame.midY)
      try Self.sendClick(in: window, targetView: reorderingView, localPoint: center)
    }
    // 排序模式下 topY = 27，开关中心约 (w - 12 - 15, 27 + 9)
    let reorderingTogglePoint = NSPoint(x: reorderingView.bounds.width - 27, y: 36)
    try Self.sendClick(in: window, targetView: reorderingView, localPoint: reorderingTogglePoint)

    // 右键菜单在 collectionView 与卡片视图上都必须返回 nil
    let rightPointInWindow = reorderingView.convert(NSPoint(x: 90, y: 48), to: nil)
    let rightEvent = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: rightPointInWindow,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 300,
        clickCount: 1,
        pressure: 1
      )
    )
    #expect(collectionView.menu(for: rightEvent) == nil)
    #expect(reorderingView.menu(for: rightEvent) == nil)
    #expect(tappedPrimary.isEmpty)
    #expect(tappedFooter.isEmpty)
    #expect(toggledSwitches.isEmpty)
    #expect(contextMenusRequested.isEmpty)

    // 分区头「完成排序」按钮在排序模式下仍可正常点击退出
    let headerView = try #require(
      Self.findDescendants(ofType: MacNativeSectionHeaderView.self, in: collectionView).first
    )
    let actionPill = try #require(
      headerView.subviews.first { $0.accessibilityRole() == .button }
    )
    try Self.sendClick(
      in: window,
      targetView: actionPill,
      localPoint: NSPoint(x: actionPill.bounds.midX, y: actionPill.bounds.midY)
    )
    #expect(trailingActions == ["sec-reorder-guard"])

    // 2) 退出排序模式后：主体点击、所有底槽按钮、右上角开关与右键菜单全部恢复正常
    hostState.isReordering = false
    Self.settleWindow(window: window, hostingView: hostingView)

    let normalItem = try #require(
      collectionView.item(at: IndexPath(item: 0, section: 0)) as? MacNativeResourceCardItem
    )
    let normalView = normalItem.view
    #expect(normalItem.isReordering == false)

    try Self.sendClick(in: window, targetView: normalView, localPoint: NSPoint(x: 90, y: 36))
    for btn in normalItem.footerButtonLayoutSnapshots {
      try Self.sendClick(
        in: window,
        targetView: normalView,
        localPoint: NSPoint(x: btn.frame.midX, y: btn.frame.midY)
      )
    }
    let normalTogglePoint = NSPoint(x: normalView.bounds.width - 27, y: 19)
    try Self.sendClick(in: window, targetView: normalView, localPoint: normalTogglePoint)

    let normalRightWinPoint = normalView.convert(NSPoint(x: 90, y: 36), to: nil)
    let normalRightEvent = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: normalRightWinPoint,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 301,
        clickCount: 1,
        pressure: 1
      )
    )
    let restoredMenu = try #require(collectionView.menu(for: normalRightEvent))
    #expect(restoredMenu.title == "guard-0")
    #expect(tappedPrimary == ["guard-0"])
    #expect(tappedFooter.map(\.1) == ["edit", "sync", "copy"])
    #expect(toggledSwitches.count == 1)
    #expect(toggledSwitches.first?.0 == "guard-0")
    #expect(toggledSwitches.first?.1 == true)
    #expect(contextMenusRequested == ["guard-0"])
  }

  // MARK: - 通用环境装配与窗口挂载

  private struct ConnectedTestEnv {
    let appState: AppState
    let preferences: AppPreferences
    let coordinator: NavigationCoordinator
    let notifications: AppNotificationCenter
    let syncBus: ResourceSyncBus
    let tabStores: AppTabStores
    let flowsByName: [String: SubscriptionFlow]
  }

  private static func makeConnectedEnvironment(
    subscriptions: [Subscription] = [],
    collections: [Collection] = [],
    files: [FileDefinition] = [],
    artifacts: [Artifact] = [],
    shares: [ShareRecord] = []
  ) async throws -> ConnectedTestEnv {
    let flowsByName = makeFlows(for: subscriptions)
    let client = NativeGridMockAPIClient(
      subscriptions: subscriptions,
      collections: collections,
      flowsByName: flowsByName,
      files: files,
      artifacts: artifacts,
      shares: shares
    )
    return try await makeConnectedEnvironment(client: client, flowsByName: flowsByName)
  }

  private static func makeConnectedEnvironment(
    client: NativeGridMockAPIClient,
    flowsByName: [String: SubscriptionFlow]
  ) async throws -> ConnectedTestEnv {
    let baseURL = try #require(URL(string: "https://pixel.substore.local"))
    let suiteName = "NativeGridPixelTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    let secureStore = InMemorySecureStore()
    let profileStore = BackendProfileStore(defaults: defaults, secureStore: secureStore)
    let profile = BackendProfile(
      id: UUID(),
      name: "PixelTest",
      baseURL: baseURL,
      shareBaseURL: baseURL,
      createdAt: .now
    )
    try profileStore.save(profile, makeCurrent: true)

    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )
    await appState.bootstrap()

    let preferences = AppPreferences(defaults: defaults)
    let coordinator = NavigationCoordinator()
    let notifications = AppNotificationCenter()
    let syncBus = ResourceSyncBus()
    let tabStores = AppTabStores()
    tabStores.bindContext(
      appState.connectionContextID.uuidString,
      client: client,
      profile: appState.currentProfile
    )

    return ConnectedTestEnv(
      appState: appState,
      preferences: preferences,
      coordinator: coordinator,
      notifications: notifications,
      syncBus: syncBus,
      tabStores: tabStores,
      flowsByName: flowsByName
    )
  }

  private static func mountInWindow<V: View>(
    view: V,
    size: NSSize,
    appearance: NSAppearance
  ) -> (NSWindow, NSHostingView<AnyView>) {
    let rect = NSRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: rect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance

    let wrapped = AnyView(
      view.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    )
    let hostingView = NSHostingView(rootView: wrapped)
    hostingView.appearance = appearance
    hostingView.frame = rect
    window.contentView = hostingView
    window.orderBack(nil)
    settleWindow(window: window, hostingView: hostingView)
    return (window, hostingView)
  }

  private static func requireNativeGrid(
    in hostingView: NSView
  ) throws -> (MacNativeCollectionView, MacAdaptiveGridCollectionLayout) {
    let collectionView = try #require(
      findDescendants(ofType: MacNativeCollectionView.self, in: hostingView).first,
      "未能在视图树中找到 MacNativeCollectionView"
    )
    let layout = try #require(
      collectionView.collectionViewLayout as? MacAdaptiveGridCollectionLayout,
      "MacNativeCollectionView 缺少 MacAdaptiveGridCollectionLayout"
    )
    return (collectionView, layout)
  }

  private static func settleWindow(window: NSWindow, hostingView: NSView) {
    for _ in 0..<8 {
      hostingView.layoutSubtreeIfNeeded()
      window.contentView?.layoutSubtreeIfNeeded()
      hostingView.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
    }
  }

  private static func fullyVisibleIndexPaths(
    in collectionView: MacNativeCollectionView,
    scrollView: NSScrollView,
    layout: MacAdaptiveGridCollectionLayout
  ) -> [IndexPath] {
    let visibleRect = scrollView.documentVisibleRect
    return collectionView.indexPathsForVisibleItems().sorted().filter { ip in
      guard let frame = layout.layoutAttributesForItem(at: ip)?.frame else { return false }
      let inter = frame.intersection(visibleRect)
      return inter.width >= frame.width * 0.85 && inter.height >= frame.height * 0.55
    }
  }

  // MARK: - 双路径像素审计（bitmapImageRepForCachingDisplay + CALayer.render）

  private static func auditCardsDualCapture(
    indexPaths: [IndexPath],
    hostingView: NSView,
    collectionView: MacNativeCollectionView,
    layout: MacAdaptiveGridCollectionLayout,
    appearance: NSAppearance
  ) throws -> [DualCaptureAudit] {
    // 路径 A：AppKit 整窗位图捕获
    let hostBitmap = try #require(
      hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds)
    )
    hostingView.cacheDisplay(in: hostingView.bounds, to: hostBitmap)
    let bitmapCG = try #require(hostBitmap.cgImage)

    // 路径 B：CoreAnimation 整窗图层树合成渲染
    let layerW = max(1, Int(hostingView.bounds.width))
    let layerH = max(1, Int(hostingView.bounds.height))
    let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let layerCtx = try #require(
      CGContext(
        data: nil,
        width: layerW,
        height: layerH,
        bitsPerComponent: 8,
        bytesPerRow: layerW * 4,
        space: srgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    let hostLayer = try #require(hostingView.layer)
    hostLayer.render(in: layerCtx)
    let layerCG = try #require(layerCtx.makeImage())

    let scaleX = CGFloat(bitmapCG.width) / max(hostingView.bounds.width, 1)
    let scaleY = CGFloat(bitmapCG.height) / max(hostingView.bounds.height, 1)
    let deskColor = resolveNSColor(SubStorePalette.nsDesk, for: appearance)
    let cardColor = resolveNSColor(SubStorePalette.nsCard, for: appearance)

    var results: [DualCaptureAudit] = []
    results.reserveCapacity(indexPaths.count)

    for ip in indexPaths {
      let attr = try #require(
        layout.layoutAttributesForItem(at: ip),
        "layoutAttributesForItem(at: \(ip)) 为 nil"
      )
      let rectInHost = collectionView.convert(attr.frame, to: hostingView)
      let clipped = rectInHost.intersection(hostingView.bounds)
      #expect(clipped.width > 80 && clipped.height > 40, "卡片 \(ip) 在窗口内可见区过小：\(clipped)")

      // 裁剪路径 A（Retina 缩放像素）
      let bitmapY: CGFloat =
        hostingView.isFlipped
        ? clipped.minY * scaleY
        : (hostingView.bounds.height - clipped.maxY) * scaleY
      let bitmapPixelRect = CGRect(
        x: floor(clipped.minX * scaleX),
        y: floor(bitmapY),
        width: floor(clipped.width * scaleX),
        height: floor(clipped.height * scaleY)
      ).intersection(CGRect(x: 0, y: 0, width: bitmapCG.width, height: bitmapCG.height))
      let croppedBitmap = try #require(
        bitmapCG.cropping(to: bitmapPixelRect),
        "无法裁剪位图卡片 \(ip) 区域 \(bitmapPixelRect)"
      )
      let bitmapAudit = try inspectCardImage(
        croppedBitmap,
        indexPath: ip,
        rectInHost: clipped,
        deskColor: deskColor,
        cardColor: cardColor
      )

      // 裁剪路径 B（1x CoreAnimation Layer 合成像素，CGContext 底左原点对应 yFlip）
      let layerYFlip = hostingView.bounds.height - clipped.maxY
      let layerPixelRect = CGRect(
        x: floor(clipped.minX),
        y: floor(layerYFlip),
        width: floor(clipped.width),
        height: floor(clipped.height)
      ).intersection(CGRect(x: 0, y: 0, width: layerW, height: layerH))
      let croppedLayer = try #require(
        layerCG.cropping(to: layerPixelRect),
        "无法裁剪 CALayer 卡片 \(ip) 区域 \(layerPixelRect)"
      )
      let layerAudit = try inspectCardImage(
        croppedLayer,
        indexPath: ip,
        rectInHost: clipped,
        deskColor: deskColor,
        cardColor: cardColor
      )

      results.append(DualCaptureAudit(bitmapAudit: bitmapAudit, layerAudit: layerAudit))
    }

    return results
  }

  private static func logAndAssertDualAudits(
    label: String,
    audits: [DualCaptureAudit]
  ) {
    for entry in audits {
      let b = entry.bitmapAudit
      let l = entry.layerAudit
      print(
        "[NativeGridPixelAudit:\(label)] item=\(b.indexPath) bitmap(nonDesk=\(b.nonDeskPixels)/\(b.totalPixels), card=\(b.cardPixels), ink=\(b.inkPixels), colors=\(b.distinctQuantizedColors)) layer(nonDesk=\(l.nonDeskPixels)/\(l.totalPixels), card=\(l.cardPixels), ink=\(l.inkPixels), colors=\(l.distinctQuantizedColors))"
      )

      #expect(
        b.nonDeskPixels > 5000,
        "[\(label)] 位图卡片 \(b.indexPath) 非底色像素不足：\(b.nonDeskPixels)/\(b.totalPixels)"
      )
      #expect(
        b.distinctQuantizedColors >= 6,
        "[\(label)] 位图卡片 \(b.indexPath) 颜色多样性不足：\(b.distinctQuantizedColors)"
      )
      #expect(
        l.nonDeskPixels > 1500,
        "[\(label)] CALayer 卡片 \(l.indexPath) 非底色像素不足：\(l.nonDeskPixels)/\(l.totalPixels)"
      )
      #expect(
        l.distinctQuantizedColors >= 6,
        "[\(label)] CALayer 卡片 \(l.indexPath) 颜色多样性不足：\(l.distinctQuantizedColors)"
      )
    }
  }

  private static func inspectCardImage(
    _ cgImage: CGImage,
    indexPath: IndexPath,
    rectInHost: NSRect,
    deskColor: NSColor,
    cardColor: NSColor
  ) throws -> CardPixelAudit {
    let width = cgImage.width
    let height = cgImage.height
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
    let srgbSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: &pixels,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: srgbSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    let deskR = Double(deskColor.redComponent)
    let deskG = Double(deskColor.greenComponent)
    let deskB = Double(deskColor.blueComponent)
    let cardR = Double(cardColor.redComponent)
    let cardG = Double(cardColor.greenComponent)
    let cardB = Double(cardColor.blueComponent)

    var nonDeskPixels = 0
    var cardPixels = 0
    var inkPixels = 0
    var quantizedColors: Set<Int> = []

    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let r8 = pixels[offset]
      let g8 = pixels[offset + 1]
      let b8 = pixels[offset + 2]
      let r = Double(r8) / 255.0
      let g = Double(g8) / 255.0
      let b = Double(b8) / 255.0

      let q = ((Int(r8) >> 4) << 8) | ((Int(g8) >> 4) << 4) | (Int(b8) >> 4)
      quantizedColors.insert(q)

      let diffDesk = max(abs(r - deskR), max(abs(g - deskG), abs(b - deskB)))
      if diffDesk > 0.02 {
        nonDeskPixels += 1
      }
      let diffCard = max(abs(r - cardR), max(abs(g - cardG), abs(b - cardB)))
      if diffCard < 0.04 {
        cardPixels += 1
      }
      if diffCard > 0.12 && diffDesk > 0.10 {
        inkPixels += 1
      }
    }

    return CardPixelAudit(
      indexPath: indexPath,
      rectInHost: rectInHost,
      totalPixels: width * height,
      nonDeskPixels: nonDeskPixels,
      distinctQuantizedColors: quantizedColors.count,
      cardPixels: cardPixels,
      inkPixels: inkPixels
    )
  }

  private static func sendClick(
    in window: NSWindow,
    targetView: NSView,
    localPoint: NSPoint
  ) throws {
    let winPoint = targetView.convert(localPoint, to: nil)
    let down = try #require(
      NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: winPoint,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1
      )
    )
    let up = try #require(
      NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: winPoint,
        modifierFlags: [],
        timestamp: 0.01,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 2,
        clickCount: 1,
        pressure: 0
      )
    )
    targetView.mouseDown(with: down)
    targetView.mouseUp(with: up)
  }

  private static func resolveNSColor(_ color: NSColor, for appearance: NSAppearance) -> NSColor {
    var resolved = color
    appearance.performAsCurrentDrawingAppearance {
      resolved = color.usingColorSpace(.sRGB) ?? color
    }
    return resolved
  }

  private static func findDescendants<T: NSView>(ofType type: T.Type, in root: NSView) -> [T] {
    var results: [T] = []
    if let matched = root as? T {
      results.append(matched)
    }
    for child in root.subviews {
      results.append(contentsOf: findDescendants(ofType: type, in: child))
    }
    return results
  }

  // MARK: - 四大模块测试数据集工厂

  private static func makeRemoteSubscriptionsWithFlow(count: Int) -> [Subscription] {
    let tagPool: [[String]?] = [
      ["主力", "香港", "低倍率"],
      ["备用", "日本"],
      ["欧美", "高速", "专线"],
      ["新加坡"],
      ["主力", "家宽"],
    ]
    return (0..<count).map { index in
      Subscription(
        name: "remote-sub-\(index)",
        content: nil,
        displayName: "全球高速专线机场节点 \(index + 1)",
        remark: index.isMultiple(of: 2) ? "IPLC 跨境专线 · 自动测速" : nil,
        url: "https://pixel.substore.local/sub/\(index)",
        source: .remote,
        tag: tagPool[index % tagPool.count],
        process: []
      )
    }
  }

  private static func makeSampleCollections(count: Int) -> [Collection] {
    (0..<count).map { index in
      Collection(
        name: "collection-\(index)",
        displayName: "全地区聚合组合订阅 \(index + 1)",
        remark: "智能分流组合策略 \(index + 1)",
        process: [],
        subscriptions: ["remote-sub-\(index)", "remote-sub-\(index + 1)"],
        tag: ["主力", "聚合"]
      )
    }
  }

  private static func makeFlows(for subscriptions: [Subscription]) -> [String: SubscriptionFlow] {
    let nowSec = Int64(Date.now.timeIntervalSince1970)
    var result: [String: SubscriptionFlow] = [:]
    for (index, sub) in subscriptions.enumerated() {
      let total: Int64 = 500 * 1_073_741_824
      let usedRatio = Double((index * 13 + 15) % 95) / 100.0
      let usedTotal = Int64(Double(total) * usedRatio)
      result[sub.name] = SubscriptionFlow(
        planName: "Pro 500G",
        appURL: nil,
        remainingDays: (index % 180) + 7,
        expires: nowSec + Int64((index % 180 + 7) * 86_400),
        total: total,
        usage: SubscriptionFlow.Usage(upload: usedTotal / 4, download: usedTotal - usedTotal / 4)
      )
    }
    return result
  }

  private static func makeSampleFiles(count: Int) -> [FileDefinition] {
    (0..<count).map { index in
      let isMihomo = index.isMultiple(of: 3)
      return FileDefinition(
        name: "file-\(index)",
        displayName: isMihomo ? "Mihomo 覆写模板 \(index + 1)" : "规则分流脚本 \(index + 1)",
        remark: isMihomo ? "全平台 Mihomo 配置模板" : "自定义分流规则文件",
        type: isMihomo ? "mihomoProfile" : "file",
        source: index.isMultiple(of: 2) ? "local" : "remote",
        content: "# sample content \(index)",
        url: index.isMultiple(of: 2) ? nil : "https://pixel.substore.local/files/\(index).yaml",
        tag: isMihomo ? ["Mihomo", "主力"] : ["规则", "YAML"]
      )
    }
  }

  private static func makeSampleArtifacts(count: Int) -> [Artifact] {
    let platforms: [ArtifactPlatform] = [.clashMeta, .surge, .singBox, .loon, .stash]
    let nowMs = Int64(Date.now.timeIntervalSince1970 * 1000)
    return (0..<count).map { index in
      Artifact(
        name: "artifact-\(index)",
        displayName: "云端同步产物 \(index + 1)",
        remark: "Gist 自动同步任务 \(index + 1)",
        type: index.isMultiple(of: 2) ? .subscription : .collection,
        source: index.isMultiple(of: 2) ? "remote-sub-\(index)" : "collection-0",
        platform: platforms[index % platforms.count],
        tag: ["同步", "Gist"],
        sync: index.isMultiple(of: 2),
        cron: "0 */6 * * *",
        upload: true,
        updated: nowMs - Int64(index * 3_600_000),
        url: "https://gist.githubusercontent.com/example/artifact-\(index)"
      )
    }
  }

  private static func makeSampleShares(count: Int) -> [ShareRecord] {
    let nowMs = Int64(Date.now.timeIntervalSince1970 * 1000)
    return (0..<count).map { index in
      let isCount = index % 3 == 1
      let isDuration = index % 3 == 2
      return ShareRecord(
        type: index.isMultiple(of: 2) ? .subscription : .collection,
        name: "remote-sub-\(index)",
        displayName: "公开分享链接 \(index + 1)",
        remark: "分享给团队设备 \(index + 1)",
        tag: ["分享", index.isMultiple(of: 2) ? "长期" : "临时"],
        token: "tok-\(index)-abcdef",
        mode: isCount ? .count : (isDuration ? .duration : .forever),
        expiresIn: isDuration ? "30d" : nil,
        expiresAt: isDuration ? nowMs + Int64((index + 5) * 86_400_000) : nil,
        count: isCount ? 50 : nil,
        usedCount: isCount ? (index * 3) % 45 : nil,
        createdAt: nowMs - Int64((index + 1) * 86_400_000)
      )
    }
  }
}

// MARK: - 测试辅助（内存安全存储 / Mock APIClient / Mock NSDraggingInfo / 可观察排序宿主）

@Observable
@MainActor
private final class ReorderTestHostState {
  var isReordering: Bool

  init(isReordering: Bool) {
    self.isReordering = isReordering
  }
}

private struct ReorderTestHostView: View {
  let state: ReorderTestHostState
  let makeSections: (Bool) -> [MacNativeGridSectionModel]
  let callbacks: MacNativeResourceGridCallbacks

  var body: some View {
    MacNativeResourceGridView(
      sections: makeSections(state.isReordering),
      callbacks: callbacks
    )
    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
  }
}

private final class InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [String: Data] = [:]

  func set(_ data: Data, for key: String) throws {
    lock.lock()
    defer { lock.unlock() }
    storage[key] = data
  }

  func data(for key: String) throws -> Data? {
    lock.lock()
    defer { lock.unlock() }
    return storage[key]
  }

  func removeValue(for key: String) throws {
    lock.lock()
    defer { lock.unlock() }
    storage.removeValue(forKey: key)
  }
}

private actor NativeGridMockAPIClient: APIClient {
  private var subscriptions: [Subscription]
  private var collections: [Collection]
  private var flowsByName: [String: SubscriptionFlow]
  private var files: [FileDefinition]
  private var artifacts: [Artifact]
  private var shares: [ShareRecord]

  init(
    subscriptions: [Subscription] = [],
    collections: [Collection] = [],
    flowsByName: [String: SubscriptionFlow] = [:],
    files: [FileDefinition] = [],
    artifacts: [Artifact] = [],
    shares: [ShareRecord] = []
  ) {
    self.subscriptions = subscriptions
    self.collections = collections
    self.flowsByName = flowsByName
    self.files = files
    self.artifacts = artifacts
    self.shares = shares
  }

  func replaceSubscriptions(
    _ subscriptions: [Subscription],
    collections: [Collection],
    flowsByName: [String: SubscriptionFlow]
  ) {
    self.subscriptions = subscriptions
    self.collections = collections
    self.flowsByName = flowsByName
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    let encoder = JSONEncoder()
    switch (endpoint.method, endpoint.pathSegments) {
    case (.get, ["api", "utils", "env"]):
      return try endpoint.decode(
        Data(
          #"{"status":"success","data":{"backend":"Node","version":"2.20.0","feature":{"share":true,"archive":true}}}"#
            .utf8
        ),
        response
      )
    case (.get, ["api", "subs"]):
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: subscriptions))
      return try endpoint.decode(data, response)
    case (.get, ["api", "collections"]):
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: collections))
      return try endpoint.decode(data, response)
    case (.get, ["api", "files"]):
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: files))
      return try endpoint.decode(data, response)
    case (.get, ["api", "artifacts"]):
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: artifacts))
      return try endpoint.decode(data, response)
    case (.get, ["api", "tokens"]):
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: shares))
      return try endpoint.decode(data, response)
    case (.post, ["api", "sort", "subs"]):
      if let body = endpoint.body, let order = try? JSONDecoder().decode([String].self, from: body)
      {
        let map = Dictionary(uniqueKeysWithValues: subscriptions.map { ($0.name, $0) })
        subscriptions = order.compactMap { map[$0] }
      }
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: subscriptions))
      return try endpoint.decode(data, response)
    case (.post, ["api", "sort", "collections"]):
      if let body = endpoint.body, let order = try? JSONDecoder().decode([String].self, from: body)
      {
        let map = Dictionary(uniqueKeysWithValues: collections.map { ($0.name, $0) })
        collections = order.compactMap { map[$0] }
      }
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: collections))
      return try endpoint.decode(data, response)
    case (.post, ["api", "sort", "files"]):
      if let body = endpoint.body, let order = try? JSONDecoder().decode([String].self, from: body)
      {
        let map = Dictionary(uniqueKeysWithValues: files.map { ($0.name, $0) })
        files = order.compactMap { map[$0] }
      }
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: files))
      return try endpoint.decode(data, response)
    case (.post, ["api", "sort", "artifacts"]):
      if let body = endpoint.body, let order = try? JSONDecoder().decode([String].self, from: body)
      {
        let map = Dictionary(uniqueKeysWithValues: artifacts.map { ($0.name, $0) })
        artifacts = order.compactMap { map[$0] }
      }
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: artifacts))
      return try endpoint.decode(data, response)
    case (.post, ["api", "sort", "tokens"]):
      if let body = endpoint.body, let order = try? JSONDecoder().decode([String].self, from: body)
      {
        let map = Dictionary(uniqueKeysWithValues: shares.map { ($0.id, $0) })
        shares = order.compactMap { map[$0] }
      }
      let data = try encoder.encode(PixelMockEnvelope(status: "success", data: shares))
      return try endpoint.decode(data, response)
    case (.get, let segments)
    where segments.count == 4 && segments[0] == "api" && segments[1] == "sub"
      && segments[2] == "flow":
      if let flow = flowsByName[segments[3]] {
        let data = try encoder.encode(PixelMockEnvelope(status: "success", data: flow))
        return try endpoint.decode(data, response)
      }
      return try endpoint.decode(
        Data(#"{"status":"failed","error":{"code":"NO_FLOW_INFO","message":"no flow"}}"#.utf8),
        response
      )
    default:
      return try endpoint.decode(
        Data(#"{"status":"success","data":{}}"#.utf8),
        response
      )
    }
  }
}

private struct PixelMockEnvelope<T: Encodable>: Encodable {
  let status: String
  let data: T
}

@MainActor
private final class NativeGridMockDraggingInfo: NSObject, NSDraggingInfo {
  var draggingDestinationWindow: NSWindow? { nil }
  var draggingSourceOperationMask: NSDragOperation { .move }
  var draggingLocation: NSPoint { .zero }
  var draggedImageLocation: NSPoint { .zero }
  nonisolated var draggedImage: NSImage? { nil }
  var draggingPasteboard: NSPasteboard { .general }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 0 }
  var draggingFormation: NSDraggingFormation = .default
  var animatesToDestination: Bool = false
  var numberOfValidItemsForDrop: Int = 1
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }

  func slideDraggedImage(to screenPoint: NSPoint) {}

  func enumerateDraggingItems(
    options enumOpts: NSDraggingItemEnumerationOptions = [],
    for view: NSView?,
    classes classArray: [AnyClass],
    searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
    using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
  ) {}

  func resetSpringLoading() {}
}
