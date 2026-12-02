import Foundation

struct PreviewNodeInfo: Equatable, Sendable {
  let name: String
  let type: String
}

enum PreviewNodeNamesContract {
  private static let nodeArrayKeys = [
    "proxies", "proxy", "nodes", "servers", "outbounds", "original", "processed",
  ]
  private static let nodeHintKeys = Set([
    "server", "port", "type", "password", "uuid", "UUID", "addresses", "udp", "tfo",
    "skip-cert-verify",
  ])

  static let promptReference = [
    "async function operator(proxies, targetPlatform, context) {",
    "  // 更多需求 可参考 https://raw.githubusercontent.com/sub-store-org/Sub-Store/refs/heads/master/scripts/demo.js",
    "  // Sub-Store 脚本教程合集 https://telegram.me/zhetengsha/214",
    "  return proxies.map(proxy => {",
    "    // 订阅名称",
    "    const subName = proxy._subDisplayName || proxy._subName ",
    "",
    "    // 提取特征文本用于识别旗帜",
    "    const geoStr = proxy.name.match(/一段正则/)?.[1]",
    "",
    "    // 从特征文本得到旗帜，并替换掉部分平台无法显示的旗帜",
    "    const flag = ProxyUtils.getFlag(geoStr).replace(/🇹🇼/g, '🇼🇸')",
    "    // 从特征文本得到 ISO 3166-1 alpha-2",
    "    const iso = ProxyUtils.getISO(geoStr)",
    "",
    "    // 提取协议类型",
    "    const type = proxy.type",
    "",
    "    // 组合赋值实现重命名",
    "    proxy.name = `\u{24}{flag} \u{24}{iso} [\u{24}{type}] \u{24}{proxy.name}` ",
    "    return proxy;",
    "  });",
    "}",
  ].joined(separator: "\n")

  static func extract(from value: JSONValue) -> [PreviewNodeInfo] {
    var result: [PreviewNodeInfo] = []
    collect(value, into: &result, depth: 0)
    return result
  }

  static func formattedNames(_ infos: [PreviewNodeInfo]) -> String {
    infos.map(\.name).joined(separator: "\n")
  }

  static func formattedInfos(_ infos: [PreviewNodeInfo]) -> String {
    infos.map { info in
      "{ \"name\": \(jsonString(info.name)), \"type\": \(jsonString(info.type)) }"
    }
    .joined(separator: "\n")
  }

  static func prompt(for infos: [PreviewNodeInfo]) -> String {
    [
      "写一段 JavaScript 代码, 参考:",
      "```",
      promptReference,
      "```",
      "以实现将",
      "```",
      formattedInfos(infos),
      "```",
      "转换为",
      "```",
      "[\"订阅名\"] \"国家地区 Emoji\" \"ISO 3166-1 alpha-2\" [\"协议类型\"] \"防重名序数\" ",
      "```",
      "的格式",
      "写得更通用一些, 以适应其他新的节点名",
    ].joined(separator: "\n")
  }

  private static func collect(
    _ value: JSONValue,
    into result: inout [PreviewNodeInfo],
    depth: Int
  ) {
    guard depth <= 8 else { return }
    switch value {
    case .string(let string):
      guard
        let data = string.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
        let parsed = try? JSONDecoder().decode(JSONValue.self, from: data),
        parsed != value
      else { return }
      collect(parsed, into: &result, depth: depth + 1)
    case .array(let values):
      for value in values {
        if case .object(let object) = value,
          let info = nodeInfo(from: object, allowsTag: true)
        {
          result.append(info)
        } else {
          collect(value, into: &result, depth: depth + 1)
        }
      }
    case .object(let object):
      if isNodeLike(object), let info = nodeInfo(from: object, allowsTag: false) {
        result.append(info)
        return
      }
      for key in nodeArrayKeys {
        if let nested = object[key] {
          collect(nested, into: &result, depth: depth + 1)
        }
      }
    case .number, .bool, .null:
      return
    }
  }

  private static func nodeInfo(
    from object: [String: JSONValue],
    allowsTag: Bool
  ) -> PreviewNodeInfo? {
    let rawName =
      string(object["name"])
      ?? (allowsTag ? string(object["tag"]) : nil)
    guard let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
      return nil
    }
    return PreviewNodeInfo(
      name: name,
      type: string(object["type"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    )
  }

  private static func isNodeLike(_ object: [String: JSONValue]) -> Bool {
    guard nodeInfo(from: object, allowsTag: false) != nil else { return false }
    return object.keys.contains { nodeHintKeys.contains($0) }
  }

  private static func string(_ value: JSONValue?) -> String? {
    guard case .string(let string) = value else { return nil }
    return string
  }

  private static func jsonString(_ value: String) -> String {
    guard
      let data = try? JSONEncoder().encode(value),
      let encoded = String(data: data, encoding: .utf8)
    else { return "\"\"" }
    return encoded
  }
}
