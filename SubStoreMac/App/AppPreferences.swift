import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppPreferences {
  /// 当前运行期实际生效的语言码（`"zh-Hans"` 或 `"en"`）。
  var effectiveLanguageCode: String {
    language.resolvedLanguageCode()
  }

  /// 当前运行期实际生效的 `Locale`（始终解析为 `zh-Hans` 或 `en`，与 `AppLocalization` 保持严格一致）。
  var effectiveLocale: Locale {
    Locale(identifier: effectiveLanguageCode)
  }

  /// 语言修订号，每次语言变更递增，便于依赖语言切换的界面或测试显式感知变化。
  var languageRevision: Int = 0

  enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: Self { self }
    var title: String {
      switch self {
      case .system: L10n.tr("跟随系统")
      case .light: L10n.tr("浅色")
      case .dark: L10n.tr("深色")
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

    var id: Self { self }
    var title: String {
      switch self {
      case .system: L10n.tr("跟随系统")
      case .simplifiedChinese: "简体中文"
      case .english: "English"
      }
    }

    var locale: Locale {
      Locale(identifier: resolvedLanguageCode())
    }

    var localeIdentifier: String? {
      switch self {
      case .system: nil
      case .simplifiedChinese: AppLocalization.simplifiedChineseCode
      case .english: AppLocalization.englishCode
      }
    }

    nonisolated func resolvedLanguageCode(
      preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
      switch self {
      case .system:
        AppLocalization.resolveSystemLanguageCode(preferredLanguages: preferredLanguages)
      case .simplifiedChinese:
        AppLocalization.simplifiedChineseCode
      case .english:
        AppLocalization.englishCode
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
      case .progressBackground: L10n.tr("卡片进度背景")
      case .ringAndText: L10n.tr("配额环 + 摘要")
      case .textOnly: L10n.tr("仅文字摘要")
      case .hidden: L10n.tr("隐藏")
      }
    }
  }

  var appearance: Appearance {
    didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
  }
  /// 15 套主题配色（默认 `.system` 严格保持原生外观）。
  var themePalette: SubStoreThemePalette {
    didSet {
      defaults.set(themePalette.rawValue, forKey: Keys.themePalette)
      syncThemeRuntime(bumpRevision: true)
      if dockIconFollowsTheme {
        applyCurrentDockIcon()
      }
    }
  }
  /// 画布背景模式（默认 `.standard` 纯色默认，保持原生外观）。
  var backdropMode: SubStoreBackdropMode {
    didSet {
      defaults.set(backdropMode.rawValue, forKey: Keys.backdropMode)
      syncThemeRuntime(bumpRevision: true)
    }
  }
  /// 四档卡片材质（纯色 / 渐变 / 亚克力 / 液态玻璃；仅在开启流光渐变画布后呈现透明材质差异）。
  var cardMaterial: SubStoreCardMaterial {
    didSet {
      defaults.set(cardMaterial.rawValue, forKey: Keys.cardMaterial)
      syncThemeRuntime(bumpRevision: true)
    }
  }
  /// 缓流渐变速度倍率（`0.5...2.0`，默认 `1.0`）。
  var flowSpeed: Double {
    didSet {
      let clamped = SubStoreThemeRuntime.clampedFlowSpeed(flowSpeed)
      if abs(clamped - flowSpeed) > 1e-9 || !flowSpeed.isFinite {
        flowSpeed = clamped
        return
      }
      defaults.set(flowSpeed, forKey: Keys.flowSpeed)
      syncThemeRuntime(bumpRevision: false)
    }
  }
  /// 当前选中的应用图标（12 款与 Sub-Store iOS 一致，默认 `.original`）。
  var selectedAppIcon: SubStoreAppIcon {
    didSet {
      defaults.set(selectedAppIcon.rawValue, forKey: Keys.selectedAppIcon)
      applyCurrentDockIcon()
    }
  }
  /// 程序坞图标随主题色（关闭时使用 `selectedAppIcon` 选定样式，默认关闭以保持默认图标）。
  var dockIconFollowsTheme: Bool {
    didSet {
      defaults.set(dockIconFollowsTheme, forKey: Keys.dockIconFollowsTheme)
      applyCurrentDockIcon()
    }
  }
  /// 应用内品牌标志跟随所选图标（侧边栏、启动页、关于页与引导页同步显示所选图标）。
  var brandFollowsIcon: Bool {
    didSet { defaults.set(brandFollowsIcon, forKey: Keys.brandFollowsIcon) }
  }
  /// 主题/画布/材质修订号，用于驱动 AppKit 原生视图与动态语义色即时重绘。
  var themeRevision: Int = 0
  var language: Language {
    didSet {
      defaults.set(language.rawValue, forKey: Keys.language)
      languageRevision &+= 1
      if syncsGlobalLocalization {
        AppLocalization.setLanguageCode(effectiveLanguageCode)
      }
    }
  }
  var defaultLaunchSection: AppSection {
    didSet { defaults.set(defaultLaunchSection.rawValue, forKey: Keys.defaultLaunchSection) }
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
  @ObservationIgnored private let syncsGlobalLocalization: Bool
  @ObservationIgnored private var hasExplicitQuotaDisplayModeOverride: Bool
  @ObservationIgnored private var isSyncingRemoteQuotaDisplayMode = false

  init(defaults: UserDefaults = .standard, syncsGlobalLocalization: Bool? = nil) {
    self.defaults = defaults
    self.syncsGlobalLocalization = syncsGlobalLocalization ?? (defaults === UserDefaults.standard)
    appearance =
      Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
    themePalette =
      SubStoreThemePalette(rawValue: defaults.string(forKey: Keys.themePalette) ?? "") ?? .system
    backdropMode =
      SubStoreBackdropMode(rawValue: defaults.string(forKey: Keys.backdropMode) ?? "") ?? .standard
    cardMaterial =
      SubStoreCardMaterial(rawValue: defaults.string(forKey: Keys.cardMaterial) ?? "")
      ?? .liquidGlass
    let rawSpeed =
      (defaults.object(forKey: Keys.flowSpeed) as? NSNumber)?.doubleValue
      ?? SubStoreThemeRuntime.defaultFlowSpeed
    flowSpeed = SubStoreThemeRuntime.clampedFlowSpeed(rawSpeed)
    selectedAppIcon =
      SubStoreAppIcon(rawValue: defaults.string(forKey: Keys.selectedAppIcon) ?? "") ?? .original
    dockIconFollowsTheme =
      defaults.object(forKey: Keys.dockIconFollowsTheme) as? Bool ?? false
    brandFollowsIcon =
      defaults.object(forKey: Keys.brandFollowsIcon) as? Bool ?? true
    // 未设置、历史遗留 "russian" 或未知值均安全回落为 .system（跟随系统）
    language =
      Language(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .system
    defaultLaunchSection =
      AppSection(rawValue: defaults.string(forKey: Keys.defaultLaunchSection) ?? "")
      ?? .subscriptions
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
    syncThemeRuntime(bumpRevision: false)
    if self.syncsGlobalLocalization {
      AppLocalization.setLanguageCode(effectiveLanguageCode)
    }
  }

  /// 将当前语言偏好同步至全局 `AppLocalization` 运行时引擎。
  func syncLocalization() {
    AppLocalization.setLanguageCode(effectiveLanguageCode)
  }

  /// 点选主题配色预设：仅更新主题配色，严格保持用户当前选择的画布背景与卡片材质不变。
  func selectThemePalette(_ palette: SubStoreThemePalette) {
    themePalette = palette
  }

  /// 将当前图标与主题联动设置即时同步至 macOS 程序坞（运行期动态设置，不修改 `.app` 代码签名）。
  func applyCurrentDockIcon() {
    SubStoreDockIconManager.apply(
      icon: selectedAppIcon,
      followsTheme: dockIconFollowsTheme,
      palette: themePalette
    )
  }

  private func syncThemeRuntime(bumpRevision: Bool) {
    SubStoreThemeRuntime.update(
      palette: themePalette,
      backdrop: backdropMode,
      material: cardMaterial,
      flowSpeed: flowSpeed
    )
    if bumpRevision {
      themeRevision &+= 1
    }
  }

  func resetInterfacePreferences() {
    appearance = .system
    themePalette = .system
    backdropMode = .standard
    cardMaterial = .liquidGlass
    flowSpeed = SubStoreThemeRuntime.defaultFlowSpeed
    selectedAppIcon = .original
    dockIconFollowsTheme = false
    brandFollowsIcon = true
    language = .system
    defaultLaunchSection = .subscriptions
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
    static let themePalette = "app.theme-palette"
    static let backdropMode = "app.backdrop-mode"
    static let cardMaterial = "app.card-material"
    static let flowSpeed = "app.flow-speed"
    static let selectedAppIcon = "app.selected-app-icon"
    static let dockIconFollowsTheme = "app.dock-icon-follows-theme"
    static let brandFollowsIcon = "app.brand-follows-icon"
    static let language = "app.language"
    static let defaultLaunchSection = "app.default-launch-section"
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
