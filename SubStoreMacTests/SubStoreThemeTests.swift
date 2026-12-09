import AppKit
import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@Suite(.serialized)
struct SubStoreThemeTests {
  @Test
  func 主题配色与四档材质和iOS同源12款图标完整对齐() {
    #expect(SubStoreThemePalette.allCases.count == 15)
    #expect(SubStoreThemePalette.named.count == 14)
    #expect(SubStoreThemePalette.allCases.first == .system)

    #expect(SubStoreBackdropMode.allCases == [.standard, .immersive, .flowing])
    #expect(SubStoreCardMaterial.allCases == [.solid, .gradient, .acrylic, .liquidGlass])
    #expect(SubStoreAppIcon.allCases.count == 12)
    #expect(SubStoreAppIcon.original.previewAssetName == "BrandAppIcon")
    #expect(SubStoreAppIcon.neon.previewAssetName == "icon_preview_neon")
  }

  @Test
  func 丝绸网格顶点固定16点且流光配色浅深各16色() {
    let points = SubStoreMeshBackdrop.meshPoints(time: 3.5)
    #expect(points.count == 16)
    #expect(points[0] == SIMD2<Float>(0, 0))
    #expect(points[3] == SIMD2<Float>(1, 0))
    #expect(points[12] == SIMD2<Float>(0, 1))
    #expect(points[15] == SIMD2<Float>(1, 1))

    let lightColors = SubStoreMeshBackdrop.meshColors(
      primary: NSColor(hex: 0x0D9488),
      secondary: NSColor(hex: 0x38BDF8),
      dark: false
    )
    let darkColors = SubStoreMeshBackdrop.meshColors(
      primary: NSColor(hex: 0x0D9488),
      secondary: NSColor(hex: 0x38BDF8),
      dark: true
    )
    #expect(lightColors.count == 16)
    #expect(darkColors.count == 16)
  }

  @Test
  func 封面流循环偏移与缩放透视符合预期() {
    #expect(MacCoverflowLayout.circularOffset(index: 0, focus: 0, count: 12) == 0)
    #expect(MacCoverflowLayout.circularOffset(index: 11, focus: 0, count: 12) == -1)
    #expect(MacCoverflowLayout.circularOffset(index: 0, focus: 11, count: 12) == 1)

    let center = MacCoverflowLayout(offset: 0, width: 580)
    let adjacent = MacCoverflowLayout(offset: 1, width: 580)
    let far = MacCoverflowLayout(offset: 3, width: 580)
    #expect(center.scale == 1)
    #expect(center.angle == 0)
    #expect(adjacent.angle < 0)
    #expect(adjacent.scale < 1)
    #expect(far.opacity == 0)
  }

  @Test
  @MainActor
  func 默认偏好保持当前外观与图标且支持切换持久化与重置() {
    let suite = "org.substore.SubStoreMac.themeTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
      Issue.record("无法创建临时 UserDefaults")
      return
    }
    defer { defaults.removePersistentDomain(forName: suite) }

    let prefs = AppPreferences(defaults: defaults)
    #expect(prefs.themePalette == .system)
    #expect(prefs.backdropMode == .standard)
    #expect(prefs.cardMaterial == .liquidGlass)
    #expect(prefs.flowSpeed == 1.0)
    #expect(prefs.selectedAppIcon == .original)
    #expect(prefs.dockIconFollowsTheme == false)
    #expect(prefs.brandFollowsIcon == true)

    // 选择彩色双色时严格保持当前画布背景与卡片材质不变
    prefs.selectThemePalette(.lake)
    #expect(prefs.themePalette == .lake)
    #expect(prefs.backdropMode == .standard)
    #expect(prefs.cardMaterial == .liquidGlass)

    // 手动切换画布背景、四档材质、流速与图标
    prefs.backdropMode = .flowing
    prefs.cardMaterial = .acrylic
    prefs.flowSpeed = 5.0  // 越界自动裁剪至 2.0
    #expect(prefs.flowSpeed == 2.0)
    prefs.selectedAppIcon = .blueprint
    prefs.dockIconFollowsTheme = true

    // 重载持久化验证
    let reloaded = AppPreferences(defaults: defaults)
    #expect(reloaded.themePalette == .lake)
    #expect(reloaded.backdropMode == .flowing)
    #expect(reloaded.cardMaterial == .acrylic)
    #expect(reloaded.flowSpeed == 2.0)
    #expect(reloaded.selectedAppIcon == .blueprint)
    #expect(reloaded.dockIconFollowsTheme == true)

    // 选回默认外观同样保持上一次选择的画布背景与卡片材质不变
    reloaded.selectThemePalette(.system)
    #expect(reloaded.themePalette == .system)
    #expect(reloaded.backdropMode == .flowing)
    #expect(reloaded.cardMaterial == .acrylic)

