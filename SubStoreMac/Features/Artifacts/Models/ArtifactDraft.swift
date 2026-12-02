import Foundation

struct ArtifactDraft: Equatable, Sendable {
  var originalName: String?
  var name = ""
  var displayName = ""
  var remark = ""
  var tags = ""
  var icon = ""
  var isIconColor = true
  var iconFit: ImageFitMode?
  var type = ArtifactSourceType.file
  var source = ""
  var platform = ArtifactPlatform.stash
  var sync = false
  var cron = ""
  var upload = true
  var includeUnsupportedProxy = false
  var prettyYaml = false
  var agePublicKey = ""

  init() {}

  init(artifact: Artifact) {
    originalName = artifact.name
    name = artifact.name
    displayName = artifact.displayName ?? artifact.legacyDisplayName ?? ""
    remark = artifact.remark ?? ""
    tags = artifact.tag?.joined(separator: ", ") ?? ""
    icon = artifact.icon ?? ""
    isIconColor = artifact.isIconColor != false
    iconFit = artifact.iconFit?.resourceOverride
    type = artifact.type ?? .unknown("")
    source = artifact.source ?? ""
    platform = artifact.platform ?? .stash
    sync = artifact.sync == true
    cron = artifact.cron ?? ""
    upload = artifact.upload != false
    includeUnsupportedProxy = artifact.includeUnsupportedProxy == true
    prettyYaml = artifact.prettyYaml == true
    agePublicKey = artifact.agePublicKey ?? ""
  }

  var normalizedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var normalizedTags: [String] {
    ResourceTags.parse(tags)
  }

  var isValid: Bool {
    guard
      !normalizedName.isEmpty,
      normalizedName != "UNTITLED",
      normalizedName != ".sub-store-placeholder",
      normalizedName.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
      !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      return false
    }
    return true
  }
}

struct ArtifactWriteRequest: Encodable, Sendable {
  let draft: ArtifactDraft

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: ArtifactCodingKey.self)
    try container.encode(draft.normalizedName, forKey: .init("name"))
    try container.encode(draft.displayName, forKey: .init("displayName"))
    try container.encode(draft.displayName, forKey: .init("display-name"))
    try container.encode(draft.remark, forKey: .init("remark"))
    try container.encode(draft.normalizedTags, forKey: .init("tag"))
    try container.encode(draft.icon, forKey: .init("icon"))
    try container.encode(draft.isIconColor, forKey: .init("isIconColor"))
    if let iconFit = draft.iconFit {
      try container.encode(iconFit, forKey: .init("iconFit"))
    } else if draft.originalName != nil {
      try container.encodeNil(forKey: .init("iconFit"))
    }
    try container.encode(draft.type, forKey: .init("type"))
    try container.encode(draft.source, forKey: .init("source"))
    try container.encode(draft.platform, forKey: .init("platform"))
    try container.encode(draft.sync, forKey: .init("sync"))
    try container.encode(
      draft.cron.trimmingCharacters(in: .whitespacesAndNewlines),
      forKey: .init("cron")
    )
    try container.encode(draft.upload, forKey: .init("upload"))
    try container.encode(
      draft.includeUnsupportedProxy,
      forKey: .init("includeUnsupportedProxy")
    )
    try container.encode(draft.prettyYaml, forKey: .init("prettyYaml"))
    let publicKey = draft.agePublicKey.trimmingCharacters(in: .whitespacesAndNewlines)
    if publicKey.isEmpty {
      if draft.originalName != nil {
        try container.encodeNil(forKey: .init("age-public-key"))
      }
    } else {
      try container.encode(publicKey, forKey: .init("age-public-key"))
    }
  }
}

private struct ArtifactCodingKey: CodingKey {
  let stringValue: String
  let intValue: Int? = nil

  init(_ stringValue: String) {
    self.stringValue = stringValue
  }

  init?(stringValue: String) {
    self.stringValue = stringValue
  }

  init?(intValue: Int) {
    return nil
  }
}
