import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct DeviceAcceptanceRegressionTests {
  // MARK: - 根治 1：真实 NSWindow 从 1440pt 缩到 960pt 实时回落 4 列 → 2 列且硬锁最小尺寸

  @Test
  func 真实NSWindow从1440缩到960时主内容区实时回落至2列且无回撑溢出并硬锁最小尺寸() throws {
    let minSize = NSSize(
      width: SubStoreMetrics.Shell.minWindowWidth,
      height: SubStoreMetrics.Shell.minWindowHeight
    )
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1440, height: 800),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    final class WidthBox {
      var sheetWidth: CGFloat = 0
    }
    let widthBox = WidthBox()
    let sampleSubs = Self.makeSampleSubscriptions(count: 16)
    let flowStates = ObservedByKey<String, FlowState>()

    let harness = ResizeHarnessView(
      subscriptions: sampleSubs,
      flowStates: flowStates,
      minSize: minSize
    ) { width in
      widthBox.sheetWidth = width
    }

    let hostingView = NSHostingView(rootView: harness)
    hostingView.frame = NSRect(x: 0, y: 0, width: 1440, height: 800)
    window.contentView = hostingView
    window.orderBack(nil)

    Self.pumpLayout(window: window, hostingView: hostingView)

    // 宽窗 1440pt：主浮卡约 1204pt（contentWidth ~1172pt），按 290..380pt 自适应为 3 列
    let wideWidth = widthBox.sheetWidth
    let wideLayout = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: wideWidth)
    #expect(wideWidth >= 1190 && wideWidth <= 1220, "1440pt 窗宽下主浮卡实测宽度异常：\(wideWidth)")
    #expect(wideLayout.columnCount == 3, "1440pt 窗宽下应为 3 列，实测 \(wideLayout.columnCount)")
    #expect(SubStoreAdaptiveCardGridLayout.nonExpandingGridItemMinimum == 10)

    // 将窗口缩窄至 960×640，验证绝无宽度反馈死锁，主内容区实时回落至 724pt（2 列）
    let targetRect = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 960, height: 640))
    window.setFrame(targetRect, display: true)
    Self.pumpLayout(window: window, hostingView: hostingView)

    let narrowWidth = widthBox.sheetWidth
    let narrowLayout = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: narrowWidth)
    #expect(window.frame.width >= 960)
    #expect(window.frame.height >= 640)
    #expect(window.minSize.width >= minSize.width)
    #expect(window.minSize.height >= minSize.height)
    #expect(window.contentMinSize.width >= minSize.width)
    #expect(window.contentMinSize.height >= minSize.height)
    #expect(
      narrowWidth >= 710 && narrowWidth <= 730,
      "960pt 窗宽下主浮卡宽度应回落至 ~724pt，实测 \(narrowWidth)（存在反撑死锁！）"
    )
    #expect(narrowLayout.columnCount == 2, "960pt 窗宽下应回落为 2 列，实测 \(narrowLayout.columnCount)")
    #expect(
      hostingView.fittingSize.width <= 960.5,
      "根视图最小 fitting 宽度不得撑破 960pt，实测 \(hostingView.fittingSize.width)"
    )

    // 尝试将窗口程序化压破 960×640，验证 minSize / contentMinSize 兜底回弹硬锁
    window.setFrame(NSRect(x: 0, y: 0, width: 720, height: 480), display: true)
    Self.pumpLayout(window: window, hostingView: hostingView)
    #expect(window.frame.width >= 960, "最小窗宽硬锁失效，实测 \(window.frame.width)")
    #expect(window.frame.height >= 640, "最小窗高硬锁失效，实测 \(window.frame.height)")
  }

  // MARK: - 新增：左下角云端同步快捷卡状态与格式化契约测试

  @Test
  func 侧边栏云端同步快捷卡状态推导与同步时间格式化准确() throws {
    let shanghaiTZ = try #require(TimeZone(identifier: "Asia/Shanghai"))

    var components = DateComponents()
    components.calendar = Calendar(identifier: .gregorian)
    components.timeZone = shanghaiTZ
    components.year = 2026
    components.month = 11
    components.day = 28
    components.hour = 17
    components.minute = 20
    components.second = 0
    let syncDate = try #require(components.date)
    let syncTimestampMs = syncDate.timeIntervalSince1970 * 1000

    let settings = RemoteSettings(values: [
      "syncPlatform": .string("github"),
      "githubUser": .string("wddzzz"),
      "gistToken": .string("ghp_demo_token"),
      "syncTime": .number(syncTimestampMs),
    ])
    let draft = SettingsDraft(settings: settings)

    var gitlabDraft = SettingsDraft()
    gitlabDraft.syncPlatform = "gitlab"
    gitlabDraft.githubUser = "   "
    gitlabDraft.gistToken = "glpat-demo"

    // 1. 中文环境完整格式契约验证
    AppLocalization.withLanguage("zh-Hans") {
      // 未配置 Gist Token：引导去配置态 & 无记录时间显示「尚未同步」
      let unconfigured = SidebarCloudSyncSummary.make(
        settings: RemoteSettings(),
        draft: SettingsDraft(),
        writeState: .ready,
        timeZone: shanghaiTZ
      )
      #expect(unconfigured.isConfigured == false)
      #expect(unconfigured.platformTitle == "GitHub Gist")
      #expect(unconfigured.lastSyncText == "尚未同步")
      #expect(unconfigured.lastSyncFullText == nil)
      #expect(unconfigured.isBusy == false)

      // 已配置 GitHub Gist + 同步时间（2026-11-28 17:20:00 +08:00）
      let configured = SidebarCloudSyncSummary.make(
        settings: settings,
        draft: draft,
        writeState: .submitting(L10n.tr("正在上传 Gist 备份")),
        now: syncDate.addingTimeInterval(180),
        timeZone: shanghaiTZ
      )
      #expect(configured.isConfigured == true)
      #expect(configured.platformTitle == "GitHub Gist")
      #expect(configured.username == "wddzzz")
      #expect(configured.lastSyncText == "3 分钟前")
      #expect(configured.lastSyncFullText == "2026年11月28日 17:20:00")
      #expect(configured.isUploading == true)
      #expect(configured.isDownloading == false)
      #expect(configured.isBusy == true)

      // 友好相对时间各档位校验（刚刚 / 分钟前 / 小时前 / 天前 / 个月前 / 年前）
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(20),
          timeZone: shanghaiTZ
        ) == "刚刚"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(3600),
          timeZone: shanghaiTZ
        ) == "1 小时前"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(5 * 86_400),
          timeZone: shanghaiTZ
        ) == "5 天前"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(35 * 86_400),
          timeZone: shanghaiTZ
        ) == "1 个月前"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(370 * 86_400),
          timeZone: shanghaiTZ
        ) == "1 年前"
      )

      // GitLab 平台、空用户名回退与下载态
      let gitlabSummary = SidebarCloudSyncSummary.make(
        settings: RemoteSettings(),
        draft: gitlabDraft,
        writeState: .submitting(L10n.tr("正在下载 Gist 备份")),
        timeZone: shanghaiTZ
      )
      #expect(gitlabSummary.isConfigured == true)
      #expect(gitlabSummary.platformTitle == "GitLab")
      #expect(gitlabSummary.username == "已配置账号")
      #expect(gitlabSummary.lastSyncText == "尚未同步")
      #expect(gitlabSummary.isUploading == false)
      #expect(gitlabSummary.isDownloading == true)
    }

    // 2. 英文环境完整格式契约验证
    AppLocalization.withLanguage("en") {
      let unconfigured = SidebarCloudSyncSummary.make(
        settings: RemoteSettings(),
        draft: SettingsDraft(),
        writeState: .ready,
        timeZone: shanghaiTZ
      )
      #expect(unconfigured.lastSyncText == "Not synced yet")
      #expect(unconfigured.lastSyncFullText == nil)

      let configured = SidebarCloudSyncSummary.make(
        settings: settings,
        draft: draft,
        writeState: .submitting(L10n.tr("正在上传 Gist 备份")),
        now: syncDate.addingTimeInterval(180),
        timeZone: shanghaiTZ
      )
      #expect(configured.lastSyncText == "3 minutes ago")
      #expect(configured.lastSyncFullText == "Nov 28, 2026 17:20:00")
      #expect(configured.isUploading == true)
      #expect(configured.isDownloading == false)

      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(20),
          timeZone: shanghaiTZ
        ) == "Just now"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(3600),
          timeZone: shanghaiTZ
        ) == "1 hours ago"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(5 * 86_400),
          timeZone: shanghaiTZ
        ) == "5 days ago"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(35 * 86_400),
          timeZone: shanghaiTZ
        ) == "1 months ago"
      )
      #expect(
        SidebarCloudSyncSummary.formatRelativeSyncDate(
          syncDate,
          now: syncDate.addingTimeInterval(370 * 86_400),
          timeZone: shanghaiTZ
        ) == "1 years ago"
      )

      let gitlabSummary = SidebarCloudSyncSummary.make(
        settings: RemoteSettings(),
        draft: gitlabDraft,
        writeState: .submitting(L10n.tr("正在下载 Gist 备份")),
        timeZone: shanghaiTZ
      )
      #expect(gitlabSummary.username == "Account Configured")
      #expect(gitlabSummary.lastSyncText == "Not synced yet")
      #expect(gitlabSummary.isUploading == false)
      #expect(gitlabSummary.isDownloading == true)
    }
  }

  // MARK: - 根治 2：73 条订阅（60 单条 + 13 组合）100 次切换筛选项性能基准 & Equatable 隔离

  @Test
  func 七十三条订阅一百次切换筛选项与分类计算耗时远低于50ms() async throws {
    let baseURL = try #require(URL(string: "https://example.com"))
    let subs = Self.makeSampleSubscriptions(count: 60)
    let cols = Self.makeSampleCollections(count: 13)
    let client = BenchmarkSubscriptionsAPIClient(subscriptions: subs, collections: cols)

    let store = SubscriptionsStore()
    store.configure(client: client, baseURL: baseURL)
    await store.load(force: true)

    #expect(store.subscriptions.count == 60)
    #expect(store.collections.count == 13)
    #expect(store.subscriptions.count + store.collections.count == 73)

    let filters: [SubscriptionsStore.ListFilter] = [
      .all,
      .remote,
      .local,
      .untagged,
      .tag("香港"),
      .tag("日本"),
      .tag("主力"),
      .tag("备用"),
    ]

    let clock = ContinuousClock()
    var checksum = 0
    let duration = clock.measure {
      for iteration in 0..<100 {
        store.listFilter = filters[iteration % filters.count]
        store.searchText = iteration.isMultiple(of: 5) ? "节点" : ""
        // 模拟单帧 body 内多次读取筛选与分类元数据（验证缓存与计算极速）
        let filteredSubs = store.filteredSubscriptions
        let filteredCols = store.filteredCollections
        let secondSubs = store.filteredSubscriptions
        let secondCols = store.filteredCollections
        let tags = store.tags
        let flags =
          (store.hasRemoteSubscriptions ? 1 : 0)
          + (store.hasLocalSubscriptions ? 1 : 0)
          + (store.hasUntaggedItems ? 1 : 0)
        checksum +=
          filteredSubs.count + filteredCols.count + secondSubs.count + secondCols.count
          + tags.count + flags
      }
    }

    let elapsedMs =
      Double(duration.components.seconds) * 1000.0
      + Double(duration.components.attoseconds) / 1e15
    print(
      String(
        format: "[SubscriptionsPerf] 73 items × 100 filter switches = %.2f ms (checksum=%d)",
        elapsedMs,
        checksum
      )
    )
    #expect(checksum > 0)
    #expect(elapsedMs < 50.0, "73 条订阅 100 次筛选切换耗时应远低于 50ms，实测 \(elapsedMs) ms")
  }

  @Test
  func subscriptionRowView遵循Equatable阻断闭包变更导致的整屏重绘() {
    let sub = Self.makeSampleSubscriptions(count: 1)[0]
    let flowStates = ObservedByKey<String, FlowState>()

    let rowA = SubscriptionRowView(
      subscription: sub,
      flowStates: flowStates,
      isPreviewing: false,
      showsQuotaRing: true,
      onEdit: { _ = 1 },
      onExport: { _ = 2 }
    )
    let rowB = SubscriptionRowView(
      subscription: sub,
      flowStates: flowStates,
      isPreviewing: false,
      showsQuotaRing: true,
      onEdit: { _ = 99 },
      onExport: { _ = 100 }
    )
    let rowPreviewing = SubscriptionRowView(
      subscription: sub,
      flowStates: flowStates,
      isPreviewing: true,
      showsQuotaRing: true
    )

    #expect(rowA == rowB)
    #expect(rowA != rowPreviewing)
  }

  // MARK: - 根治 4：宽屏代码编辑器顶栏与设置行不超宽、不拥挤截断

  @Test
  func 代码编辑器顶栏在920最小宽下无横向溢出且操作栏布局紧凑完整() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 920, height: 680),
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let sheet = CodeEditorSheet(
      title: "WddzzzShadowrocketConfig.conf",
      initialLanguage: .auto,
      initialContent: "[General]\nbypass-system = true\n"
    ) { _, _ in true }

    let hostingView = NSHostingView(rootView: sheet)
    hostingView.frame = NSRect(x: 0, y: 0, width: 920, height: 680)
    window.contentView = hostingView
    window.orderBack(nil)

    Self.pumpLayout(window: window, hostingView: hostingView)

    // CodeEditorSheet 的 idealWidth 为 980pt、minWidth 为 920pt，顶栏不得将窗口撑破 idealWidth，且 920pt 实窗内零溢出
    #expect(
      hostingView.fittingSize.width <= 980.5,
      "CodeEditorSheet 顶栏不应把理想宽度撑破 980pt，实测 fittingWidth=\(hostingView.fittingSize.width)"
    )
    #expect(abs(hostingView.bounds.width - 920) < 0.5)
    let containers = Self.findDescendants(ofType: CodeEditorContainerView.self, in: hostingView)
    let container = try #require(containers.first)
    #expect(
      abs(container.frame.width - 920) < 1.0, "编辑器容器应精确贴合 920pt 窗宽，实测 \(container.frame.width)")
  }

  @Test
  func 设置行MacSettingsRow优先保障右侧双按钮完整宽敞展示() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 120),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    final class WidthBox {
      var trailingWidth: CGFloat = 0
    }
    let widthBox = WidthBox()

    let row = MacSettingsRow(
      id: "sync.localBackup",
      title: "原生 JSON 快照备份与恢复",
      description: "使用系统保存/打开面板导出本地文件，或从本地 JSON / Base64 备份恢复"
    ) {
      HStack(spacing: 8) {
        Button {
        } label: {
          Label("导出备份", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.secondary(.small))

        Button {
        } label: {
          Label("从文件恢复", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.secondary(.small))
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: { _, width in
        widthBox.trailingWidth = width
      }
    }
    .frame(width: 640)

    let hostingView = NSHostingView(rootView: row)
    hostingView.frame = NSRect(x: 0, y: 0, width: 640, height: 120)
    window.contentView = hostingView
    window.orderBack(nil)

    Self.pumpLayout(window: window, hostingView: hostingView)

    // 两个完整文字按钮（「导出备份」+「从文件恢复」+ 图标 + 8pt 间距）宽度应明显大于 170pt（绝不被挤压成 90pt 省略号）
    #expect(
      widthBox.trailingWidth >= 170,
      "右侧双按钮被异常挤压截断，实测宽度 \(widthBox.trailingWidth)"
    )
  }

  // MARK: - 辅助夹具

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

  private static func pumpLayout(window: NSWindow, hostingView: NSView) {
    for _ in 0..<6 {
      hostingView.layoutSubtreeIfNeeded()
      window.contentView?.layoutSubtreeIfNeeded()
      hostingView.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
  }

  private static func makeSampleSubscriptions(count: Int) -> [Subscription] {
    let tagPool: [[String]?] = [
      ["主力", "香港"],
      ["备用", "日本"],
      ["香港", "低倍率"],
      ["日本"],
      nil,
    ]
    return (0..<count).map { index in
      let isLocal = index.isMultiple(of: 6)
      return Subscription(
        name: "sub-\(index)",
        content: isLocal ? "vmess://demo-\(index)" : nil,
        displayName: "机场节点订阅 \(index + 1)",
        remark: index.isMultiple(of: 3) ? "主力节点分组 \(index)" : nil,
        url: isLocal ? nil : "https://example.com/sub/\(index)",
        source: isLocal ? .local : .remote,
        tag: tagPool[index % tagPool.count],
        process: []
      )
    }
  }

  private static func makeSampleCollections(count: Int) -> [Collection] {
    let tagPool: [[String]?] = [
      ["主力"],
      ["备用", "香港"],
      nil,
    ]
    return (0..<count).map { index in
      Collection(
        name: "col-\(index)",
        displayName: "组合订阅方案 \(index + 1)",
        remark: "聚合节点组 \(index)",
        process: [],
        subscriptions: ["sub-\(index)", "sub-\(index + 1)"],
        tag: tagPool[index % tagPool.count]
      )
    }
  }
}

private struct ResizeHarnessView: View {
  let subscriptions: [Subscription]
  let flowStates: ObservedByKey<String, FlowState>
  let minSize: NSSize
  let onSheetWidthChanged: (CGFloat) -> Void

  var body: some View {
    HStack(spacing: 0) {
      Color.clear
        .frame(width: SubStoreMetrics.Shell.sidebarWidth)
        .frame(maxHeight: .infinity)

      ScrollView {
        SubStoreAdaptiveCardGrid {
          ForEach(subscriptions) { sub in
            SubscriptionRowView(
              subscription: sub,
              flowStates: flowStates,
              isPreviewing: false,
              showsQuotaRing: true
            )
            .equatable()
          }
        }
        .padding(.vertical, 8)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
      }
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: CGFloat.self) { proxy in
        proxy.size.width
      } action: { _, newWidth in
        if newWidth > 0 {
          onSheetWidthChanged(newWidth)
        }
      }
      .padding(.top, SubStoreMetrics.Shell.sheetGap)
      .padding(.trailing, SubStoreMetrics.Shell.sheetGap)
      .padding(.bottom, SubStoreMetrics.Shell.sheetGap)
    }
    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    .background(MacWindowMinSizeEnforcer(minSize: minSize, configuresTransparentTitleBar: true))
  }
}

private actor BenchmarkSubscriptionsAPIClient: APIClient {
  private let subscriptions: [Subscription]
  private let collections: [Collection]

  init(subscriptions: [Subscription], collections: [Collection]) {
    self.subscriptions = subscriptions
    self.collections = collections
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
      let data = try encoder.encode(BenchmarkEnvelope(status: "success", data: subscriptions))
      return try endpoint.decode(data, response)
    case (.get, ["api", "collections"]):
      let data = try encoder.encode(BenchmarkEnvelope(status: "success", data: collections))
      return try endpoint.decode(data, response)
    default:
      return try endpoint.decode(
        Data(#"{"status":"failed","error":{"code":"NO_FLOW_INFO","message":"no flow"}}"#.utf8),
        response
      )
    }
  }
}

private struct BenchmarkEnvelope<T: Encodable>: Encodable {
  let status: String
  let data: T
}
