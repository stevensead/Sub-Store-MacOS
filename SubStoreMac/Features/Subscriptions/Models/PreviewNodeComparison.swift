import Foundation

struct PreviewNodeComparison: Equatable, Sendable {
  struct Pair: Identifiable, Equatable, Sendable {
    let index: Int
    let processed: JSONValue
    let original: JSONValue?

    var id: String { "pair-\(index)" }
  }

  struct FilteredNode: Identifiable, Equatable, Sendable {
    let index: Int
    let value: JSONValue

    var id: String { "filtered-\(index)" }
  }

  let pairs: [Pair]
  let filteredOriginal: [FilteredNode]
  let originalCount: Int
  let processedCount: Int

  init(result: SubscriptionPreviewResult) {
    let original = Self.nodes(from: result.original)
    let processed = Self.nodes(from: result.processed)
    var consumedOriginalIndices = Set<Int>()

    pairs = processed.enumerated().map { processedIndex, node in
      let originalIndex: Int?
      if let identity = Self.identity(of: node) {
        originalIndex = original.indices.first {
          !consumedOriginalIndices.contains($0)
            && Self.identity(of: original[$0]) == identity
        }
      } else if original.indices.contains(processedIndex) {
        originalIndex = processedIndex
      } else {
        originalIndex = nil
      }

      if let originalIndex {
        consumedOriginalIndices.insert(originalIndex)
      }
      return Pair(
        index: processedIndex,
        processed: node,
        original: originalIndex.map { original[$0] }
      )
    }

    filteredOriginal = original.enumerated().compactMap { index, node in
      consumedOriginalIndices.contains(index)
        ? nil : FilteredNode(index: index, value: node)
    }
    originalCount = original.count
    processedCount = processed.count
  }

  var remainSummary: String {
    guard processedCount > 0 else { return "0" }
    return filteredOriginal.isEmpty
      ? String(processedCount) : "\(processedCount) / \(totalCount)"
  }

  var filteredSummary: String {
    guard !filteredOriginal.isEmpty else { return "0" }
    return processedCount == 0
      ? String(filteredOriginal.count) : "\(filteredOriginal.count) / \(totalCount)"
  }

  private var totalCount: Int { processedCount + filteredOriginal.count }

  static func name(of node: JSONValue) -> String {
    stringValue(for: "name", in: node) ?? L10n.tr("未命名节点")
  }

  static func type(of node: JSONValue) -> String {
    stringValue(for: "type", in: node) ?? L10n.tr("未知协议")
  }

  static func endpoint(of node: JSONValue) -> String {
    guard case .object(let object) = node else { return "" }
    let host = normalizedEndpointPart(object["server"] ?? object["addresses"])
    let port = normalizedEndpointPart(object["port"] ?? object["local-port"])
    if !host.isEmpty, !port.isEmpty { return "\(host):\(port)" }
    return host.isEmpty ? port : host
  }

  static func flag(_ keys: [String], in node: JSONValue) -> Bool {
    guard case .object(let object) = node else { return false }
    return keys.contains { key in
      switch object[key] {
      case .bool(let value): value
      case .number(let value): value != 0
      case .string(let value): ["true", "1", "yes"].contains(value.lowercased())
      default: false
      }
    }
  }

  private static func nodes(from value: JSONValue) -> [JSONValue] {
    guard case .array(let values) = value else { return [] }
    return values
  }

  private static func identity(of node: JSONValue) -> String? {
    guard case .object(let object) = node, let value = object["id"] else { return nil }
    return normalizedEndpointPart(value).nilIfEmpty
  }

  private static func stringValue(for key: String, in node: JSONValue) -> String? {
    guard case .object(let object) = node, case .string(let value) = object[key] else {
      return nil
    }
    return value
  }

  private static func normalizedEndpointPart(_ value: JSONValue?) -> String {
    switch value {
    case .string(let value):
      value.trimmingCharacters(in: .whitespacesAndNewlines)
    case .number(let value):
      if value.isFinite,
        value.rounded() == value,
        value >= Double(Int64.min),
        value < Double(Int64.max)
      {
        String(Int64(value))
      } else {
        String(value)
      }
    case .array(let values):
      values.map { normalizedEndpointPart($0) }.filter { !$0.isEmpty }.joined(separator: ",")
    default:
      ""
    }
  }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
