import AppKit
import Foundation
import SwiftUI
import Testing
import Vision

@testable import SubStoreMac

@Suite(.serialized)
struct SubStoreMacTests {
  private static let cjkRegex = try! NSRegularExpression(pattern: #"[\u4E00-\u9FFF]"#)

  private static func containsCJK(_ text: String, excluding allowedSubstrings: [String] = [])
    -> Bool
  {
    var cleaned = text
    for token in allowedSubstrings {
      cleaned = cleaned.replacingOccurrences(of: token, with: "")
    }
    let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
    return cjkRegex.firstMatch(in: cleaned, range: range) != nil
  }

  @Test
  func 工程基线可以运行测试() {
    #expect(true)
  }

  @Test @MainActor
  func 远端列表外观会同步到本机交互偏好() throws {
    let suiteName = "SubStoreMacTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let preferences = AppPreferences(defaults: defaults)
    var draft = SettingsDraft()
    draft.listPageViewMode = .dualColumn
    draft.showFloatingRefreshButton = false
    draft.showFloatingAddButton = false
    draft.subProgressStyle = .background
    draft.hidePublicLinkActionButton = true

    preferences.applyRemoteAppearance(draft)

    #expect(preferences.subscriptionListViewMode == .dualColumn)
    #expect(!preferences.showFloatingRefreshButton)
    #expect(!preferences.showFloatingAddButton)
    #expect(preferences.subscriptionProgressStyle == .background)
    #expect(preferences.hideSubscriptionHomepageButton)
  }

  @Test @MainActor
  func 应用语言默认跟随系统且旧俄语值安全回落并支持自由即时切换() throws {
    let suiteName = "SubStoreMacTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    let originalGlobalCode = AppLocalization.currentLanguageCode
    defer {
      defaults.removePersistentDomain(forName: suiteName)
      AppLocalization.setLanguageCode(originalGlobalCode)
    }

    // 1. 仅保留 3 个语言选项（彻底移除俄语）
    #expect(AppPreferences.Language.allCases == [.system, .simplifiedChinese, .english])

    // 2. 首次初始化默认 .system
    let preferences = AppPreferences(defaults: defaults, syncsGlobalLocalization: true)
    #expect(preferences.language == .system)
    #expect(preferences.language.localeIdentifier == nil)

    // 3. 历史 UserDefaults 曾保存 "russian" 或非法值时，反序列化安全回落为 .system
    for legacyValue in ["russian", "ru", "unsupported-language"] {
      defaults.set(legacyValue, forKey: "app.language")
      let reloaded = AppPreferences(defaults: defaults)
      #expect(reloaded.language == .system)
      #expect(
        AppLocalization.resolveStoredOrSystemLanguageCode(
          defaults: defaults,
          preferredLanguages: ["en-US"]
        ) == "en"
      )
      #expect(
        AppLocalization.resolveStoredOrSystemLanguageCode(
          defaults: defaults,
          preferredLanguages: ["zh-Hans-CN"]
        ) == "zh-Hans"
      )
    }

