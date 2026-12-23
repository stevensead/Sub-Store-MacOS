import Foundation
import Observation
import os

/// 应用运行时双语本地化核心状态（简体中文 `zh-Hans` + English `en`）。
///
/// 兼顾 Swift 6 严格并发安全与 SwiftUI `@Observable` 细粒度依赖追踪：
/// - 任何 SwiftUI `View.body` 直接或间接调用 `L10n.tr(...)` 时，都会自动注册对 `languageCode` 的观察；
/// - 运行期切换语言无需重启应用，主窗口、独立 `Settings` 窗口、模态设置窗、所有 Sheet 与菜单栏即时同步更新。
final class AppLocalizationStore: Observable, @unchecked Sendable {
  static let shared = AppLocalizationStore()

  private let registrar = ObservationRegistrar()
  private let stateLock = OSAllocatedUnfairLock(initialState: State())

  private struct State: Sendable {
    var languageCode: String
    var bundleCache: [String: Bundle] = [:]

    init() {
      languageCode = AppLocalization.resolveStoredOrSystemLanguageCode(defaults: .standard)
    }
  }

  private init() {}

  var languageCode: String {
    if let overrideCode = AppLocalization.taskLanguageOverride {
      return overrideCode
    }
    registrar.access(self, keyPath: \.languageCode)
    return stateLock.withLock { $0.languageCode }
  }

  func setLanguageCode(_ rawCode: String) {
    let normalized = AppLocalization.normalizeLanguageCode(rawCode)
    let needsChange = stateLock.withLock { $0.languageCode != normalized }
    guard needsChange else { return }
    registrar.withMutation(of: self, keyPath: \.languageCode) {
      stateLock.withLock { state in
        state.languageCode = normalized
      }
    }
  }

  func bundle(for languageCode: String) -> Bundle {
    let normalized = AppLocalization.normalizeLanguageCode(languageCode)
    return stateLock.withLock { state in
      if let cached = state.bundleCache[normalized] {
        return cached
      }
      let resolved = AppLocalization.loadLocalizedBundle(languageCode: normalized)
      state.bundleCache[normalized] = resolved
      return resolved
    }
  }
}

/// 统一运行时双语本地化入口（别名 `L10n`）。
nonisolated enum AppLocalization {
  static let simplifiedChineseCode = "zh-Hans"
  static let englishCode = "en"

  /// 供并发单元测试临时固定语言环境的任务局部覆盖，避免修改全局状态引发并行测试竞态。
  @TaskLocal static var taskLanguageOverride: String?

  /// 当前生效语言码（始终为 `"zh-Hans"` 或 `"en"`）。
  static var currentLanguageCode: String {
    AppLocalizationStore.shared.languageCode
  }

  /// 当前是否处于英文界面模式。
  static var isEnglish: Bool {
    currentLanguageCode == englishCode
  }

  /// 当前生效 `Locale`（始终与 `currentLanguageCode` 一致）。
  static var currentLocale: Locale {
    Locale(identifier: currentLanguageCode)
  }

  /// 传递给后端 `/api/utils/node-info?lang=...` 的语言参数值（`zh-CN` 或 `en`）。
  static var nodeInfoLanguageQueryValue: String {
    currentLanguageCode == simplifiedChineseCode ? "zh-CN" : englishCode
  }

  /// 更新全局运行期生效语言码。
  static func setLanguageCode(_ rawCode: String) {
    AppLocalizationStore.shared.setLanguageCode(rawCode)
  }

  /// 将系统首选语言列表解析为受支持的应用语言码：
  /// 中文系首选语言（`zh*`）解析为 `zh-Hans`，其余语言（含英文等）解析为 `en`。
  static func resolveSystemLanguageCode(
    preferredLanguages: [String] = Locale.preferredLanguages
  ) -> String {
    guard let first = preferredLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines),
      !first.isEmpty
    else {
      return englishCode
    }
    if first.lowercased().hasPrefix("zh") {
      return simplifiedChineseCode
    }
    return englishCode
  }

  /// 将任意输入语言码归一化为 `"zh-Hans"` 或 `"en"`。
  static func normalizeLanguageCode(_ rawCode: String) -> String {
    let lower = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if lower.hasPrefix("zh") {
      return simplifiedChineseCode
    }
    return englishCode
  }

  /// 从 `UserDefaults` 解析启动期语言码（兼容旧值 `"russian"` 与非法值安全回落至跟随系统）。
  static func resolveStoredOrSystemLanguageCode(
    defaults: UserDefaults,
    preferredLanguages: [String] = Locale.preferredLanguages
  ) -> String {
    switch defaults.string(forKey: "app.language") {
    case "simplifiedChinese":
      return simplifiedChineseCode
    case "english":
      return englishCode
    default:
      return resolveSystemLanguageCode(preferredLanguages: preferredLanguages)
    }
  }

  /// 在指定语言作用域内执行闭包（仅影响当前并发任务，适用于并发单元测试）。
  static func withLanguage<T>(_ languageCode: String, operation: () throws -> T) rethrows -> T {
    try $taskLanguageOverride.withValue(normalizeLanguageCode(languageCode)) {
      try operation()
    }
  }

  /// 在指定语言作用域内执行异步闭包（仅影响当前并发任务，适用于并发单元测试）。
  static func withLanguage<T>(
    _ languageCode: String,
    operation: () async throws -> T
  ) async rethrows -> T {
    try await $taskLanguageOverride.withValue(normalizeLanguageCode(languageCode)) {
      try await operation()
    }
  }

  /// 查询当前生效语言的本地化文案（直接读取对应 `.lproj` Bundle，不依赖进程启动语言）。
  static func tr(_ key: String) -> String {
    let code = currentLanguageCode
    let bundle = AppLocalizationStore.shared.bundle(for: code)
    return bundle.localizedString(forKey: key, value: key, table: nil)
  }

  /// 查询当前生效语言的带参数格式化本地化文案。
  static func tr(_ key: String, _ args: CVarArg...) -> String {
    let template = tr(key)
    guard !args.isEmpty else { return template }
    return String(format: template, locale: currentLocale, arguments: args)
  }

  /// 按指定语言码查询本地化文案（常用于跨语言索引或双语校验测试）。
  static func tr(_ key: String, languageCode: String) -> String {
    let normalized = normalizeLanguageCode(languageCode)
    let bundle = AppLocalizationStore.shared.bundle(for: normalized)
    return bundle.localizedString(forKey: key, value: key, table: nil)
  }

  fileprivate static func loadLocalizedBundle(languageCode: String) -> Bundle {
    if let path = Bundle.main.path(forResource: languageCode, ofType: "lproj"),
      let bundle = Bundle(path: path)
    {
      return bundle
    }
    let classBundle = Bundle(for: AppLocalizationStore.self)
    if let path = classBundle.path(forResource: languageCode, ofType: "lproj"),
      let bundle = Bundle(path: path)
    {
      return bundle
    }
    return Bundle.main
  }
}

/// 简洁别名，全仓统一通过 `L10n.tr(...)` 获取运行时本地化文案。
typealias L10n = AppLocalization
