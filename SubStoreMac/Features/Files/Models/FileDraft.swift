import Foundation

struct FileDraft: Equatable, Sendable {
  var originalName: String?
  var kind: FileKind
  var name = ""
  var displayName = ""
  var remark = ""
  var tags = ""
  var icon = ""
  var isIconColor = true
  var iconFit: ImageFitMode?
  var downloadEnabled = false
  var source = SubscriptionSource.local
  var sourceType = FileSourceType.collection
  var sourceName = "" {
    didSet {
      if kind == .mihomo, sourceType == .subscription || sourceType == .collection {
        cachedMihomoSourceNames[sourceType] = sourceName
      }
    }
  }
  var mode = "config"
  var includeUnsupportedProxy = false
  var produceType = ""
  var url = ""
  var content = ""
  var userAgent = ""
  var proxy = ""
  var mergeSources = ""
  var subscriptionInfoURL = ""
  var subscriptionInfoUserAgent = ""
  var agePublicKey = ""
  var failureMode = "disabled"
  var editorLanguage = EditorLanguage.auto
  var processes: [SubscriptionProcess] = []
  var preservedFields: [String: JSONValue] = [:]

  /// 按 Mihomo 来源类型在内存中暂存已选 `sourceName`（严格对齐 v2.34.6 `fdea554`），不参与持久化与脏状态比较。
  private var cachedMihomoSourceNames: [FileSourceType: String] = [:]

  init(kind: FileKind) {
    self.kind = kind
    if kind == .regular {
      sourceType = .local
    }
  }

  init(file: FileDefinition) {
    originalName = file.name
    kind = file.normalizedType
    name = file.name
    displayName = file.displayName ?? ""
    remark = file.remark ?? ""
    tags = file.tag?.joined(separator: ", ") ?? ""
    icon = file.icon ?? ""
    isIconColor = file.isIconColor != false
    iconFit = file.iconFit?.resourceOverride
    downloadEnabled = file.download?.boolValue == true
    source = SubscriptionSource(rawValue: file.source ?? "") ?? .local
    let resolvedSourceType =
      FileSourceType(rawValue: file.sourceType ?? "")
      ?? (kind == .regular ? .local : .collection)
    sourceType = resolvedSourceType
    let resolvedSourceName = file.sourceName ?? ""
    sourceName = resolvedSourceName
    if kind == .mihomo,
      resolvedSourceType == .subscription || resolvedSourceType == .collection,
      !resolvedSourceName.isEmpty
    {
      cachedMihomoSourceNames[resolvedSourceType] = resolvedSourceName
    }
    mode = file.mode ?? "config"
    includeUnsupportedProxy = file.includeUnsupportedProxy == true
    produceType = file.produceType ?? ""
    url = file.url ?? ""
    content = file.content ?? ""
    userAgent = file.userAgent ?? ""
    proxy = file.proxy ?? ""
    mergeSources = file.mergeSources ?? ""
    subscriptionInfoURL = file.subscriptionInfoURL ?? ""
    subscriptionInfoUserAgent = file.subscriptionInfoUserAgent ?? ""
    agePublicKey = file.agePublicKey ?? ""
    editorLanguage = EditorLanguage(rawValue: file.editorLanguage ?? "") ?? .auto
    processes = (file.process ?? []).filter { $0.type != "Quick Setting Operator" }
    switch file.ignoreFailedRemoteFile {
    case .string(let value): failureMode = value
    case .bool(true): failureMode = "quiet"
    default: failureMode = "disabled"
    }
    preservedFields = file.preservedFields
  }

  /// 切换 Mihomo 来源类型时按来源类型暂存/恢复 `sourceName`，来回切换不丢已选名称。
  mutating func selectMihomoSourceType(_ newType: FileSourceType) {
    guard newType != sourceType else { return }
    if sourceType == .subscription || sourceType == .collection {
      cachedMihomoSourceNames[sourceType] = sourceName
    }
    sourceType = newType
    if newType == .subscription || newType == .collection {
      sourceName = cachedMihomoSourceNames[newType] ?? ""
    } else {
      sourceName = ""
    }
  }

  var normalizedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var normalizedTags: [String] {
    ResourceTags.parse(tags)
  }

  var isValid: Bool {
    guard !normalizedName.isEmpty, !normalizedName.contains("/") else { return false }
    if kind == .regular, source == .remote { return !url.isEmpty }
    if kind == .mihomo {
      if [.subscription, .collection].contains(sourceType) {
        return !sourceName.isEmpty
      }
      if sourceType == .remote { return !url.isEmpty }
    }
    return true
  }

  var effectiveSource: SubscriptionSource {
    if kind == .regular { return source }
    return sourceType == .remote ? .remote : .local
  }

