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
  func 应用语言支持系统中文英文俄文并持久化() throws {
    let suiteName = "SubStoreMacTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let preferences = AppPreferences(defaults: defaults)
    #expect(preferences.language == .system)
    #expect(preferences.language.localeIdentifier == nil)

    preferences.language = .simplifiedChinese
    #expect(preferences.language.locale.identifier == "zh-Hans")
    #expect(AppPreferences(defaults: defaults).language == .simplifiedChinese)

    preferences.language = .english
    #expect(preferences.language.locale.identifier == "en")
    #expect(AppPreferences(defaults: defaults).language == .english)

    preferences.language = .russian
    #expect(preferences.language.locale.identifier == "ru")
    #expect(AppPreferences(defaults: defaults).language == .russian)

    defaults.set("unsupported-language", forKey: "app.language")
    #expect(AppPreferences(defaults: defaults).language == .system)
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
