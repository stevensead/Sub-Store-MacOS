import AppKit
import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct MacUIUnificationWave3Tests {
  // MARK: - 1. 设置搜索过滤纯函数测试

  @Test
  func 设置搜索空关键词返回全部七个分类与全部设置项() {
    let emptyResult = MacSettingsSearchCatalog.search("")
    #expect(emptyResult.isSearching == false)
    #expect(emptyResult.normalizedQuery.isEmpty)
    #expect(emptyResult.matchedItems.count == MacSettingsSearchCatalog.allItems.count)
    #expect(emptyResult.matchingSections == Set(MacSettingsSection.allCases))
    #expect(emptyResult.matchingSections.count == 7)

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
}