    // 恢复默认偏好
    reloaded.resetInterfacePreferences()
    #expect(reloaded.themePalette == .system)
    #expect(reloaded.backdropMode == .standard)
    #expect(reloaded.cardMaterial == .liquidGlass)
    #expect(reloaded.flowSpeed == 1.0)
    #expect(reloaded.selectedAppIcon == .original)
    #expect(reloaded.dockIconFollowsTheme == false)
  }

  @Test
  func 设置搜索目录覆盖新增主题流光材质与图标项() {
    let paletteHit = MacSettingsSearchCatalog.search("克莱因蓝")
    #expect(paletteHit.matchesItem("appearance.themePalette"))

    let materialHit = MacSettingsSearchCatalog.search("液态玻璃")
    #expect(materialHit.matchesItem("appearance.cardMaterial"))

    let backdropHit = MacSettingsSearchCatalog.search("流光")
    #expect(backdropHit.matchesItem("appearance.backdropMode"))

    let iconHit = MacSettingsSearchCatalog.search("封面流")
    #expect(iconHit.matchesItem("appearance.appIcon"))

    let dockHit = MacSettingsSearchCatalog.search("程序坞")
    #expect(dockHit.matchesItem("appearance.dockIconFollowsTheme"))

    // 侧边栏呼吸微动画已移除，设置搜索目录中不应再保留该废弃项
    #expect(
      !MacSettingsSearchCatalog.allItems.contains(where: { $0.id == "appearance.brandAnimations" })
    )
  }

  @Test
  func 窗口可见性与流光背景及更新胶囊仅在Key且未被遮挡时动画() {
    // 1. 窗口可见性策略：遮挡、最小化、应用隐藏或未挂载窗口一律不可见
    #expect(
      MacWindowVisibilityPolicy.isVisible(
        hasWindow: true,
        occlusionState: [.visible],
        isMiniaturized: false,
        isAppHidden: false
      )
    )
    #expect(
      !MacWindowVisibilityPolicy.isVisible(
        hasWindow: false,
        occlusionState: [.visible],
        isMiniaturized: false,
        isAppHidden: false
      )
    )
    #expect(
      !MacWindowVisibilityPolicy.isVisible(
        hasWindow: true,
        occlusionState: [],
        isMiniaturized: false,
        isAppHidden: false
      )
    )
    #expect(
      !MacWindowVisibilityPolicy.isVisible(
        hasWindow: true,
        occlusionState: [.visible],
        isMiniaturized: true,
        isAppHidden: false
      )
    )
    #expect(
      !MacWindowVisibilityPolicy.isVisible(
        hasWindow: true,
        occlusionState: [.visible],
        isMiniaturized: false,
        isAppHidden: true
      )
    )

    // 2. 流光背景帧率上限 30fps 且严格要求 key + 可见 + 非减弱动态 + 非低电量
    #expect(abs(SubStoreMeshBackdrop.frameInterval - (1.0 / 30.0)) < 0.0001)
    #expect(
      SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .active,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .inactive,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .key,
        isWindowVisible: false,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: true,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: nil,
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: true
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: false,
        fixedTime: nil,
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SubStoreMeshBackdrop.shouldAnimate(
        flowing: true,
        fixedTime: 7.0,
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )

    // 3. 侧栏更新胶囊低频暂停策略与不透明度范围
    #expect(
      SidebarUpdatePillPolicy.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SidebarUpdatePillPolicy.shouldAnimate(
        controlActiveState: .inactive,
        isWindowVisible: true,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(
      !SidebarUpdatePillPolicy.shouldAnimate(
        controlActiveState: .key,
        isWindowVisible: false,
        reduceMotion: false,
        isLowPowerMode: false
      )
    )
    #expect(SidebarUpdatePillPolicy.dotOpacity(for: Date(), animating: false) == 1.0)
    let sampleOpacity = SidebarUpdatePillPolicy.dotOpacity(
      for: Date(timeIntervalSinceReferenceDate: 1.4),
      animating: true
    )
    #expect(sampleOpacity >= 0.39 && sampleOpacity <= 1.01)
  }

  @Test
  @MainActor
  func 侧边栏品牌铭牌静态图标挂载渲染正常() throws {
    let suite = "org.substore.SubStoreMac.brandStaticTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = AppPreferences(defaults: defaults)

    let size = NSSize(width: 240, height: 64)
    let hosting = NSHostingView(
      rootView: SubStoreBrandNameplate(version: "1.0.0")
        .environment(prefs)
        .frame(width: size.width, height: size.height)
    )
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()
    let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    let cgImage = try #require(bitmap.cgImage)
    #expect(cgImage.width > 0 && cgImage.height > 0)
  }
}
