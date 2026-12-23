import Foundation
import Testing

@testable import SubStoreMac

struct SubStoreMacTests {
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
  func 应用语言默认简体中文且过渡期生效Locale恒为zhHans() throws {
    let suiteName = "SubStoreMacTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    // 1. 首次初始化默认简体中文
    let preferences = AppPreferences(defaults: defaults)
    #expect(preferences.language == .simplifiedChinese)
    #expect(preferences.effectiveLanguage == .simplifiedChinese)
    #expect(preferences.effectiveLocale.identifier == "zh-Hans")
    #expect(preferences.language.localeIdentifier == "zh-Hans")

    // 2. 即使老用户历史 UserDefaults 存了 system / english / russian，保留持久化结构的同时过渡期生效 Locale 仍强制为 zh-Hans
    for legacyLanguage in [AppPreferences.Language.system, .english, .russian] {
      defaults.set(legacyLanguage.rawValue, forKey: "app.language")
      let reloaded = AppPreferences(defaults: defaults)
      #expect(reloaded.language == legacyLanguage)
      #expect(reloaded.effectiveLanguage == .simplifiedChinese)
      #expect(reloaded.effectiveLocale.identifier == "zh-Hans")
    }

    // 3. 枚举自身的多语言元数据保持完整，便于下一阶段全量国际化直接启用
    #expect(AppPreferences.Language.system.localeIdentifier == nil)
    #expect(AppPreferences.Language.simplifiedChinese.locale.identifier == "zh-Hans")
    #expect(AppPreferences.Language.english.locale.identifier == "en")
    #expect(AppPreferences.Language.russian.locale.identifier == "ru")

    // 4. 未知值回退简体中文；重置偏好后恢复为简体中文
    defaults.set("unsupported-language", forKey: "app.language")
    let fallback = AppPreferences(defaults: defaults)
    #expect(fallback.language == .simplifiedChinese)

    fallback.language = .english
    fallback.resetInterfacePreferences()
    #expect(fallback.language == .simplifiedChinese)
    #expect(AppPreferences(defaults: defaults).language == .simplifiedChinese)
    #expect(fallback.effectiveLocale.identifier == "zh-Hans")
  }

  @Test
  func 字符串目录可以解析中英俄关键文案() throws {
    let chineseBundle = try localizedBundle(language: "zh-Hans")
    let englishBundle = try localizedBundle(language: "en")
    let russianBundle = try localizedBundle(language: "ru")

    #expect(chineseBundle.localizedString(forKey: "我的", value: nil, table: nil) == "我的")
    #expect(englishBundle.localizedString(forKey: "我的", value: nil, table: nil) == "My")
    #expect(russianBundle.localizedString(forKey: "我的", value: nil, table: nil) == "Мой")
    #expect(
      englishBundle.localizedString(forKey: "后端连接配置", value: nil, table: nil)
        == "Backend connection configuration"
    )
    #expect(
      russianBundle.localizedString(forKey: "选择语言", value: nil, table: nil)
        == "Выбор языка"
    )
  }

  private func localizedBundle(language: String) throws -> Bundle {
    let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
    return try #require(Bundle(path: path))
  }
}