    // 4. .system 在不同系统首选语言下的解析规则
    #expect(
      AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: ["zh-Hans-CN"])
        == "zh-Hans"
    )
    #expect(
      AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: ["zh-Hant-TW"])
        == "zh-Hans"
    )
    #expect(
      AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: ["zh-HK", "en-US"])
        == "zh-Hans"
    )
    #expect(
      AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: ["en-US", "zh-Hans"])
        == "en"
    )
    #expect(
      AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: ["ja-JP"]) == "en"
    )
    #expect(AppPreferences.Language.system.resolvedLanguageCode(preferredLanguages: []) == "en")

    // 5. 运行期即时切换 simplifiedChinese <-> english，无需重启，立即更新 AppLocalization 与 L10n.tr
    preferences.language = .english
    #expect(preferences.effectiveLanguageCode == "en")
    #expect(preferences.effectiveLocale.identifier == "en")
    #expect(AppLocalization.currentLanguageCode == "en")
    #expect(AppLocalization.nodeInfoLanguageQueryValue == "en")
    #expect(L10n.tr("跟随系统") == "Follow System")
    #expect(AppPreferences.Language.system.title == "Follow System")
    #expect(AppPreferences.Language.simplifiedChinese.title == "简体中文")
    #expect(AppPreferences.Language.english.title == "English")

    preferences.language = .simplifiedChinese
    #expect(preferences.effectiveLanguageCode == "zh-Hans")
    #expect(preferences.effectiveLocale.identifier == "zh-Hans")
    #expect(AppLocalization.currentLanguageCode == "zh-Hans")
    #expect(AppLocalization.nodeInfoLanguageQueryValue == "zh-CN")
    #expect(L10n.tr("跟随系统") == "跟随系统")
    #expect(AppPreferences.Language.system.title == "跟随系统")

    // 6. 重置偏好恢复为 .system
    preferences.resetInterfacePreferences()
    #expect(preferences.language == .system)
    #expect(AppPreferences(defaults: defaults).language == .system)
  }

  @Test
  func 字符串目录仅包含中英双语且彻底移除俄语Bundle() throws {
    let chineseBundle = try localizedBundle(language: "zh-Hans")
    let englishBundle = try localizedBundle(language: "en")

    // 俄语 lproj 必须彻底移除
    #expect(Bundle.main.path(forResource: "ru", ofType: "lproj") == nil)

    #expect(chineseBundle.localizedString(forKey: "订阅", value: nil, table: nil) == "订阅")
    #expect(englishBundle.localizedString(forKey: "订阅", value: nil, table: nil) == "Subscriptions")
    #expect(
      englishBundle.localizedString(forKey: "跟随系统", value: nil, table: nil) == "Follow System"
    )
    #expect(
      englishBundle.localizedString(forKey: "同步与备份", value: nil, table: nil) == "Sync & Backup"
    )
  }

  @Test @MainActor
  func 英文模式下枚举模型侧边栏与设置索引零未翻译中文残留() {
    AppLocalization.withLanguage("en") {
      // 1. 侧边栏与分区
      for group in AppSidebarGroup.allCases {
        #expect(!Self.containsCJK(group.title), "AppSidebarGroup 英文残留中文: \(group.title)")
      }
      for section in AppSection.allCases {
        #expect(!Self.containsCJK(section.title), "AppSection.title 英文残留中文: \(section.title)")
        #expect(
          !Self.containsCJK(section.displayName),
          "AppSection.displayName 英文残留中文: \(section.displayName)"
        )
      }

      // 2. AppPreferences 枚举
      for appearance in AppPreferences.Appearance.allCases {
        #expect(!Self.containsCJK(appearance.title), "Appearance 英文残留中文: \(appearance.title)")
      }
      for mode in AppPreferences.QuotaDisplayMode.allCases {
        #expect(!Self.containsCJK(mode.title), "QuotaDisplayMode 英文残留中文: \(mode.title)")
      }
      #expect(AppPreferences.Language.system.title == "Follow System")
      #expect(AppPreferences.Language.simplifiedChinese.title == "简体中文")
      #expect(AppPreferences.Language.english.title == "English")

      // 3. 主题与外观枚举
      for palette in SubStoreThemePalette.allCases {
        #expect(!Self.containsCJK(palette.title), "ThemePalette 英文残留中文: \(palette.title)")
      }
      for backdrop in SubStoreBackdropMode.allCases {
        #expect(!Self.containsCJK(backdrop.title), "BackdropMode 英文残留中文: \(backdrop.title)")
      }
      for material in SubStoreCardMaterial.allCases {
        #expect(!Self.containsCJK(material.title), "CardMaterial 英文残留中文: \(material.title)")
      }
      for icon in SubStoreAppIcon.allCases {
        #expect(!Self.containsCJK(icon.title), "AppIcon 英文残留中文: \(icon.title)")
      }

      // 4. 领域模型与分享/设置/算子枚举
      for type in ShareResourceType.knownCases {
        #expect(!Self.containsCJK(type.title), "ShareResourceType 英文残留中文: \(type.title)")
      }
      for mode in ShareExpirationMode.editorCases {
        #expect(!Self.containsCJK(mode.title), "ShareExpirationMode 英文残留中文: \(mode.title)")
      }
      for unit in ShareExpirationUnit.allCases {
        #expect(!Self.containsCJK(unit.title), "ShareExpirationUnit 英文残留中文: \(unit.title)")
      }
      let share = ShareRecord(
        type: .subscription,
        name: "demo",
        mode: .count,
        count: 10,
        usedCount: 3
      )
      #expect(!Self.containsCJK(share.expirationSummary))

      for target in ExportTarget.allCases {
        #expect(
          !Self.containsCJK(target.displayName),
          "ExportTarget.displayName 英文残留中文: \(target.displayName)"
        )
        #expect(
          !Self.containsCJK(target.subtitle),
          "ExportTarget.subtitle 英文残留中文: \(target.subtitle)"
        )
      }
      for def in ProcessDefinition.all {
        #expect(!Self.containsCJK(def.title), "ProcessDefinition.title 英文残留中文: \(def.title)")
        #expect(!Self.containsCJK(def.summary), "ProcessDefinition.summary 英文残留中文: \(def.summary)")
      }

      // 5. 设置分类与搜索目录（英文模式下所有展示文案零中文，但中英文关键词均可搜索命中）
      for section in MacSettingsSection.allCases {
        #expect(
          !Self.containsCJK(section.title), "MacSettingsSection.title 英文残留中文: \(section.title)")
        #expect(
          !Self.containsCJK(section.subtitle),
          "MacSettingsSection.subtitle 英文残留中文: \(section.subtitle)"
        )
        #expect(!section.searchKeywords.contains("russian"))
        #expect(!section.searchKeywords.contains("俄文"))
      }
      for item in MacSettingsSearchCatalog.allItems {
        #expect(
          !Self.containsCJK(item.title, excluding: ["简体中文"]),
          "SearchItem.title 英文残留中文: \(item.title)"
        )
        #expect(
          !Self.containsCJK(item.groupTitle),
          "SearchItem.groupTitle 英文残留中文: \(item.groupTitle)"
        )
        #expect(
          !Self.containsCJK(item.description, excluding: ["简体中文"]),
          "SearchItem.description 英文残留中文: \(item.description)"
        )
        #expect(!item.keywords.contains("russian"))
        #expect(!item.keywords.contains("俄文"))
      }
      #expect(MacSettingsSearchCatalog.search("language").matchesItem("general.language"))
      #expect(MacSettingsSearchCatalog.search("语言").matchesItem("general.language"))

      // 6. 侧边栏云端同步摘要
      let syncSummary = SidebarCloudSyncSummary.make(
        settings: RemoteSettings(),
        draft: SettingsDraft(),
        writeState: .ready
      )
      #expect(!Self.containsCJK(syncSummary.username))
      #expect(!Self.containsCJK(syncSummary.lastSyncText))
    }
  }

  @Test @MainActor
  func 英文模式下关键设置页与Web偏好弹窗真实渲染且零中文残留并支持运行期即时切换() throws {
    let suiteName = "SubStoreMacTests.LiveSwitch.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    let originalGlobalCode = AppLocalization.currentLanguageCode
    defer {
      defaults.removePersistentDomain(forName: suiteName)
      AppLocalization.setLanguageCode(originalGlobalCode)
    }

    let preferences = AppPreferences(defaults: defaults, syncsGlobalLocalization: true)
    let appState = AppState(
      profileStore: BackendProfileStore(defaults: defaults, secureStore: InMemoryTestSecureStore())
    )
    let notifications = AppNotificationCenter()
    let syncBus = ResourceSyncBus()
    let settingsStore = SettingsStore()
    let updateService = AppUpdateService()

    // 1. 英文模式下挂载通用设置、Web 端同步偏好、侧边栏核心视图，确认渲染无异常且提取文案零中文残留
    preferences.language = .english

    let probeBox = LiveSwitchProbeBox()
    let liveView = LiveLanguageProbeView(probe: probeBox)
      .environment(preferences)
      .environment(\.locale, preferences.effectiveLocale)

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let host = NSHostingView(rootView: liveView)
    host.frame = NSRect(x: 0, y: 0, width: 720, height: 600)
    window.contentView = host
    window.orderBack(nil)
    pumpMainRunLoop(host: host, window: window)

    #expect(probeBox.lastRenderedTitle == "Subscriptions")
    #expect(probeBox.lastRenderedLanguageLabel == "Follow System")

    // 不重建宿主视图，直接运行期切回简体中文，验证 @Observable 驱动实时重绘
    preferences.language = .simplifiedChinese
    pumpMainRunLoop(host: host, window: window)
    #expect(probeBox.lastRenderedTitle == "订阅")
    #expect(probeBox.lastRenderedLanguageLabel == "跟随系统")

    // 再切回英文，真实渲染通用设置、外观设置、双栏设置弹窗与 WebPreferencesSettingsView 并扫描窗口内全部可见文本
    preferences.language = .english
    var draft = SettingsDraft()
    let settingsHosting = NSHostingView(
      rootView: VStack(spacing: 0) {
        MacGeneralSettingsPane(
          searchResult: MacSettingsSearchCatalog.search("")
        )
        MacAppearanceSettingsPane(
          store: settingsStore,
          searchResult: MacSettingsSearchCatalog.search("")
        )
        WebPreferencesSettingsView(
          store: settingsStore,
          draft: Binding(get: { draft }, set: { draft = $0 })
        )
      }
      .frame(width: 680, height: 1200)
      .environment(appState)
      .environment(preferences)
      .environment(notifications)
      .environment(syncBus)
      .environment(updateService)
      .environment(\.locale, preferences.effectiveLocale)
    )
    settingsHosting.frame = NSRect(x: 0, y: 0, width: 680, height: 1200)
    window.contentView = settingsHosting
    pumpMainRunLoop(host: settingsHosting, window: window)

    // 真实位图渲染 + Vision 文字识别，验证英文模式下设置页与 Web 端同步偏好像素级零未翻译中文残留
    let renderedTexts = try recognizeRenderedTexts(in: settingsHosting)
    #expect(!renderedTexts.isEmpty, "应能从渲染后的设置视图位图中识别到英文可见文本")

    let leakedCJK = renderedTexts.filter {
      Self.containsCJK($0, excluding: ["简体中文"])
    }
    #expect(
      leakedCJK.isEmpty,
      "英文模式下设置页与 Web 端同步偏好存在未翻译中文残留: \(leakedCJK)"
    )
  }

  @MainActor
  private func recognizeRenderedTexts(in view: NSView) throws -> [String] {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
      return []
    }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let cgImage = rep.cgImage else { return [] }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    try handler.perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
  }

  @MainActor
  private func pumpMainRunLoop(host: NSView, window: NSWindow) {
    for _ in 0..<5 {
      host.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
  }

  private func localizedBundle(language: String) throws -> Bundle {
    let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
    return try #require(Bundle(path: path))
  }
}

@MainActor
private final class LiveSwitchProbeBox {
  var lastRenderedTitle: String = ""
  var lastRenderedLanguageLabel: String = ""
}

private struct LiveLanguageProbeView: View {
  let probe: LiveSwitchProbeBox

  var body: some View {
    let subTitle = AppSection.subscriptions.title
    let langTitle = AppPreferences.Language.system.title
    probe.lastRenderedTitle = subTitle
    probe.lastRenderedLanguageLabel = langTitle
    return VStack {
      Text(verbatim: subTitle)
      Text(verbatim: langTitle)
    }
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
