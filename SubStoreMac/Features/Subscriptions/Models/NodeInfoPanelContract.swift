import Foundation

struct NodeInfoPanelRow: Equatable, Sendable {
  let key: String
  let value: JSONValue
}

enum NodeInfoPanelContract {
  private static let reservedNodeKeys = Set(["id", "type", "name"])
  private static let summarizedNetworkKeys = Set([
    "query", "country", "city", "isp", "org", "timezone", "lon", "lat",
  ])

  static func nodeRows(from node: JSONValue) -> [NodeInfoPanelRow] {
    guard case .object(let object) = node else { return [] }

    return
      object
      .filter { !reservedNodeKeys.contains($0.key) }
      .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
      .map { NodeInfoPanelRow(key: $0.key, value: $0.value) }
  }

  static func networkRows(from info: JSONValue) -> [NodeInfoPanelRow] {
    guard case .object(let object) = info else { return [] }

    var rows: [NodeInfoPanelRow] = []
    append(object["query"], key: "IP", to: &rows)
    if let region = region(country: object["country"], city: object["city"]) {
      rows.append(NodeInfoPanelRow(key: L10n.tr("地区"), value: .string(region)))
    }
    append(object["isp"], key: "ISP", to: &rows)
    append(object["org"], key: L10n.tr("组织"), to: &rows)
    append(object["timezone"], key: L10n.tr("时区"), to: &rows)
    if let location = location(longitude: object["lon"], latitude: object["lat"]) {
      rows.append(NodeInfoPanelRow(key: L10n.tr("经纬度"), value: .string(location)))
    }

    rows.append(
      contentsOf:
        object
        .filter { !summarizedNetworkKeys.contains($0.key) }
        .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        .map { NodeInfoPanelRow(key: $0.key, value: $0.value) }
    )
    return rows
  }

  static func formatted(_ value: JSONValue, pretty: Bool) -> String {
    let encoder = JSONEncoder()

    encoder.outputFormatting =
      pretty
      ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      : [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(value) else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }

  static func displayText(for value: JSONValue) -> String {
    switch value {
    case .string(let string): return string
    default: return formatted(value, pretty: false)
    }
  }

  static func filteredJSON(for node: JSONValue, query: String) -> String {
    let json = formatted(node, pretty: true)
    let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedQuery.isEmpty else { return json }

    return
      json
      .split(separator: "\n", omittingEmptySubsequences: false)
      .filter { $0.localizedCaseInsensitiveContains(normalizedQuery) }
      .joined(separator: "\n")
  }

  private static func append(
    _ value: JSONValue?,
    key: String,
    to rows: inout [NodeInfoPanelRow]
  ) {
    guard let value, value != .null else { return }
    rows.append(NodeInfoPanelRow(key: key, value: value))
  }

  private static func region(country: JSONValue?, city: JSONValue?) -> String? {
    let country = scalarText(country)
    let city = scalarText(city)
    switch (country, city) {
    case (nil, nil): return nil
    case (let country?, nil): return country
    case (nil, let city?): return city
    case (let country?, let city?):
      return country == city ? city : "\(country) - \(city)"
    }
  }

  private static func location(longitude: JSONValue?, latitude: JSONValue?) -> String? {
    let longitude = scalarText(longitude)
    let latitude = scalarText(latitude)
    guard longitude != nil || latitude != nil else { return nil }

    return [
      longitude.map { "lon \($0)" },
      latitude.map { "lat \($0)" },
    ]
    .compactMap { $0 }
    .joined(separator: " - ")
  }

  private static func scalarText(_ value: JSONValue?) -> String? {
    guard let value, value != .null else { return nil }
    return displayText(for: value)
  }
}
