import Foundation

enum SubscriptionResourceKind: String, CaseIterable, Identifiable, Sendable {
  case subscription
  case collection

  var id: Self { self }

  var title: String {
    switch self {
    case .subscription: L10n.tr("单条订阅")
    case .collection: L10n.tr("组合订阅")
    }
  }

  var icon: String {
    switch self {
    case .subscription: "link"
    case .collection: "atom"
    }
  }
}

enum SubscriptionDraftValidationIssue: Equatable, Sendable {
  case emptyName
  case invalidName
  case duplicateName
  case emptyRemoteURL
  case invalidRemoteURL

  var message: String {
    switch self {
    case .emptyName:
      L10n.tr("请输入订阅名称")
    case .invalidName:
      L10n.tr("名称不能为 UNTITLED，也不能包含斜杠")
    case .duplicateName:
      L10n.tr("名称已被其他订阅或组合订阅使用")
    case .emptyRemoteURL:
      L10n.tr("请输入远程订阅链接")
    case .invalidRemoteURL:
      L10n.tr("远程订阅链接必须是 HTTP／HTTPS 地址或以斜杠开头的后端路径；多条链接请每行填写一条")
    }
  }

  var belongsToContent: Bool {
    switch self {
    case .emptyRemoteURL, .invalidRemoteURL:
      true
    case .emptyName, .invalidName, .duplicateName:
      false
    }
  }
}

struct SubscriptionDraft: Equatable, Sendable {
  var originalName: String?
  var kind: SubscriptionResourceKind
  var name = ""
  var displayName = ""
  var remark = ""
  var tags = ""
  var icon = ""
  var isIconColor = true
  var iconFit: ImageFitMode?
  var source = SubscriptionSource.remote
  var url = ""
  var content = ""
  var passThroughUA = false
  var userAgent = ""
  var subUserinfo = ""
  var proxy = ""
  var mergeSources = ""
  var agePublicKey = ""
  var ignoreFailedRemoteSub = "disabled"
  var subscriptions: [String] = []
  var subscriptionTags = ""
  var firstSubFlow = true
  var quickSetting = QuickSettingDraft()
  var processes: [SubscriptionProcess] = []
  var preservedFields: [String: JSONValue] = [:]

  init(kind: SubscriptionResourceKind, source: SubscriptionSource = .remote) {
    self.kind = kind
    self.source = source
  }

  init(subscription: Subscription) {
    originalName = subscription.name
    kind = .subscription
    name = subscription.name
    displayName = subscription.displayName ?? ""
    remark = subscription.remark ?? ""
    tags = Self.join(subscription.tag)
    icon = subscription.icon ?? ""
    isIconColor = subscription.isIconColor != false
    iconFit = subscription.iconFit?.resourceOverride
    source = subscription.source
    url = subscription.url ?? ""
    content = subscription.content ?? ""
    passThroughUA = subscription.passThroughUA == true
    userAgent = subscription.ua ?? ""
    subUserinfo = subscription.subUserinfo ?? ""
    proxy = subscription.proxy ?? ""
    mergeSources = subscription.mergeSources ?? ""
    agePublicKey = subscription.agePublicKey ?? ""
    switch subscription.ignoreFailedRemoteSub {
    case .string(let value):
      ignoreFailedRemoteSub = value
    case .bool(true):
      ignoreFailedRemoteSub = "quiet"
    default:
      ignoreFailedRemoteSub = "disabled"
    }
    let extracted = QuickSettingContract.extract(from: subscription.process)
    quickSetting = extracted.quickSetting
    processes = extracted.remainingProcesses
    preservedFields = subscription.preservedFields
  }

  init(collection: Collection) {
    originalName = collection.name
    kind = .collection
    name = collection.name
    displayName = collection.displayName ?? ""
    remark = collection.remark ?? ""
    tags = Self.join(collection.tag)
    icon = collection.icon ?? ""
    isIconColor = collection.isIconColor != false
    iconFit = collection.iconFit?.resourceOverride
    subUserinfo = collection.subUserinfo ?? ""
    proxy = collection.proxy ?? ""
    agePublicKey = collection.agePublicKey ?? ""
    subscriptions = collection.subscriptions
    subscriptionTags = Self.join(collection.subscriptionTags)
    firstSubFlow = collection.firstSubFlow != false
    let extracted = QuickSettingContract.extract(from: collection.process)
    quickSetting = extracted.quickSetting
    processes = extracted.remainingProcesses
    preservedFields = collection.preservedFields
  }

  var normalizedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var validationIssue: SubscriptionDraftValidationIssue? {
    guard !normalizedName.isEmpty else { return .emptyName }
    guard normalizedName != "UNTITLED", !normalizedName.contains("/") else {
      return .invalidName
    }
    guard kind == .subscription, source == .remote else { return nil }

    let links = url.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    guard !links.isEmpty else { return .emptyRemoteURL }
    guard links.allSatisfy(Self.isValidRemoteLink) else { return .invalidRemoteURL }
    return nil
  }

  var isValid: Bool {
    validationIssue == nil
  }

  var normalizedTags: [String] {
    ResourceTags.parse(tags)
  }

  var normalizedSubscriptionTags: [String] {
    ResourceTags.parse(subscriptionTags)
  }

  private static func join(_ values: [String]?) -> String {
    values?.joined(separator: ", ") ?? ""
  }

  private static func isValidRemoteLink(_ value: String) -> Bool {
    if value.hasPrefix("/") {
      return value.dropFirst().isEmpty == false
    }
    guard !value.contains(where: \.isWhitespace),
      let components = URLComponents(string: value),
      components.scheme == "http" || components.scheme == "https"
    else {
      return false
    }
    return components.host?.isEmpty == false
  }
}