  static func == (lhs: FileDraft, rhs: FileDraft) -> Bool {
    lhs.originalName == rhs.originalName
      && lhs.kind == rhs.kind
      && lhs.name == rhs.name
      && lhs.displayName == rhs.displayName
      && lhs.remark == rhs.remark
      && lhs.tags == rhs.tags
      && lhs.icon == rhs.icon
      && lhs.isIconColor == rhs.isIconColor
      && lhs.iconFit == rhs.iconFit
      && lhs.downloadEnabled == rhs.downloadEnabled
      && lhs.source == rhs.source
      && lhs.sourceType == rhs.sourceType
      && lhs.sourceName == rhs.sourceName
      && lhs.mode == rhs.mode
      && lhs.includeUnsupportedProxy == rhs.includeUnsupportedProxy
      && lhs.produceType == rhs.produceType
      && lhs.url == rhs.url
      && lhs.content == rhs.content
      && lhs.userAgent == rhs.userAgent
      && lhs.proxy == rhs.proxy
      && lhs.mergeSources == rhs.mergeSources
      && lhs.subscriptionInfoURL == rhs.subscriptionInfoURL
      && lhs.subscriptionInfoUserAgent == rhs.subscriptionInfoUserAgent
      && lhs.agePublicKey == rhs.agePublicKey
      && lhs.failureMode == rhs.failureMode
      && lhs.editorLanguage == rhs.editorLanguage
      && lhs.processes == rhs.processes
      && lhs.preservedFields == rhs.preservedFields
  }
}

struct FileWriteRequest: Encodable, Sendable {
  let draft: FileDraft

  func encode(to encoder: Encoder) throws {
    if !draft.preservedFields.isEmpty {
      var dynamicContainer = encoder.container(keyedBy: FileWriteDynamicKey.self)
      for (key, value) in draft.preservedFields {
        try dynamicContainer.encode(value, forKey: FileWriteDynamicKey(key))
      }
    }
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(draft.normalizedName, forKey: .name)
    try container.encode(draft.displayName, forKey: .displayName)
    try container.encode(draft.remark, forKey: .remark)
    try container.encode(draft.kind.rawValue, forKey: .type)
    try container.encode(draft.effectiveSource.rawValue, forKey: .source)
    try container.encode(draft.content, forKey: .content)
    try container.encode(draft.url, forKey: .url)
    try container.encode(draft.userAgent, forKey: .userAgent)
    try container.encode(draft.proxy, forKey: .proxy)
    try container.encode(draft.mergeSources, forKey: .mergeSources)
    try container.encode(draft.subscriptionInfoURL, forKey: .subscriptionInfoURL)
    try container.encode(draft.subscriptionInfoUserAgent, forKey: .subscriptionInfoUserAgent)
    try container.encode(draft.downloadEnabled, forKey: .download)
    try container.encode(draft.normalizedTags, forKey: .tag)
    try container.encode(draft.icon, forKey: .icon)
    try container.encode(draft.isIconColor, forKey: .isIconColor)
    if let iconFit = draft.iconFit {
      try container.encode(iconFit, forKey: .iconFit)
    } else if draft.originalName != nil {
      try container.encodeNil(forKey: .iconFit)
    }
    try container.encode(draft.editorLanguage.rawValue, forKey: .editorLanguage)
    if draft.kind == .mihomo {
      try container.encode(draft.sourceType.rawValue, forKey: .sourceType)
      try container.encode(draft.sourceName, forKey: .sourceName)
      try container.encode(draft.mode, forKey: .mode)
      try container.encode(draft.includeUnsupportedProxy, forKey: .includeUnsupportedProxy)
      let trimmedProduceType = draft.produceType.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmedProduceType.isEmpty {
        try container.encode(trimmedProduceType, forKey: .produceType)
      }
    }
    let failureMode: JSONValue =
      draft.failureMode == "disabled"
      ? .bool(false)
      : .string(draft.failureMode)
    try container.encode(failureMode, forKey: .ignoreFailedRemoteFile)
    if draft.agePublicKey.isEmpty {
      if draft.originalName != nil {
        try container.encodeNil(forKey: .agePublicKey)
      }
    } else {
      try container.encode(draft.agePublicKey, forKey: .agePublicKey)
    }
    let sanitizedProcesses = draft.processes.filter { $0.type != "Quick Setting Operator" }
    let allowedProcesses =
      draft.kind == .mihomo
      ? sanitizedProcesses
      : sanitizedProcesses.filter { $0.type != "Add Proxies From Subscription Operator" }
    try container.encode(allowedProcesses, forKey: .process)
  }

  enum CodingKeys: String, CodingKey {
    case name, displayName, remark, type, source, content, url, proxy, mergeSources
    case download, process, tag, icon, isIconColor, iconFit, editorLanguage
    case sourceType, sourceName, mode, includeUnsupportedProxy, produceType
    case userAgent = "ua"
    case subscriptionInfoURL = "subInfoUrl"
    case subscriptionInfoUserAgent = "subInfoUserAgent"
    case ignoreFailedRemoteFile
    case agePublicKey = "age-public-key"
  }
}

private struct FileWriteDynamicKey: CodingKey {
  let stringValue: String
  let intValue: Int?

  init(_ string: String) {
    stringValue = string
    intValue = nil
  }

  init?(stringValue: String) {
    self.stringValue = stringValue
    intValue = nil
  }

  init?(intValue: Int) {
    stringValue = "\(intValue)"
    self.intValue = intValue
  }
}
