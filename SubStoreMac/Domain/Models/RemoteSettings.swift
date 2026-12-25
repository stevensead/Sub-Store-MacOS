import Foundation

enum GistUploadMode: String, Codable, CaseIterable, Identifiable, Sendable {
  case base64
  case plaintext
  case age

  var id: Self { self }

  var title: String {
    switch self {
    case .base64: "Base64"
    case .plaintext: L10n.tr("明文")
    case .age: L10n.tr("age 加密")
    }
  }
}

enum GistDownloadTokenStrategy: String, Codable, CaseIterable, Identifiable, Sendable {
  case ask
  case overwrite
  case keep

  var id: Self { self }

  var title: String {
    switch self {
    case .ask: L10n.tr("每次询问")
    case .overwrite: L10n.tr("使用远程 Token")
    case .keep: L10n.tr("保留本地 Token")
    }
  }
}

protocol AppearanceSettingOption: RawRepresentable, CaseIterable, Identifiable, Sendable
where RawValue == String {
  var title: String { get }
}

extension AppearanceSettingOption {
  var id: String { rawValue }
}

enum SubscriptionProgressStyle: String, AppearanceSettingOption {
  case hidden
  case background

  var title: String { self == .hidden ? L10n.tr("隐藏") : L10n.tr("卡片背景") }
}

enum EditorGroupingMode: String, AppearanceSettingOption {
  case editOnly = "edit-only"
  case disabled
  case always

  var title: String {
    switch self {
    case .editOnly: L10n.tr("仅编辑时分组")
    case .disabled: L10n.tr("不分组")
    case .always: L10n.tr("始终分组")
    }
  }
}

enum EditorCommonDisplayMode: String, AppearanceSettingOption {
  case expanded
  case collapsed
  case hidden

  var title: String {
    switch self {
    case .expanded: L10n.tr("展开")
    case .collapsed: L10n.tr("折叠")
    case .hidden: L10n.tr("隐藏")
    }
  }
}

enum ActionButtonsDisplayMode: String, AppearanceSettingOption {
  case responsive
  case compact
  case loose

  var title: String {
    switch self {
    case .responsive: L10n.tr("自适应")
    case .compact: L10n.tr("紧凑")
    case .loose: L10n.tr("宽松")
    }
  }
}

enum EditorSectionFoldMode: String, AppearanceSettingOption {
  case expanded
  case collapsed

  var title: String { self == .expanded ? L10n.tr("展开") : L10n.tr("折叠") }
}

enum CreateItemPosition: String, AppearanceSettingOption {
  case top
  case bottom

  var title: String { self == .top ? L10n.tr("顶部") : L10n.tr("底部") }
}

enum ListPageViewMode: String, AppearanceSettingOption {
  case singleColumn = "single-column"
  case dualColumn = "dual-column"

  var title: String { self == .singleColumn ? L10n.tr("单列") : L10n.tr("双列") }
}

struct RemoteSettings: Codable, Equatable, Sendable {
  private(set) var values: [String: JSONValue]

  init(values: [String: JSONValue] = [:]) {
    self.values = values
  }

  init(from decoder: Decoder) throws {
    values = try decoder.singleValueContainer().decode([String: JSONValue].self)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(values)
  }

  subscript(key: String) -> JSONValue? {
    values[key]
  }

  func string(_ key: String) -> String {
    switch values[key] {
    case .string(let value):
      value
    case .number(let value):
      value.rounded() == value ? String(Int(value)) : String(value)
    case .bool(let value):
      String(value)
    default:
      ""
    }
  }

  func bool(_ key: String) -> Bool? {
    values[key]?.boolValue
  }

  func object(_ key: String) -> [String: JSONValue] {
    guard case .object(let object) = values[key] else { return [:] }
    return object
  }

  /// 全局标签排序（兼容后端字符串数组及历史逗号分隔字符串脏数据）。
  var tagOrder: [String] {
    ResourceTags.normalizeList(values["tagOrder"])
  }

  /// 全局自定义（未使用）标签列表（兼容数组与历史逗号分隔字符串脏数据）。
  var customTags: [String] {
    ResourceTags.normalizeList(values["customTags"])
  }

  /// 后端设置 JSON 中是否显式包含 `tagOrder` 字段。
  var hasTagOrderField: Bool {
    values["tagOrder"] != nil
  }

  /// 后端设置 JSON 中是否显式包含 `customTags` 字段。
  var hasCustomTagsField: Bool {
    values["customTags"] != nil
  }

  mutating func setTagOrder(_ order: [String]) {
    let normalized = ResourceTags.normalizeList(order)
    values["tagOrder"] = .array(normalized.map(JSONValue.string))
  }