struct SubscriptionCreateRequest: Encodable, Sendable {
  let draft: SubscriptionDraft

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: DynamicCodingKey.self)
    try encodePreservedFields(to: &container)
    try container.encode(draft.normalizedName, forKey: .init("name"))
    try encodeShared(to: &container)
    try container.encode(draft.source, forKey: .init("source"))
    try container.encode(draft.url, forKey: .init("url"))
    try container.encode(draft.content, forKey: .init("content"))
    try container.encode(draft.passThroughUA, forKey: .init("passThroughUA"))
    try container.encode(draft.userAgent, forKey: .init("ua"))
    try container.encode(draft.mergeSources, forKey: .init("mergeSources"))
    try container.encode(failureMode, forKey: .init("ignoreFailedRemoteSub"))
    try container.encode(
      [QuickSettingContract.makeProcess(from: draft.quickSetting)] + draft.processes,
      forKey: .init("process")
    )
  }

  private var failureMode: JSONValue {
    draft.ignoreFailedRemoteSub == "disabled"
      ? .bool(false)
      : .string(draft.ignoreFailedRemoteSub)
  }

  fileprivate func encodePreservedFields(
    to container: inout KeyedEncodingContainer<DynamicCodingKey>
  ) throws {
    for (key, value) in draft.preservedFields {
      try container.encode(value, forKey: .init(key))
    }
  }

  fileprivate func encodeShared(
    to container: inout KeyedEncodingContainer<DynamicCodingKey>,
    clearingEmptyValues: Bool = false
  ) throws {
    try container.encode(draft.displayName, forKey: .init("displayName"))
    try container.encode(draft.remark, forKey: .init("remark"))
    try container.encode(draft.normalizedTags, forKey: .init("tag"))
    try container.encode(draft.icon, forKey: .init("icon"))
    try container.encode(draft.isIconColor, forKey: .init("isIconColor"))
    if let iconFit = draft.iconFit {
      try container.encode(iconFit, forKey: .init("iconFit"))
    } else if clearingEmptyValues {
      try container.encodeNil(forKey: .init("iconFit"))
    }
    try container.encode(draft.subUserinfo, forKey: .init("subUserinfo"))
    try container.encode(draft.proxy, forKey: .init("proxy"))
    if !draft.agePublicKey.isEmpty {
      try container.encode(draft.agePublicKey, forKey: .init("age-public-key"))
    } else if clearingEmptyValues {
      try container.encodeNil(forKey: .init("age-public-key"))
    }
  }
}

struct SubscriptionPatchRequest: Encodable, Sendable {
  let draft: SubscriptionDraft

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: DynamicCodingKey.self)
    try SubscriptionCreateRequest(draft: draft).encodePreservedFields(to: &container)
    try container.encode(draft.normalizedName, forKey: .init("name"))
    try SubscriptionCreateRequest(draft: draft).encodeShared(
      to: &container,
      clearingEmptyValues: true
    )
    try container.encode(draft.source, forKey: .init("source"))
    try container.encode(draft.url, forKey: .init("url"))
    try container.encode(draft.content, forKey: .init("content"))
    try container.encode(draft.passThroughUA, forKey: .init("passThroughUA"))
    try container.encode(draft.userAgent, forKey: .init("ua"))
    try container.encode(draft.mergeSources, forKey: .init("mergeSources"))
    let failureMode: JSONValue =
      draft.ignoreFailedRemoteSub == "disabled"
      ? .bool(false)
      : .string(draft.ignoreFailedRemoteSub)
    try container.encode(failureMode, forKey: .init("ignoreFailedRemoteSub"))
    try container.encode(
      [QuickSettingContract.makeProcess(from: draft.quickSetting)] + draft.processes,
      forKey: .init("process")
    )
  }
}

struct CollectionCreateRequest: Encodable, Sendable {
  let draft: SubscriptionDraft

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: DynamicCodingKey.self)
    try SubscriptionCreateRequest(draft: draft).encodePreservedFields(to: &container)
    try container.encode(draft.normalizedName, forKey: .init("name"))
    try SubscriptionCreateRequest(draft: draft).encodeShared(to: &container)
    try container.encode(draft.subscriptions, forKey: .init("subscriptions"))
    try container.encode(
      draft.normalizedSubscriptionTags,
      forKey: .init("subscriptionTags")
    )
    try container.encode(draft.firstSubFlow, forKey: .init("firstSubFlow"))
    try container.encode(
      [QuickSettingContract.makeProcess(from: draft.quickSetting)] + draft.processes,
      forKey: .init("process")
    )
  }
}

struct CollectionPatchRequest: Encodable, Sendable {
  let draft: SubscriptionDraft

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: DynamicCodingKey.self)
    try SubscriptionCreateRequest(draft: draft).encodePreservedFields(to: &container)
    try container.encode(draft.normalizedName, forKey: .init("name"))
    try SubscriptionCreateRequest(draft: draft).encodeShared(
      to: &container,
      clearingEmptyValues: true
    )
    try container.encode(draft.subscriptions, forKey: .init("subscriptions"))
    try container.encode(
      draft.normalizedSubscriptionTags,
      forKey: .init("subscriptionTags")
    )
    try container.encode(draft.firstSubFlow, forKey: .init("firstSubFlow"))
    try container.encode(
      [QuickSettingContract.makeProcess(from: draft.quickSetting)] + draft.processes,
      forKey: .init("process")
    )
  }
}

private struct DynamicCodingKey: CodingKey {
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
