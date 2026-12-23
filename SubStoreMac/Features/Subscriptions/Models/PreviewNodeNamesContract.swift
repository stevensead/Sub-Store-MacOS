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

  static var promptReference: String {
    [
      "async function operator(proxies, targetPlatform, context) {",
      "  // "
        + L10n.tr(
          "更多需求 可参考 https://raw.githubusercontent.com/sub-store-org/Sub-Store/refs/heads/master/scripts/demo.js"
        ),
      "  // " + L10n.tr("Sub-Store 脚本教程合集 https://telegram.me/zhetengsha/214"),
      "  return proxies.map(proxy => {",
      "    // " + L10n.tr("订阅名称"),
      "    const subName = proxy._subDisplayName || proxy._subName ",
      "",
      "    // " + L10n.tr("提取特征文本用于识别旗帜"),
      "    const geoStr = proxy.name.match(/\(L10n.tr("一段正则"))/)?.[1]",
      "",
      "    // " + L10n.tr("从特征文本得到旗帜，并替换掉部分平台无法显示的旗帜"),
      "    const flag = ProxyUtils.getFlag(geoStr).replace(/🇹🇼/g, '🇼🇸')",
      "    // " + L10n.tr("从特征文本得到 ISO 3166-1 alpha-2"),
      "    const iso = ProxyUtils.getISO(geoStr)",
      "",
      "    // " + L10n.tr("提取协议类型"),
      "    const type = proxy.type",
      "",
      "    // " + L10n.tr("组合赋值实现重命名"),
      "    proxy.name = `\u{24}{flag} \u{24}{iso} [\u{24}{type}] \u{24}{proxy.name}` ",
      "    return proxy;",
      "  });",
      "}",
    ].joined(separator: "\n")
  }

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
      L10n.tr("写一段 JavaScript 代码, 参考:"),
      "```",
      promptReference,
      "```",
      L10n.tr("以实现将"),
      "```",
      formattedInfos(infos),
      "```",
      L10n.tr("转换为"),
      "```",
      L10n.tr("[\"订阅名\"] \"国家地区 Emoji\" \"ISO 3166-1 alpha-2\" [\"协议类型\"] \"防重名序数\" "),
      "```",
      L10n.tr("的格式"),
      L10n.tr("写得更通用一些, 以适应其他新的节点名"),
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
