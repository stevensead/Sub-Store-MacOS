import Foundation

struct IconLibraryItem: Identifiable, Equatable, Sendable {
  let name: String
  let url: String
  let systemImage: String?

  var id: String { "\(name)\u{0}\(url)" }
}

struct IconLibraryCollection: Equatable, Sendable {
  let name: String
  let description: String
  let icons: [IconLibraryItem]
}

struct IconCollectionOption: Codable, Equatable, Identifiable, Sendable {
  let name: String
  let url: String

  var id: String { url }

  static let defaults: [Self] = [
    .init(
      name: "Koolson/QureColor",
      url: "https://raw.githubusercontent.com/Koolson/Qure/master/Other/QureColor.json"
    ),
    .init(
      name: "xream/Qure Additions",
      url: "https://raw.githubusercontent.com/xream/Qure/refs/heads/master/xream/iconset.json"
    ),
    .init(
      name: "Orz-3/mini",
      url: "https://raw.githubusercontent.com/Orz-3/mini/master/mini.json"
    ),
    .init(
      name: "Orz-3/mini+",
      url: "https://raw.githubusercontent.com/Orz-3/mini/master/mini%2B.json"
    ),
    .init(
      name: "Orz-3/miniColor",
      url: "https://raw.githubusercontent.com/Orz-3/mini/master/miniColor.json"
    ),
    .init(
      name: "Orz-3/Color+",
      url: "https://raw.githubusercontent.com/Orz-3/mini/master/Color%2B.json"
    ),
    .init(
      name: "Twoandz9/TheMagic-Icons",
      url: "https://raw.githubusercontent.com/Twoandz9/TheMagic-Icons/main/TheRaw.json"
    ),
    .init(
      name: "cc63/ICON",
      url: "https://raw.githubusercontent.com/cc63/ICON/main/icons.json"
    ),
    .init(
      name: "lige47/QuanX-icon-rule",
      url: "https://raw.githubusercontent.com/lige47/QuanX-icon-rule/main/ligeicon.json"
    ),
    .init(
      name: "fmz200/wool_scripts",
      url: "https://raw.githubusercontent.com/fmz200/wool_scripts/main/icons/icons-all.json"
    ),
    .init(
      name: "luestr/IconResource",
      url: "https://raw.githubusercontent.com/luestr/IconResource/main/KeLee_icon.json"
    ),
    .init(
      name: "shindgew/WHATSINStash",
      url:
        "https://raw.githubusercontent.com/shindgew/WHATSINStash/refs/heads/main/icon/iconset.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(default)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/default.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(dark)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/dark.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(light)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/light.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(color)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/color.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(azure)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/azure.json"
    ),
    .init(
      name: "xream/Unofficial theSVG(gcp)",
      url:
        "https://raw.githubusercontent.com/xream/unofficial-thesvg-iconset/refs/heads/release/gcp.json"
    ),
  ]
}

struct GitHubProxyURLRewriter: Sendable {
  let proxyBase: String
  let pattern: String

  func rewrite(_ candidate: String) -> String {
    var normalizedProxy = proxyBase.trimmingCharacters(in: .whitespacesAndNewlines)
    while normalizedProxy.hasSuffix("/") {
      normalizedProxy.removeLast()
    }
    let normalizedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      Self.isHTTPURL(normalizedProxy),
      Self.isHTTPURL(candidate),
      !normalizedPattern.isEmpty,
      candidate != normalizedProxy,
      !candidate.hasPrefix("\(normalizedProxy)/"),
      let expression = try? NSRegularExpression(
        pattern: normalizedPattern,
        options: .caseInsensitive
      ),
      expression.firstMatch(
        in: candidate,
        range: NSRange(candidate.startIndex..., in: candidate)
      ) != nil
    else {
      return candidate
    }
    return "\(normalizedProxy)/\(candidate)"
  }

  static func isHTTPURL(_ value: String) -> Bool {
    guard
      let components = URLComponents(string: value),
      let scheme = components.scheme?.lowercased(),
      ["http", "https"].contains(scheme),
      components.host != nil
    else {
      return false
    }
    return true
  }
}

enum IconLibraryError: LocalizedError, Equatable {
  case invalidCollectionURL
  case invalidResponse
  case httpStatus(Int)
  case payloadTooLarge
  case invalidCollection
  case canceled
  case transport(String)

  var errorDescription: String? {
    switch self {
    case .invalidCollectionURL:
      L10n.tr("请输入正确的 HTTP／HTTPS 图标仓库地址")
    case .invalidResponse:
      L10n.tr("图标仓库返回了无效响应")
    case .httpStatus(let status):
      L10n.tr("图标仓库请求失败（HTTP %lld）", status)
    case .payloadTooLarge:
      L10n.tr("图标仓库数据超过 20 MB 安全上限")
    case .invalidCollection:
      L10n.tr("图标仓库缺少 icons 数组或图标链接")
    case .canceled:
      L10n.tr("图标加载已取消")
    case .transport(let message):
      L10n.tr("图标仓库连接失败：%@", message)
    }
  }
}
