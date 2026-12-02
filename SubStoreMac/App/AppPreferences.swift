import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppPreferences {
  enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: Self { self }
    var title: String {
      switch self {
      case .system: "跟随系统"
      case .light: "浅色"
      case .dark: "深色"
      }
    }

    var colorScheme: ColorScheme? {
      switch self {
      case .system: nil
      case .light: .light
      case .dark: .dark
      }
    }
  }

  enum Language: String, CaseIterable, Identifiable {
    case system
    case simplifiedChinese
    case english
    case russian

    var id: Self { self }
    var title: String {
      switch self {
      case .system: "跟随系统"
      case .simplifiedChinese: "简体中文"
      case .english: "English"
      case .russian: "Русский"
      }
    }

    var locale: Locale {
      switch self {
      case .system: .autoupdatingCurrent
      case .simplifiedChinese: Locale(identifier: "zh-Hans")
      case .english: Locale(identifier: "en")
      case .russian: Locale(identifier: "ru")
      }
    }

    var localeIdentifier: String? {
      switch self {
      case .system: nil
      case .simplifiedChinese: "zh-Hans"
      case .english: "en"
      case .russian: "ru"
      }
    }
  }

  enum QuotaDisplayMode: String, CaseIterable, Identifiable {
    case progressBackground
    case ringAndText
    case textOnly
    case hidden

    var id: Self { self }

    var title: String {
      switch self {
      case .progressBackground: "卡片进度背景"
      case .ringAndText: "配额环 + 摘要"
      case .textOnly: "仅文字摘要"
      case .hidden: "隐藏"
      }
    }
  }

  var appearance: Appearance {
    didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
  }
  var language: Language {
    didSet { defaults.set(language.rawValue, forKey: Keys.language) }
  }
  var subscriptionListViewMode: ListPageViewMode {
    didSet {
      defaults.set(subscriptionListViewMode.rawValue, forKey: Keys.subscriptionListViewMode)
    }
  }
  var showFloatingRefreshButton: Bool {
    didSet { defaults.set(showFloatingRefreshButton, forKey: Keys.showFloatingRefreshButton) }
  }
  var showFloatingAddButton: Bool {
    didSet { defaults.set(showFloatingAddButton, forKey: Keys.showFloatingAddButton) }
  }
  var subscriptionProgressStyle: SubscriptionProgressStyle {
    didSet {
      defaults.set(subscriptionProgressStyle.rawValue, forKey: Keys.subscriptionProgressStyle)
    }
  }
  var hideSubscriptionHomepageButton: Bool {
    didSet {
      defaults.set(hideSubscriptionHomepageButton, forKey: Keys.hideSubscriptionHomepageButton)
    }
  }
  var subscriptionsSectionCollapsed: Bool {
    didSet {
      defaults.set(subscriptionsSectionCollapsed, forKey: Keys.subscriptionsSectionCollapsed)
    }
  }
  var collectionsSectionCollapsed: Bool {
    didSet {
      defaults.set(collectionsSectionCollapsed, forKey: Keys.collectionsSectionCollapsed)
    }
  }
  var exportIncludeUnsupportedProxy: Bool {
    didSet {
      defaults.set(exportIncludeUnsupportedProxy, forKey: Keys.exportIncludeUnsupportedProxy)
    }
  }
  var exportPrettyYaml: Bool {
    didSet {
      defaults.set(exportPrettyYaml, forKey: Keys.exportPrettyYaml)
    }
  }
  var exportNoFlow: Bool {
    didSet {
      defaults.set(exportNoFlow, forKey: Keys.exportNoFlow)
    }
  }
  var exportNoCache: Bool {
    didSet {
      defaults.set(exportNoCache, forKey: Keys.exportNoCache)
    }
  }
  var showResourceIcons: Bool {
    didSet {
      defaults.set(showResourceIcons, forKey: Keys.showResourceIcons)
    }
  }
  var defaultResourceIconColor: Bool {
    didSet {
      defaults.set(defaultResourceIconColor, forKey: Keys.defaultResourceIconColor)
    }
  }
  var defaultResourceIconFit: ImageFitMode {
    didSet {
      defaults.set(defaultResourceIconFit.rawValue, forKey: Keys.defaultResourceIconFit)
    }
  }
  var quotaDisplayMode: QuotaDisplayMode {
    didSet {
      defaults.set(quotaDisplayMode.rawValue, forKey: Keys.quotaDisplayMode)
      if !isSyncingRemoteQuotaDisplayMode {
        hasExplicitQuotaDisplayModeOverride = true
        defaults.set(true, forKey: Keys.quotaDisplayModeExplicitOverride)
      }
    }
  }

  var subscriptionDownloadOptions: SubscriptionDownloadOptions {
    SubscriptionDownloadOptions(
      includeUnsupportedProxy: exportIncludeUnsupportedProxy,
      prettyYaml: exportPrettyYaml,
      noFlow: exportNoFlow,
      noCache: exportNoCache
    )
  }

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var hasExplicitQuotaDisplayModeOverride: Bool
  @ObservationIgnored private var isSyncingRemoteQuotaDisplayMode = false

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    appearance =
      Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
    language =
      Language(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .system
    subscriptionListViewMode =
      ListPageViewMode(rawValue: defaults.string(forKey: Keys.subscriptionListViewMode) ?? "")
      ?? .singleColumn
    showFloatingRefreshButton =
      defaults.object(forKey: Keys.showFloatingRefreshButton) as? Bool ?? true
    showFloatingAddButton =
      defaults.object(forKey: Keys.showFloatingAddButton) as? Bool ?? true
    let resolvedProgressStyle =
      SubscriptionProgressStyle(
        rawValue: defaults.string(forKey: Keys.subscriptionProgressStyle) ?? ""
      ) ?? .hidden
    subscriptionProgressStyle = resolvedProgressStyle
    hideSubscriptionHomepageButton =
      defaults.object(forKey: Keys.hideSubscriptionHomepageButton) as? Bool ?? false
    subscriptionsSectionCollapsed =
      defaults.object(forKey: Keys.subscriptionsSectionCollapsed) as? Bool ?? false
    collectionsSectionCollapsed =
      defaults.object(forKey: Keys.collectionsSectionCollapsed) as? Bool ?? false
    exportIncludeUnsupportedProxy =
      defaults.object(forKey: Keys.exportIncludeUnsupportedProxy) as? Bool ?? false
    exportPrettyYaml =
      defaults.object(forKey: Keys.exportPrettyYaml) as? Bool ?? false
    exportNoFlow =
      defaults.object(forKey: Keys.exportNoFlow) as? Bool ?? false
    exportNoCache =
      defaults.object(forKey: Keys.exportNoCache) as? Bool ?? false
    showResourceIcons =
      defaults.object(forKey: Keys.showResourceIcons) as? Bool ?? true
    defaultResourceIconColor =
      defaults.object(forKey: Keys.defaultResourceIconColor) as? Bool ?? true
    defaultResourceIconFit =
      ImageFitMode(rawValue: defaults.string(forKey: Keys.defaultResourceIconFit) ?? "") ?? .contain
    if let explicit = defaults.object(forKey: Keys.quotaDisplayModeExplicitOverride) as? Bool {
      hasExplicitQuotaDisplayModeOverride = explicit
    } else {
      hasExplicitQuotaDisplayModeOverride = defaults.string(forKey: Keys.quotaDisplayMode) != nil
    }
    if let rawQuota = defaults.string(forKey: Keys.quotaDisplayMode),
      let mode = QuotaDisplayMode(rawValue: rawQuota)
    {
      quotaDisplayMode = mode
    } else {
      quotaDisplayMode = resolvedProgressStyle == .background ? .progressBackground : .ringAndText
    }
  }

  func resetInterfacePreferences() {
    appearance = .system
    language = .system
    subscriptionListViewMode = .singleColumn
    showFloatingRefreshButton = true
    showFloatingAddButton = true
    subscriptionProgressStyle = .hidden
    hideSubscriptionHomepageButton = false
    subscriptionsSectionCollapsed = false
    collectionsSectionCollapsed = false
    showResourceIcons = true
    defaultResourceIconColor = true
    defaultResourceIconFit = .contain
    hasExplicitQuotaDisplayModeOverride = false
    defaults.removeObject(forKey: Keys.quotaDisplayModeExplicitOverride)
    isSyncingRemoteQuotaDisplayMode = true
    quotaDisplayMode = .ringAndText
    isSyncingRemoteQuotaDisplayMode = false
    defaults.removeObject(forKey: Keys.quotaDisplayMode)
  }

  func applyRemoteAppearance(_ draft: SettingsDraft) {
    subscriptionListViewMode = draft.listPageViewMode
    showFloatingRefreshButton = draft.showFloatingRefreshButton
    showFloatingAddButton = draft.showFloatingAddButton
    subscriptionProgressStyle = draft.subProgressStyle
    hideSubscriptionHomepageButton = draft.hidePublicLinkActionButton
    showResourceIcons = draft.isShowIcon
    defaultResourceIconColor = draft.isIconColor
    defaultResourceIconFit = draft.iconFit
    if draft.subProgressStyle == .background, !hasExplicitQuotaDisplayModeOverride {
      isSyncingRemoteQuotaDisplayMode = true
      quotaDisplayMode = .progressBackground
      isSyncingRemoteQuotaDisplayMode = false
    }
  }

  private enum Keys {
    static let appearance = "app.appearance"
    static let language = "app.language"
    static let subscriptionListViewMode = "app.subscription-list-view-mode"
    static let showFloatingRefreshButton = "app.show-floating-refresh-button"
    static let showFloatingAddButton = "app.show-floating-add-button"
    static let subscriptionProgressStyle = "app.subscription-progress-style"
    static let hideSubscriptionHomepageButton = "app.hide-subscription-homepage-button"
    static let subscriptionsSectionCollapsed = "app.subscriptions-section-collapsed"
    static let collectionsSectionCollapsed = "app.collections-section-collapsed"
    static let exportIncludeUnsupportedProxy = "app.export.include-unsupported-proxy"
    static let exportPrettyYaml = "app.export.pretty-yaml"
    static let exportNoFlow = "app.export.no-flow"
    static let exportNoCache = "app.export.no-cache"
    static let showResourceIcons = "app.show-resource-icons"
    static let defaultResourceIconColor = "app.default-resource-icon-color"
    static let defaultResourceIconFit = "app.default-resource-icon-fit"
    static let quotaDisplayMode = "app.quota-display-mode"
    static let quotaDisplayModeExplicitOverride = "app.quota-display-mode.explicit-override"
  }
}