  mutating func setCustomTags(_ tags: [String]) {
    let normalized = ResourceTags.normalizeList(tags)
    values["customTags"] = .array(normalized.map(JSONValue.string))
  }

  static func tagPatch(
    tagOrder: [String]? = nil,
    customTags: [String]? = nil
  ) -> [String: JSONValue] {
    var patch: [String: JSONValue] = [:]
    if let tagOrder {
      patch["tagOrder"] = .array(ResourceTags.normalizeList(tagOrder).map(JSONValue.string))
    }
    if let customTags {
      patch["customTags"] = .array(ResourceTags.normalizeList(customTags).map(JSONValue.string))
    }
    return patch
  }

  var syncDate: Date? {
    guard let raw = number("syncTime") else { return nil }
    return SubStoreTimestamp.date(from: raw)
  }

  private func number(_ key: String) -> Double? {
    switch values[key] {
    case .number(let value): value
    case .string(let value): Double(value)
    default: nil
    }
  }
}

struct SettingsDraft: Equatable, Sendable {
  var syncPlatform = "github"
  var githubUser = ""
  var gistToken = ""
  var gistUpload = GistUploadMode.base64
  var gistDownloadTokenStrategy = GistDownloadTokenStrategy.ask
  var ageSecretKey = ""
  var githubApiURL = "https://api.github.com"
  var githubAPITimeout = "15000"
  var artifactSyncBatchSize = "5"
  var githubProxy = ""
  var githubProxyRegex = ""

  var defaultProxy = ""
  var defaultUserAgent = ""
  var defaultFlowUserAgent = ""
  var defaultTimeout = "15000"
  var backendRequestConcurrency = "6"
  var backendRequestConcurrencyWaitTime = "0"

  var cacheThreshold = "1048576"
  var resourceCacheTTL = "300000"
  var headersCacheTTL = "300000"
  var scriptCacheTTL = "300000"
  var logsMaxCount = "1000"

  var isSimpleMode = false
  var isLeftRight = false
  var isDefaultIcon = false
  var isShowIcon = true
  var iconFit = ImageFitMode.contain
  var isIconColor = false
  var isSimpleReicon = true
  var isSimpleShowRemark = false
  var isSubItemMenuFold = true
  var showFloatingRefreshButton = true
  var showFloatingAddButton = true
  var createItemPosition = CreateItemPosition.bottom
  var displayPreviewInWebPage = true
  var invalidShareFakeNode = false
  var subProgressStyle = SubscriptionProgressStyle.hidden
  var hidePublicLinkActionButton = false
  var editorGroupingMode = EditorGroupingMode.editOnly
  var editorCommonDisplayMode = EditorCommonDisplayMode.expanded
  var actionButtonsDisplayMode = ActionButtonsDisplayMode.responsive
  var manualSubscriptionsDisplayMode = EditorSectionFoldMode.collapsed
  var hidesGistEntry = false
  var hidesFilesEntry = false
  var hidesShareEntry = false
  var listPageViewMode = ListPageViewMode.singleColumn
  var listPageViewModeInWideScreenNarrowMode = ListPageViewMode.dualColumn
  var useNarrowModeOnWideScreen = false

  init() {}

