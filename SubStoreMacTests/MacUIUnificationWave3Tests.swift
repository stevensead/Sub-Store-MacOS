import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct MacUIUnificationWave3Tests {
  // MARK: - 1. 设置搜索过滤纯函数测试

  @Test
  func 设置搜索空关键词返回全部八个分类与全部设置项() {
    let emptyResult = MacSettingsSearchCatalog.search("")
    #expect(emptyResult.isSearching == false)
    #expect(emptyResult.normalizedQuery.isEmpty)
    #expect(emptyResult.matchedItems.count == MacSettingsSearchCatalog.allItems.count)
    #expect(emptyResult.matchingSections == Set(MacSettingsSection.allCases))
    #expect(emptyResult.matchingSections.count == 8)

    let whitespaceResult = MacSettingsSearchCatalog.search("   \n\t ")
    #expect(whitespaceResult.isSearching == false)
    #expect(whitespaceResult.matchedItems.count == MacSettingsSearchCatalog.allItems.count)
    #expect(whitespaceResult.matchingSections == Set(MacSettingsSection.allCases))
  }

  @Test
  func 设置搜索对核心中文关键词精准匹配分类与设置项() {
    let languageResult = MacSettingsSearchCatalog.search("语言")
    #expect(languageResult.isSearching == true)
    #expect(languageResult.matchingSections.contains(.general))
    #expect(languageResult.matchesItem("general.language"))

    let darkResult = MacSettingsSearchCatalog.search("深色")
    #expect(darkResult.matchingSections.contains(.appearance))
    #expect(darkResult.matchesItem("appearance.theme"))

    let proxyResult = MacSettingsSearchCatalog.search("代理")
    #expect(proxyResult.matchingSections.contains(.requestNetwork))
    #expect(proxyResult.matchesItem("request.proxy"))

    let gistResult = MacSettingsSearchCatalog.search("Gist")
    #expect(gistResult.matchingSections.contains(.syncBackup))
    #expect(gistResult.matchesItem("sync.gistActions"))
    #expect(gistResult.matchesItem("sync.credentials"))

    let cacheResult = MacSettingsSearchCatalog.search("缓存")
    #expect(cacheResult.matchingSections.contains(.cacheLogs))
    #expect(cacheResult.matchesItem("cache.ttl"))
    #expect(cacheResult.matchesItem("cache.maintenance"))

    let backendResult = MacSettingsSearchCatalog.search("后端")
    #expect(backendResult.matchingSections.contains(.backends))
    #expect(backendResult.matchesItem("backends.list"))

    let versionResult = MacSettingsSearchCatalog.search("版本")
    #expect(versionResult.matchingSections.contains(.about))
    #expect(versionResult.matchesItem("about.version"))
  }

  @Test
  func 设置搜索支持英文大小写不敏感多词组合与无命中场景() {
    let magicPath = MacSettingsSearchCatalog.search("MAGIC PATH")
    #expect(magicPath.matchingSections.contains(.backends))
    #expect(magicPath.matchesItem("backends.add"))

    let multiWord = MacSettingsSearchCatalog.search("导出 yaml")
    #expect(multiWord.matchingSections == [.general])
    #expect(multiWord.matchedItemIDs == ["general.exportPrettyYaml"])

    let cacheTTL = MacSettingsSearchCatalog.search("cache ttl")
    #expect(cacheTTL.matchingSections == [.cacheLogs])
    #expect(cacheTTL.matchesItem("cache.ttl"))

    let license = MacSettingsSearchCatalog.search("GPL")
    #expect(license.matchingSections == [.about])
    #expect(license.matchesItem("about.compliance"))

    let none = MacSettingsSearchCatalog.search("不存在的设置项XYZ123")
    #expect(none.isSearching == true)
    #expect(none.matchedItems.isEmpty)
    #expect(none.matchingSections.isEmpty)
    #expect(none.matchCount(for: .general) == 0)
  }

  // MARK: - 2. 窗口最小尺寸、固定侧栏宽度与主浮卡防裁剪布局契约测试

  @Test
  func 主窗口壳与双栏设置弹窗布局常量严格符合规格书() {
    #expect(SubStoreMetrics.Shell.minWindowWidth == 960)
    #expect(SubStoreMetrics.Shell.minWindowHeight == 640)
    #expect(SubStoreMetrics.Shell.sidebarWidth == 228)
    #expect(SubStoreMetrics.Shell.sheetGap == 8)
    #expect(SubStoreMetrics.Shell.sheetCornerRadius == 12)
    #expect(SubStoreMetrics.Shell.sidebarTopSafeHeight == 38)
    #expect(SubStoreMetrics.Shell.sidebarItemHeight == 30)

    #expect(SubStoreMetrics.Shell.settingsNavWidth == 232)
    #expect(SubStoreMetrics.Shell.settingsDialogCornerRadius == 16)
    #expect(SubStoreMetrics.Shell.settingsBodyMaxWidth == 640)
    #expect(SubStoreMetrics.Shell.settingsMinWindowWidth == 840)
    #expect(SubStoreMetrics.Shell.settingsMinWindowHeight == 600)

    // 960pt 最小窗宽下：主浮卡宽度 = 960 - 228 - 8 = 724pt
    #expect(SubStoreMetrics.Shell.minMainSheetWidth == 724)
    #expect(
      SubStoreMetrics.Shell.mainSheetWidth(forWindowWidth: 960, sidebarCollapsed: false) == 724
    )
    // 侧栏折叠后左侧补齐 8pt：主浮卡宽度 = 960 - 16 = 944pt
    #expect(
      SubStoreMetrics.Shell.mainSheetWidth(forWindowWidth: 960, sidebarCollapsed: true) == 944
    )

    // 设置模态弹窗在最小窗宽与大窗宽下的自适应尺寸契约
    let minModalSize = SubStoreMetrics.Shell.settingsModalSize(
      forWindowSize: CGSize(width: 960, height: 640)
    )
    #expect(minModalSize.width == 904)
    #expect(minModalSize.height == 568)

    let largeModalSize = SubStoreMetrics.Shell.settingsModalSize(
      forWindowSize: CGSize(width: 1440, height: 900)
    )
    #expect(largeModalSize.width == 960)
    #expect(largeModalSize.height == 700)
  }

  @Test
  func 最小窗宽724pt主浮卡及各窗口宽度下自适应网格严格不溢出裁剪() {
    let minSheetWidth = SubStoreMetrics.Shell.mainSheetWidth(
      forWindowWidth: SubStoreMetrics.Shell.minWindowWidth,
      sidebarCollapsed: false
    )
    #expect(minSheetWidth == 724)

    let minLayout = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: minSheetWidth)
    #expect(minLayout.contentWidth == 692)
    #expect(minLayout.columnCount == 2)
    #expect(minLayout.resolvedCardWidth == 341)
    #expect(minLayout.minimumTotalGridWidth <= minLayout.contentWidth)

    // 验证从最小窗宽到超宽屏（展开/折叠侧栏）网格最小总宽始终 <= 内容可用宽度
    let testWindowWidths: [CGFloat] = [960, 1024, 1180, 1280, 1440, 1728, 2200]
    for windowWidth in testWindowWidths {
      for collapsed in [false, true] {
        let sheetWidth = SubStoreMetrics.Shell.mainSheetWidth(
          forWindowWidth: windowWidth,
          sidebarCollapsed: collapsed
        )
        let grid = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: sheetWidth)
        #expect(grid.columnCount >= 1)
        #expect(grid.minimumTotalGridWidth <= grid.contentWidth + 0.001)
        let actualTotal =
          CGFloat(grid.columnCount) * grid.resolvedCardWidth
          + CGFloat(max(0, grid.columnCount - 1)) * SubStoreAdaptiveCardGridLayout.columnSpacing
        #expect(actualTotal <= grid.contentWidth + 0.001)
      }
    }
  }

  @Test
  func windowMinSizeEnforcer对真实NSWindow硬锁960x640最小尺寸与透明标题栏融合() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let expectedMinSize = NSSize(
      width: SubStoreMetrics.Shell.minWindowWidth,
      height: SubStoreMetrics.Shell.minWindowHeight
    )

    MacWindowMinSizeEnforcer.apply(
      to: window,
      minSize: expectedMinSize,
      configuresTransparentTitleBar: true
    )

    #expect(window.minSize == expectedMinSize)
    #expect(window.contentMinSize == expectedMinSize)
    #expect(window.frame.width >= expectedMinSize.width)
    #expect(window.frame.height >= expectedMinSize.height)
    #expect(window.titleVisibility == .hidden)
    #expect(window.titlebarAppearsTransparent == true)
    #expect(window.styleMask.contains(.fullSizeContentView))
  }

  // MARK: - 3. 设置分组行唯一身份与防重复渲染回归测试

  @Test
  func subview唯一键对重复ID严格去重且条件行插删不漂移兄弟键() {
    let normalWithoutConditional = SubStoreSubviewIdentity.uniqueKeys(for: ["a", "b", "c"])
    let normalWithConditional = SubStoreSubviewIdentity.uniqueKeys(for: ["a", "b", "cond", "c"])
    #expect(normalWithoutConditional.map(\.occurrence) == [0, 0, 0])
    #expect(normalWithConditional[0] == normalWithoutConditional[0])
    #expect(normalWithConditional[1] == normalWithoutConditional[1])
    #expect(normalWithConditional[3] == normalWithoutConditional[2])

    let collided = SubStoreSubviewIdentity.uniqueKeys(for: ["first", "dup", "dup", "dup"])
    #expect(Set(collided).count == 4)
    #expect(collided.map(\.occurrence) == [0, 0, 1, 2])
  }

  @Test
  func macSettingsGroup渲染多行未传id的MacSettingsRow不发生ID碰撞或重复() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    final class ProbeBox {
      var renderedRowTags: [String] = []
      var rowMinY: [String: CGFloat] = [:]
      var subviewIDCount = 0
      var uniqueSubviewIDCount = 0
    }
    let probe = ProbeBox()

    @ViewBuilder
    func sampleRows(showConditional: Bool) -> some View {
      MacSettingsRow(id: "sync.credentials", title: "同步平台") {
        Text(verbatim: "GitHub Gist")
          .onAppear { probe.renderedRowTags.append("sync.credentials") }
          .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
          } action: { _, y in
            probe.rowMinY["sync.credentials"] = y
          }
      }
      MacSettingsRow(title: "GitHub / GitLab 用户名") {
        Text(verbatim: "user-field")
          .onAppear { probe.renderedRowTags.append("row-2-user") }
          .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
          } action: { _, y in
            probe.rowMinY["row-2-user"] = y
          }
      }
      MacSettingsRow(title: "Gist / Snippet Token") {
        Text(verbatim: "token-field")
          .onAppear { probe.renderedRowTags.append("row-3-token") }
          .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
          } action: { _, y in
            probe.rowMinY["row-3-token"] = y
          }
      }
      MacSettingsRow(title: "上传编码方式") {
        Text(verbatim: "encode-field")
          .onAppear { probe.renderedRowTags.append("row-4-encode") }
          .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
          } action: { _, y in
            probe.rowMinY["row-4-encode"] = y
          }
      }
      if showConditional {
        MacSettingsRow(title: "age 解密私钥") {
          Text(verbatim: "age-field")
            .onAppear { probe.renderedRowTags.append("row-5-age") }
            .onGeometryChange(for: CGFloat.self) {
              $0.frame(in: .global).minY
            } action: { _, y in
              probe.rowMinY["row-5-age"] = y
            }
        }
      }
    }

    let root = VStack(spacing: 0) {
      // 直接采集 Group(subviews:) 分配给各行的 Subview.ID，确认无 nil ID 碰撞
      Group(subviews: sampleRows(showConditional: true)) { subviews in
        Color.clear
          .frame(height: 1)
          .onAppear {
            probe.subviewIDCount = subviews.count
            probe.uniqueSubviewIDCount = Set(subviews.map(\.id)).count
          }
      }

      // 真实挂载 MacSettingsGroup，验证所有有 id 与无 id 行全部独立渲染且无重复
      MacSettingsGroup("同步账号与凭据") {
        sampleRows(showConditional: true)
      }
    }
    .frame(width: 640)

    let hostingView = NSHostingView(rootView: root)
    hostingView.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
    window.contentView = hostingView
    window.orderBack(nil)

    for _ in 0..<5 {
      hostingView.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }

    #expect(probe.subviewIDCount == 5)
    #expect(
      probe.uniqueSubviewIDCount == 5,
      "未传 id 的多行 MacSettingsRow 发生了 Subview.ID 碰撞：唯一 ID 数仅 \(probe.uniqueSubviewIDCount)"
    )

    let expectedTags = [
      "sync.credentials",
      "row-2-user",
      "row-3-token",
      "row-4-encode",
      "row-5-age",
    ]
    #expect(
      probe.renderedRowTags.count == expectedTags.count
        && Set(probe.renderedRowTags) == Set(expectedTags),
      "MacSettingsGroup 存在重复渲染或缺失行，实测 \(probe.renderedRowTags)"
    )
    let orderedByVisualTop = expectedTags.sorted {
      (probe.rowMinY[$0] ?? .greatestFiniteMagnitude)
        < (probe.rowMinY[$1] ?? .greatestFiniteMagnitude)
    }
    #expect(
      orderedByVisualTop == expectedTags,
      "MacSettingsGroup 视觉垂直排列顺序异常，实测 \(orderedByVisualTop)，坐标 \(probe.rowMinY)"
    )
  }

  @Test
  func macSettingsRow有id时保留显式标识供搜索滚动定位() {
    let identifiedRow = MacSettingsRow(id: "general.language", title: "应用语言") {
      Text(verbatim: "简体中文")
    }
    let anonymousRow = MacSettingsRow(title: "匿名行") {
      Text(verbatim: "值")
    }

    #expect(identifiedRow.itemID == "general.language")
    #expect(anonymousRow.itemID == nil)
  }

  @Test
  func 双语有效Locale按所选语言解析词条并严格区分中英文() throws {
    let suiteName = "MacUIUnificationWave3Tests.Locale.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let keys = ["设置", "关闭", "取消", "简洁模式", "右滑呼出操作"]

    // 1. 英文偏好：有效 Locale 为 en，词条全部解析为纯英文（零汉字残留）
    defaults.set(AppPreferences.Language.english.rawValue, forKey: "app.language")
    let enPreferences = AppPreferences(defaults: defaults, syncsGlobalLocalization: false)
    let enLocale = enPreferences.effectiveLocale
    #expect(enLocale.identifier == "en")

    for key in keys {
      let resource = LocalizedStringResource(
        String.LocalizationValue(key),
        locale: enLocale,
        bundle: .main
      )
      let resolved = String(localized: resource)
      let expected = L10n.tr(key, languageCode: "en")
      #expect(resolved == expected, "词条「\(key)」在英文 Locale 下解析为「\(resolved)」，预期「\(expected)」")
      #expect(
        resolved.range(of: "\\p{Han}", options: .regularExpression) == nil,
        "词条「\(key)」在英文 Locale 下残留中文：「\(resolved)」"
      )
    }

    // 2. 简体中文偏好：有效 Locale 为 zh-Hans，词条全部解析为纯净简体中文
    enPreferences.language = .simplifiedChinese
    let zhLocale = enPreferences.effectiveLocale
    #expect(zhLocale.identifier == "zh-Hans")

    for key in keys {
      let resource = LocalizedStringResource(
        String.LocalizationValue(key),
        locale: zhLocale,
        bundle: .main
      )
      let resolved = String(localized: resource)
      #expect(resolved == key, "词条「\(key)」在简体中文 Locale 下错误解析为「\(resolved)」")
    }
  }

  @Test
  func 双语环境下渲染设置弹窗与Web端同步偏好视图均收到对应Locale() throws {
    let suiteName = "MacUIUnificationWave3Tests.BilingualHost.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let preferences = AppPreferences(defaults: defaults, syncsGlobalLocalization: false)
    let appState = AppState(
      profileStore: BackendProfileStore(
        defaults: defaults,
        secureStore: InMemoryTestSecureStore()
      )
    )
    let coordinator = NavigationCoordinator()
    let notifications = AppNotificationCenter()
    let syncBus = ResourceSyncBus()
    let tabStores = AppTabStores()
    let updateService = AppUpdateService(defaults: defaults)
    let settingsStore = SettingsStore()

    let checkedKeys = ["设置", "关闭", "取消", "简洁模式", "右滑呼出操作"]

    // 1. 英文偏好（即使外层注入 zh-Hans Locale，内部也按 AppPreferences.english 收到 en Locale 并输出纯英文）
    preferences.language = .english
    AppLocalization.withLanguage("en") {
      let effectiveLocale = preferences.effectiveLocale
      #expect(effectiveLocale.identifier == "en")

      let settingsWindowRoot = MacSettingsWindowView()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
        .environment(tabStores)
        .environment(updateService)
        .environment(\.locale, Locale(identifier: "zh-Hans"))
        .frame(width: 920, height: 660)

      #expect(
        Self.rendersNonEmptyBitmap(
          rootView: settingsWindowRoot, size: CGSize(width: 920, height: 660)
        )
      )

      let webPrefsRoot = WebPreferencesSettingsView(
        store: settingsStore,
        draft: .constant(SettingsDraft())
      )
      .environment(preferences)
      .environment(\.locale, Locale(identifier: "zh-Hans"))
      .frame(width: 620, height: 620)

      #expect(
        Self.rendersNonEmptyBitmap(rootView: webPrefsRoot, size: CGSize(width: 620, height: 620))
      )

      for key in checkedKeys {
        let resource = LocalizedStringResource(
          String.LocalizationValue(key),
          locale: effectiveLocale,
          bundle: .main
        )
        let localized = String(localized: resource)
        let runtimeText = L10n.tr(key)
        #expect(localized == runtimeText)
        #expect(localized.range(of: "\\p{Han}", options: .regularExpression) == nil)
      }
    }

    // 2. 简体中文偏好（即使外层注入 en Locale，内部也按 AppPreferences.simplifiedChinese 收到 zh-Hans Locale 并输出纯中文）
    preferences.language = .simplifiedChinese
    AppLocalization.withLanguage("zh-Hans") {
      let effectiveLocale = preferences.effectiveLocale
      #expect(effectiveLocale.identifier == "zh-Hans")

      let settingsWindowRoot = MacSettingsWindowView()
        .environment(appState)
        .environment(preferences)
        .environment(coordinator)
        .environment(notifications)
        .environment(syncBus)
        .environment(tabStores)
        .environment(updateService)
        .environment(\.locale, Locale(identifier: "en"))
        .frame(width: 920, height: 660)

      #expect(
        Self.rendersNonEmptyBitmap(
          rootView: settingsWindowRoot, size: CGSize(width: 920, height: 660)
        )
      )

      let webPrefsRoot = WebPreferencesSettingsView(
        store: settingsStore,
        draft: .constant(SettingsDraft())
      )
      .environment(preferences)
      .environment(\.locale, Locale(identifier: "en"))
      .frame(width: 620, height: 620)

      #expect(
        Self.rendersNonEmptyBitmap(rootView: webPrefsRoot, size: CGSize(width: 620, height: 620))
      )

      for expectedChinese in checkedKeys {
        let resource = LocalizedStringResource(
          String.LocalizationValue(expectedChinese),
          locale: effectiveLocale,
          bundle: .main
        )
        #expect(String(localized: resource) == expectedChinese)
        #expect(L10n.tr(expectedChinese) == expectedChinese)
      }
    }
  }

  private static func rendersNonEmptyBitmap<V: View>(rootView: V, size: CGSize) -> Bool {
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.appearance = NSAppearance(named: .aqua)
    window.backgroundColor = .white
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let hostingView = NSHostingView(rootView: rootView)
    hostingView.frame = NSRect(origin: .zero, size: size)
    window.contentView = hostingView
    window.orderBack(nil)

    for _ in 0..<5 {
      hostingView.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }

    guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
      return false
    }
    hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
    return rep.pixelsWide > 0 && rep.pixelsHigh > 0
  }
}

private final class InMemoryTestSecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [String: Data] = [:]

  func set(_ data: Data, for key: String) throws {
    lock.withLock { storage[key] = data }
  }

  func data(for key: String) throws -> Data? {
    lock.withLock { storage[key] }
  }

  func removeValue(for key: String) throws {
    lock.withLock { _ = storage.removeValue(forKey: key) }
  }
}
