import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

/// 真实 `NSWindow + NSHostingView` 网格卡片窗口连续缩放与连续滚动帧耗时基准剖析测试：
/// - 灌入 73 条真实订阅数据（60 条远程含完整流量配额与到期日 + 13 条组合订阅）；
/// - 实测 15 步窗口连续缩放（960 → 1920pt）与 20 步网格连续滚动（顶部到底部）的平均与 P95 单帧耗时。
@MainActor
struct GridScrollAndResizePerfTests {
  private struct FrameTimingSummary: Sendable {
    let label: String
    let samplesMs: [Double]

    var averageMs: Double {
      guard !samplesMs.isEmpty else { return 0 }
      return samplesMs.reduce(0, +) / Double(samplesMs.count)
    }

    var p95Ms: Double {
      guard !samplesMs.isEmpty else { return 0 }
      let sorted = samplesMs.sorted()
      let index = min(sorted.count - 1, max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1))
      return sorted[index]
    }

    var maxMs: Double {
      samplesMs.max() ?? 0
    }

    var formattedReport: String {
      let detail = samplesMs.map { String(format: "%.2f", $0) }.joined(separator: ", ")
      return String(
        format: "[GridPerf:%@] steps=%d avg=%.2fms p95=%.2fms max=%.2fms samples=[%@]",
        label,
        samplesMs.count,
        averageMs,
        p95Ms,
        maxMs,
        detail
      )
    }
  }

  @Test
  func 实测七十三条订阅卡片窗口连续缩放与网格滚动帧耗时基准() async throws {
    let baseURL = try #require(URL(string: "https://bench.substore.local"))
    let subscriptions = Self.makeRemoteSubscriptionsWithFlow(count: 60)
    let collections = Self.makeSampleCollections(count: 13)
    let flowsByName = Self.makeFlows(for: subscriptions)
    let client = PerfBenchmarkAPIClient(
      subscriptions: subscriptions,
      collections: collections,
      flowsByName: flowsByName
    )

    let appState = AppState(apiClient: client)
    let preferences = AppPreferences(
      defaults: UserDefaults(suiteName: "GridScrollAndResizePerfTests.\(UUID().uuidString)")!
    )
    preferences.quotaDisplayMode = .ringAndText
    preferences.subscriptionsSectionCollapsed = false
    preferences.collectionsSectionCollapsed = false

    let coordinator = NavigationCoordinator()
    coordinator.selectedSection = .subscriptions
    let notifications = AppNotificationCenter()
    let syncBus = ResourceSyncBus()
    let tabStores = AppTabStores()

    // 预加载 73 条真实数据并预填充全部 60 条流量信息，确保首帧即满载 73 张卡片
    let contextID = appState.connectionContextID.uuidString
    tabStores.subscriptions.bindContext(contextID, client: client, baseURL: baseURL)
    await tabStores.subscriptions.load(force: true)
    for (name, flow) in flowsByName {
      tabStores.subscriptions.flowStates[name] = .available(flow)
    }

    #expect(tabStores.subscriptions.subscriptions.count == 60)
    #expect(tabStores.subscriptions.collections.count == 13)
    #expect(
      tabStores.subscriptions.subscriptions.count + tabStores.subscriptions.collections.count == 73)

    // 挂载真实 NSWindow (初始 1200×800) + NSHostingView(rootView: SubscriptionListView()...)
    let initialRect = NSRect(x: 0, y: 0, width: 1200, height: 800)
    let window = NSWindow(
      contentRect: initialRect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let rootView = SubscriptionListView()
      .environment(appState)
      .environment(preferences)
      .environment(coordinator)
      .environment(notifications)
      .environment(syncBus)
      .environment(tabStores)
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

    let hostingView = NSHostingView(rootView: rootView)
    hostingView.frame = initialRect
    window.contentView = hostingView
    window.orderBack(nil)

    // 预热首帧与 RunLoop，让 SwiftUI 完成初始挂载与布局
    Self.warmUp(window: window, hostingView: hostingView)

    // 场景 1：窗口连续缩放变形（Live Resize：960 → 1920 分 15 步）
    let resizeSteps = 15
    let startWidth: CGFloat = 960
    let endWidth: CGFloat = 1920
    var resizeSamplesMs: [Double] = []
    resizeSamplesMs.reserveCapacity(resizeSteps)

    // 先落到起始宽度 960 预热一帧，确保 15 步纯粹测量连续宽度变化
    let prepFrame = window.frameRect(
      forContentRect: NSRect(x: 0, y: 0, width: startWidth, height: 800))
    window.setFrame(prepFrame, display: false)
    hostingView.layoutSubtreeIfNeeded()
    hostingView.displayIfNeeded()

    let clock = ContinuousClock()
    for step in 1...resizeSteps {
      let progress = CGFloat(step) / CGFloat(resizeSteps)
      let width = (startWidth + (endWidth - startWidth) * progress).rounded()
      let targetFrame = window.frameRect(
        forContentRect: NSRect(x: 0, y: 0, width: width, height: 800))

      let duration = clock.measure {
        window.setFrame(targetFrame, display: false)
        hostingView.layoutSubtreeIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
      }
      resizeSamplesMs.append(Self.milliseconds(from: duration))
    }

    let resizeSummary = FrameTimingSummary(
      label: "LiveResize_960_to_1920", samplesMs: resizeSamplesMs)
    print(resizeSummary.formattedReport)

    // 恢复至 1200×800 准备测量网格连续滚动
    let scrollWindowFrame = window.frameRect(
      forContentRect: NSRect(x: 0, y: 0, width: 1200, height: 800))
    window.setFrame(scrollWindowFrame, display: false)
    Self.warmUp(window: window, hostingView: hostingView)

    // 场景 2：网格连续滚动（Scroll：y = 0 → 底部，20 步）
    let scrollView = try #require(
      Self.findPrimaryVerticalScrollView(in: hostingView),
      "未能在 SubscriptionListView 内找到主垂直 NSScrollView"
    )
    let documentView = try #require(
      scrollView.documentView,
      "主垂直 NSScrollView 缺少 documentView"
    )
    let visibleHeight = scrollView.contentView.bounds.height
    let documentHeight = documentView.bounds.height
    let maxScrollY = max(0, documentHeight - visibleHeight)
    #expect(
      maxScrollY > 400,
      "73 张卡片内容高度应明显超出视口高度（doc=\(documentHeight), visible=\(visibleHeight)）"
    )

    // 先回到顶部 y = 0
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 0))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    hostingView.layoutSubtreeIfNeeded()
    hostingView.displayIfNeeded()

    let scrollSteps = 20
    var scrollSamplesMs: [Double] = []
    scrollSamplesMs.reserveCapacity(scrollSteps)

    for step in 1...scrollSteps {
      let progress = CGFloat(step) / CGFloat(scrollSteps)
      let targetY = (maxScrollY * progress).rounded()

      let duration = clock.measure {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        hostingView.layoutSubtreeIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
      }
      scrollSamplesMs.append(Self.milliseconds(from: duration))
    }

    let scrollSummary = FrameTimingSummary(
      label: "GridScroll_0_to_Bottom", samplesMs: scrollSamplesMs)
    print(scrollSummary.formattedReport)
    print(
      String(
        format:
          "[GridPerf:Summary] docHeight=%.1f visibleHeight=%.1f maxY=%.1f | resize avg=%.2fms p95=%.2fms | scroll avg=%.2fms p95=%.2fms",
        documentHeight,
        visibleHeight,
        maxScrollY,
        resizeSummary.averageMs,
        resizeSummary.p95Ms,
        scrollSummary.averageMs,
        scrollSummary.p95Ms
      )
    )

    #expect(resizeSamplesMs.count == resizeSteps)
    #expect(scrollSamplesMs.count == scrollSteps)

    // 稳健性能回归断言（实测 Debug 约 resize avg 4.4ms / p95 8.4ms，scroll avg 1.2ms / p95 2.2ms；
    // 预留 CI 机器负载余量，严防退化回原先 47ms/151ms 与 19ms/32ms 的卡顿泥潭）
    #expect(
      resizeSummary.averageMs < 15.0,
      "窗口连续缩放平均单帧耗时回归超标：avg=\(resizeSummary.averageMs)ms（阈值 < 15ms）"
    )
    #expect(
      resizeSummary.p95Ms < 25.0,
      "窗口连续缩放 P95 单帧耗时回归超标：p95=\(resizeSummary.p95Ms)ms（阈值 < 25ms）"
    )
    #expect(
      scrollSummary.averageMs < 8.0,
      "网格连续滚动平均单帧耗时回归超标：avg=\(scrollSummary.averageMs)ms（阈值 < 8ms）"
    )
    #expect(
      scrollSummary.p95Ms < 15.0,
      "网格连续滚动 P95 单帧耗时回归超标：p95=\(scrollSummary.p95Ms)ms（阈值 < 15ms）"
    )
  }

  @Test
  func cardFooterDensity滞回区间在324至336之间严格防抖() {
    #expect(CardFooterDensity.expandThreshold == 336)
    #expect(CardFooterDensity.collapseThreshold == 324)

    // 从 standard 升档：未满 336 保持 standard，>= 336 升至 expanded
    #expect(CardFooterDensity.resolve(cardWidth: 290, current: .standard) == .standard)
    #expect(CardFooterDensity.resolve(cardWidth: 330, current: .standard) == .standard)
    #expect(CardFooterDensity.resolve(cardWidth: 335.9, current: .standard) == .standard)
    #expect(CardFooterDensity.resolve(cardWidth: 336, current: .standard) == .expanded)
    #expect(CardFooterDensity.resolve(cardWidth: 380, current: .standard) == .expanded)

    // 从 expanded 降档：滞回带 (324, 336) 内保持 expanded，<= 324 才回落 standard
    #expect(CardFooterDensity.resolve(cardWidth: 335, current: .expanded) == .expanded)
    #expect(CardFooterDensity.resolve(cardWidth: 330, current: .expanded) == .expanded)
    #expect(CardFooterDensity.resolve(cardWidth: 324.1, current: .expanded) == .expanded)
    #expect(CardFooterDensity.resolve(cardWidth: 324, current: .expanded) == .standard)
    #expect(CardFooterDensity.resolve(cardWidth: 290, current: .expanded) == .standard)
  }

  // MARK: - 辅助工具

  private static func milliseconds(from duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000.0
      + Double(duration.components.attoseconds) / 1e15
  }

  private static func warmUp(window: NSWindow, hostingView: NSView) {
    for _ in 0..<6 {
      hostingView.layoutSubtreeIfNeeded()
      window.contentView?.layoutSubtreeIfNeeded()
      hostingView.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
    }
  }

  private static func findPrimaryVerticalScrollView(in root: NSView) -> NSScrollView? {
    let allScrollViews = findDescendants(ofType: NSScrollView.self, in: root)
    return
      allScrollViews
      .filter { scrollView in
        guard let doc = scrollView.documentView else { return false }
        return doc.bounds.height > scrollView.contentView.bounds.height + 50
      }
      .max { lhs, rhs in
        let lhsHeight = lhs.documentView?.bounds.height ?? 0
        let rhsHeight = rhs.documentView?.bounds.height ?? 0
        return lhsHeight < rhsHeight
      }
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
        url: "https://bench.substore.local/sub/\(index)",
        source: .remote,
        tag: tagPool[index % tagPool.count],
        process: []
      )
    }
  }

  private static func makeSampleCollections(count: Int) -> [Collection] {
    let tagPool: [[String]?] = [
      ["主力", "聚合"],
      ["日常"],
      ["流媒体", "低延迟"],
    ]
    return (0..<count).map { index in
      Collection(
        name: "collection-\(index)",
        displayName: "全地区聚合组合订阅 \(index + 1)",
        remark: "智能分流组合策略 \(index + 1)",
        process: [],
        subscriptions: [
          "remote-sub-\(index)", "remote-sub-\(index + 1)", "remote-sub-\(index + 2)",
        ],
        tag: tagPool[index % tagPool.count]
      )
    }
  }

  private static func makeFlows(for subscriptions: [Subscription]) -> [String: SubscriptionFlow] {
    let nowSec = Int64(Date.now.timeIntervalSince1970)
    var result: [String: SubscriptionFlow] = [:]
    result.reserveCapacity(subscriptions.count)
    for (index, sub) in subscriptions.enumerated() {
      let total: Int64 = 500 * 1_073_741_824  // 500 GiB
      let usedRatio = Double((index * 13 + 15) % 95) / 100.0
      let usedTotal = Int64(Double(total) * usedRatio)
      let upload = usedTotal / 4
      let download = usedTotal - upload
      let expires = nowSec + Int64((index % 180 + 7) * 86_400)
      result[sub.name] = SubscriptionFlow(
        planName: "Pro 500G",
        appURL: nil,
        remainingDays: (index % 180) + 7,
        expires: expires,
        total: total,
        usage: SubscriptionFlow.Usage(upload: upload, download: download)
      )
    }
    return result
  }
}

private actor PerfBenchmarkAPIClient: APIClient {
  private let subscriptions: [Subscription]
  private let collections: [Collection]
  private let flowsByName: [String: SubscriptionFlow]

  init(
    subscriptions: [Subscription],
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
    case (.get, ["api", "subs"]):
      let data = try encoder.encode(PerfEnvelope(status: "success", data: subscriptions))
      return try endpoint.decode(data, response)
    case (.get, ["api", "collections"]):
      let data = try encoder.encode(PerfEnvelope(status: "success", data: collections))
      return try endpoint.decode(data, response)
    case (.get, let segments)
    where segments.count == 4 && segments[0] == "api" && segments[1] == "sub"
      && segments[2] == "flow":
      let name = segments[3]
      if let flow = flowsByName[name] {
        let data = try encoder.encode(PerfEnvelope(status: "success", data: flow))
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

private struct PerfEnvelope<T: Encodable>: Encodable {
  let status: String
  let data: T
}