  init(settings: RemoteSettings) {
    syncPlatform = settings.string("syncPlatform").nilIfEmpty ?? "github"
    githubUser = settings.string("githubUser")
    gistToken = settings.string("gistToken")
    gistUpload = GistUploadMode(rawValue: settings.string("gistUpload")) ?? .base64
    gistDownloadTokenStrategy =
      GistDownloadTokenStrategy(
        rawValue: settings.string("gistDownloadTokenStrategy")
      ) ?? .ask
    ageSecretKey = settings.string("age-secret-key")
    githubApiURL =
      settings.string("githubApiUrl").nilIfEmpty ?? "https://api.github.com"
    githubAPITimeout = settings.string("githubApiTimeout").nilIfEmpty ?? "15000"
    artifactSyncBatchSize =
      settings.string("artifactSyncBatchSize").nilIfEmpty ?? "5"
    githubProxy = settings.string("githubProxy")
    githubProxyRegex = settings.string("githubProxyRegex")

    defaultProxy = settings.string("defaultProxy")
    defaultUserAgent = settings.string("defaultUserAgent")
    defaultFlowUserAgent = settings.string("defaultFlowUserAgent")
    defaultTimeout = settings.string("defaultTimeout").nilIfEmpty ?? "15000"
    backendRequestConcurrency =
      settings.string("backendRequestConcurrency").nilIfEmpty ?? "6"
    backendRequestConcurrencyWaitTime =
      settings.string("backendRequestConcurrencyWaitTime").nilIfEmpty ?? "0"

    cacheThreshold = settings.string("cacheThreshold").nilIfEmpty ?? "1048576"
    resourceCacheTTL =
      settings.string("resourceCacheTtl").nilIfEmpty ?? "300000"
    headersCacheTTL =
      settings.string("headersCacheTtl").nilIfEmpty ?? "300000"
    scriptCacheTTL =
      settings.string("scriptCacheTtl").nilIfEmpty ?? "300000"
    logsMaxCount = settings.string("logsMaxCount").nilIfEmpty ?? "1000"

    let appearance = settings.object("appearanceSetting")
    isSimpleMode = appearance["isSimpleMode"]?.boolValue ?? false
    isLeftRight = appearance["isLeftRight"]?.boolValue ?? false
    isDefaultIcon = appearance["isDefaultIcon"]?.boolValue ?? false
    isShowIcon = appearance["isShowIcon"]?.boolValue ?? true
    iconFit =
      ImageFitMode(rawValue: appearance.string("iconFit"))?.resourceOverride
      ?? .contain
    isIconColor = appearance["isIconColor"]?.boolValue ?? false
    isSimpleReicon = appearance["isSimpleReicon"]?.boolValue ?? true
    isSimpleShowRemark = appearance["isSimpleShowRemark"]?.boolValue ?? false
    isSubItemMenuFold = appearance["isSubItemMenuFold"]?.boolValue ?? true
    showFloatingRefreshButton =
      appearance["showFloatingRefreshButton"]?.boolValue ?? true
    showFloatingAddButton =
      appearance["showFloatingAddButton"]?.boolValue ?? true
    createItemPosition =
      CreateItemPosition(rawValue: appearance.string("createItemPosition")) ?? .bottom
    displayPreviewInWebPage =
      appearance["displayPreviewInWebPage"]?.boolValue ?? true
    invalidShareFakeNode = appearance["invalidShareFakeNode"]?.boolValue ?? false
    subProgressStyle =
      SubscriptionProgressStyle(rawValue: appearance.string("subProgressStyle")) ?? .hidden
    hidePublicLinkActionButton =
      appearance["hidePublicLinkActionButton"]?.boolValue ?? false
    editorGroupingMode =
      EditorGroupingMode(rawValue: appearance.string("editorGroupingMode")) ?? .editOnly
    editorCommonDisplayMode =
      EditorCommonDisplayMode(rawValue: appearance.string("editorCommonDisplayMode"))
      ?? ((appearance["isEditorCommon"]?.boolValue ?? true) ? .expanded : .hidden)
    actionButtonsDisplayMode =
      ActionButtonsDisplayMode(rawValue: appearance.string("actionButtonsDisplayMode"))
      ?? .responsive
    manualSubscriptionsDisplayMode =
      EditorSectionFoldMode(rawValue: appearance.string("manualSubscriptionsDisplayMode"))
      ?? .collapsed
    hidesGistEntry = appearance["istabBar"]?.boolValue ?? false
    hidesFilesEntry = appearance["istabBar2"]?.boolValue ?? false
    hidesShareEntry = appearance["istabBar3"]?.boolValue ?? false
    listPageViewMode =
      ListPageViewMode(rawValue: appearance.string("listPageViewMode")) ?? .singleColumn
    listPageViewModeInWideScreenNarrowMode =
      ListPageViewMode(
        rawValue: appearance.string("listPageViewModeInWideScreenNarrowMode")
      ) ?? .dualColumn
    useNarrowModeOnWideScreen =
      appearance["useNarrowModeOnWideScreen"]?.boolValue ?? false
  }

  var isGitHubValid: Bool {
    positiveNumber(githubAPITimeout)
      && positiveInteger(artifactSyncBatchSize)
      && validURLOrEmpty(githubApiURL)
      && (gistUpload != .age || !ageSecretKey.isEmpty)
  }

  var isRequestValid: Bool {
    positiveNumber(defaultTimeout)
      && positiveInteger(backendRequestConcurrency)
      && nonnegativeInteger(backendRequestConcurrencyWaitTime)
  }

  var isCacheValid: Bool {
    positiveNumber(cacheThreshold)
      && positiveNumber(resourceCacheTTL)
      && positiveNumber(headersCacheTTL)
      && positiveNumber(scriptCacheTTL)
      && nonnegativeNumber(logsMaxCount)
  }

