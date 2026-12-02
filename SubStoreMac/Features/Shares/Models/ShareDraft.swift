import Foundation

struct ShareDraft: Equatable, Sendable {
  var originalToken: String?
  var originalType: ShareResourceType?
  var originalName: String?
  var type = ShareResourceType.subscription
  var sourceName = ""
  var displayName = ""
  var remark = ""
  var tags = ""
  var icon = ""
  var isIconColor = true
  var iconFit: ImageFitMode?
  var expirationMode = ShareExpirationMode.duration
  var expiresValue = "3"
  var expiresUnit = ShareExpirationUnit.day
  var exactDate = Date.now.addingTimeInterval(3 * 86_400)
  var count = "10"
  var usedCount = "0"
  var token = ""
  var agePublicKey = ""

  init() {}

  init(share: ShareRecord) {
    originalToken = share.token
    originalType = share.type
    originalName = share.name
    type = share.type
    sourceName = share.name
    displayName = share.displayName ?? ""
    remark = share.remark ?? ""
    tags = share.tag?.joined(separator: ", ") ?? ""
    icon = share.icon ?? ""
    isIconColor = share.isIconColor != false
    iconFit = share.iconFit?.resourceOverride
    expirationMode = share.effectiveExpirationMode
    token = share.token ?? ""
    agePublicKey = share.agePublicKey ?? ""
    count = share.count.map(String.init) ?? "10"
    usedCount = share.usedCount.map(String.init) ?? "0"
    exactDate = share.expirationDate ?? .now.addingTimeInterval(3 * 86_400)

    if let storedValue = share.expiresValue,
      let value = Double(storedValue),
      value > 0,
      let unit = share.expiresUnit
    {
      expiresValue = Self.numberString(value)
      expiresUnit = unit
    } else if let parsed = Self.parseDuration(share.expiresIn) {
      expiresValue = Self.numberString(parsed.value)
      expiresUnit = parsed.unit
    }
  }

  var normalizedSourceName: String {
    sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var normalizedToken: String {
    token.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var normalizedTags: [String] {
    ResourceTags.parse(tags)
  }

  var isValid: Bool {
    guard
      ShareResourceType.knownCases.contains(type),
      !normalizedSourceName.isEmpty,
      normalizedToken.count <= 100
    else {
      return false
    }

    switch expirationMode {
    case .forever:
      return true
    case .duration:
      guard let value = Double(expiresValue), value > 0, value.isFinite else { return false }
      return true
    case .dateTime:
      return ShareExpirationDateContract.milliseconds(for: exactDate) != nil
    case .count:
      guard
        let count = Int(count),
        let usedCount = Int(usedCount),
        count > 0,
        usedCount >= 0,
        usedCount <= count
      else {
        return false
      }
      return true
    case .unknown:
      return false
    }
  }

  var expiresIn: String? {
    guard expirationMode == .duration, let value = Double(expiresValue) else { return nil }
    return "\(Self.numberString(value * expiresUnit.dayMultiplier))d"
  }

  private static func parseDuration(
    _ value: String?
  ) -> (value: Double, unit: ShareExpirationUnit)? {
    guard let value else { return nil }
    let pattern = #"^([\d.]+)d$"#
    guard
      let expression = try? NSRegularExpression(pattern: pattern),
      let match = expression.firstMatch(
        in: value,
        range: NSRange(value.startIndex..<value.endIndex, in: value)
      ),
      let numberRange = Range(match.range(at: 1), in: value),
      let days = Double(value[numberRange]),
      days > 0
    else {
      return nil
    }

    for unit in [ShareExpirationUnit.year, .season, .month, .day]
    where days.truncatingRemainder(dividingBy: unit.dayMultiplier) == 0 {
      return (days / unit.dayMultiplier, unit)
    }
    return (days, .day)
  }

  private static func numberString(_ value: Double) -> String {
    value.rounded() == value ? String(Int(value)) : String(value)
  }
}

struct ShareCreateRequest: Encodable, Sendable {
  struct Payload: Encodable, Sendable {
    let type: ShareResourceType
    let name: String
    let displayName: String
    let remark: String
    let tag: [String]
    let icon: String?
    let isIconColor: Bool?
    let iconFit: ImageFitMode?
    let token: String?
    let agePublicKey: String?

    enum CodingKeys: String, CodingKey {
      case type, name, displayName, remark, tag, icon, isIconColor, iconFit, token
      case agePublicKey = "age-public-key"
    }
  }

  struct Options: Encodable, Sendable {
    let mode: String?
    let expiresIn: String?
    let expiresValue: String?
    let expiresUnit: ShareExpirationUnit?
    let exp: Int64?
    let count: Int?
    let usedCount: Int?
  }

  let payload: Payload
  let options: Options?

  init(draft: ShareDraft) {
    let icon = draft.icon.trimmingCharacters(in: .whitespacesAndNewlines)
    let token = draft.normalizedToken
    let agePublicKey = draft.agePublicKey.trimmingCharacters(in: .whitespacesAndNewlines)
    payload = Payload(
      type: draft.type,
      name: draft.normalizedSourceName,
      displayName: draft.displayName,
      remark: draft.remark,
      tag: draft.normalizedTags,
      icon: icon.isEmpty ? nil : icon,
      isIconColor: icon.isEmpty ? nil : draft.isIconColor,
      iconFit: draft.iconFit,
      token: token.isEmpty ? nil : token,
      agePublicKey: agePublicKey.isEmpty ? nil : agePublicKey
    )

    switch draft.expirationMode {
    case .forever:
      options = nil
    case .duration:
      options = Options(
        mode: "duration",
        expiresIn: draft.expiresIn,
        expiresValue: draft.expiresValue,
        expiresUnit: draft.expiresUnit,
        exp: nil,
        count: nil,
        usedCount: nil
      )
    case .dateTime:
      options = Options(
        mode: "datetime",
        expiresIn: nil,
        expiresValue: nil,
        expiresUnit: nil,
        exp: ShareExpirationDateContract.milliseconds(for: draft.exactDate),
        count: nil,
        usedCount: nil
      )
    case .count:
      options = Options(
        mode: "count",
        expiresIn: nil,
        expiresValue: nil,
        expiresUnit: nil,
        exp: nil,
        count: Int(draft.count),
        usedCount: Int(draft.usedCount)
      )
    case .unknown:
      options = nil
    }
  }
}