  var githubPatch: [String: JSONValue] {
    [
      "syncPlatform": .string(syncPlatform),
      "githubUser": .string(githubUser),
      "gistToken": .string(gistToken),
      "gistUpload": .string(gistUpload.rawValue),
      "gistDownloadTokenStrategy": .string(gistDownloadTokenStrategy.rawValue),
      "age-secret-key": .string(ageSecretKey),
      "githubApiUrl": .string(githubApiURL),
      "githubApiTimeout": .string(githubAPITimeout),
      "artifactSyncBatchSize": .string(artifactSyncBatchSize),
      "githubProxy": .string(githubProxy),
      "githubProxyRegex": .string(githubProxyRegex),
    ]
  }

  var requestPatch: [String: JSONValue] {
    [
      "defaultProxy": .string(defaultProxy),
      "defaultUserAgent": .string(defaultUserAgent),
      "defaultFlowUserAgent": .string(defaultFlowUserAgent),
      "defaultTimeout": .string(defaultTimeout),
      "backendRequestConcurrency": .string(backendRequestConcurrency),
      "backendRequestConcurrencyWaitTime": .string(backendRequestConcurrencyWaitTime),
    ]
  }

  var cachePatch: [String: JSONValue] {
    [
      "cacheThreshold": .string(cacheThreshold),
      "resourceCacheTtl": .string(resourceCacheTTL),
      "headersCacheTtl": .string(headersCacheTTL),
      "scriptCacheTtl": .string(scriptCacheTTL),
      "logsMaxCount": .string(logsMaxCount),
    ]
  }

  var appearancePatch: [String: JSONValue] {
    [
      "appearanceSetting": .object([
        "isSimpleMode": .bool(isSimpleMode),
        "isLeftRight": .bool(isLeftRight),
        "isDefaultIcon": .bool(isDefaultIcon),
        "isShowIcon": .bool(isShowIcon),
        "iconFit": .string(iconFit.rawValue),
        "isIconColor": .bool(isIconColor),
        "isSimpleReicon": .bool(isSimpleReicon),
        "isSimpleShowRemark": .bool(isSimpleShowRemark),
        "isSubItemMenuFold": .bool(isSubItemMenuFold),
        "showFloatingRefreshButton": .bool(showFloatingRefreshButton),
        "showFloatingAddButton": .bool(showFloatingAddButton),
        "createItemPosition": .string(createItemPosition.rawValue),
        "displayPreviewInWebPage": .bool(displayPreviewInWebPage),
        "invalidShareFakeNode": .bool(invalidShareFakeNode),
        "subProgressStyle": .string(subProgressStyle.rawValue),
        "hidePublicLinkActionButton": .bool(hidePublicLinkActionButton),
        "editorGroupingMode": .string(editorGroupingMode.rawValue),
        "editorCommonDisplayMode": .string(editorCommonDisplayMode.rawValue),
        "isEditorCommon": .bool(editorCommonDisplayMode != .hidden),
        "actionButtonsDisplayMode": .string(actionButtonsDisplayMode.rawValue),
        "manualSubscriptionsDisplayMode": .string(manualSubscriptionsDisplayMode.rawValue),
        "istabBar": .bool(hidesGistEntry),
        "istabBar2": .bool(hidesFilesEntry),
        "istabBar3": .bool(hidesShareEntry),
        "listPageViewMode": .string(listPageViewMode.rawValue),
        "listPageViewModeInWideScreenNarrowMode": .string(
          listPageViewModeInWideScreenNarrowMode.rawValue
        ),
        "useNarrowModeOnWideScreen": .bool(useNarrowModeOnWideScreen),
      ])
    ]
  }

  private func positiveNumber(_ value: String) -> Bool {
    Double(value).map { $0 > 0 && $0.isFinite } ?? false
  }

  private func nonnegativeNumber(_ value: String) -> Bool {
    Double(value).map { $0 >= 0 && $0.isFinite } ?? false
  }

  private func positiveInteger(_ value: String) -> Bool {
    Int(value).map { $0 > 0 } ?? false
  }

  private func nonnegativeInteger(_ value: String) -> Bool {
    Int(value).map { $0 >= 0 } ?? false
  }

  private func validURLOrEmpty(_ value: String) -> Bool {
    value.isEmpty || URL(string: value)?.host != nil
  }
}

struct SettingsPatch: Encodable, Sendable {
  let values: [String: JSONValue]

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(values)
  }
}

extension String {
  fileprivate var nilIfEmpty: String? {
    isEmpty ? nil : self
  }
}

extension Dictionary where Key == String, Value == JSONValue {
  fileprivate func string(_ key: String) -> String {
    guard case .string(let value) = self[key] else { return "" }
    return value
  }
}
