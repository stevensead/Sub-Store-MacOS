import Foundation

/// 处理器分类（4 大分组，用于 `ProcessCatalogSheet` 分类呈现与图标语义着色）。
nonisolated enum ProcessCategory: String, CaseIterable, Identifiable, Sendable {
  case filter
  case sortAndRename
  case networkAndMerge
  case scriptAndResponse

  var id: String { rawValue }

  var title: String {
    switch self {
    case .filter: L10n.tr("筛选过滤")
    case .sortAndRename: L10n.tr("排序与重命名")
    case .networkAndMerge: L10n.tr("网络与节点合并")
    case .scriptAndResponse: L10n.tr("脚本与响应")
    }
  }
}

nonisolated struct ProcessDefinition: Identifiable, Sendable {
  let type: String
  let title: String
  let summary: String
  let category: ProcessCategory
  let systemImage: String
  let defaultArguments: JSONValue

  var id: String { type }

  func makeProcess() -> SubscriptionProcess {
    SubscriptionProcess(
      type: type,
      id: UUID().uuidString,
      customName: nil,
      args: defaultArguments,
      disabled: false
    )
  }

  static var all: [ProcessDefinition] {
    [
      .init(
        type: "Flag Operator",
        title: L10n.tr("旗帜操作"),
        summary: L10n.tr("添加、移除或替换节点旗帜"),
        category: .sortAndRename,
        systemImage: "flag",
        defaultArguments: .object(["mode": .string("add"), "tw": .string("cn")])
      ),
      .init(
        type: "Sort Operator",
        title: L10n.tr("节点排序"),
        summary: L10n.tr("按名称正序、逆序或随机排序"),
        category: .sortAndRename,
        systemImage: "arrow.up.arrow.down",
        defaultArguments: .string("asc")
      ),
      .init(
        type: "Resolve Domain Operator",
        title: L10n.tr("域名解析"),
        summary: L10n.tr("通过指定 DNS 提供商解析节点域名"),
        category: .networkAndMerge,
        systemImage: "network",
        defaultArguments: .object([
          "provider": .string("Custom"),
          "type": .string("IPv4"),
          "filter": .string("disabled"),
          "cache": .string("enabled"),
        ])
      ),
      .init(
        type: "Region Filter",
        title: L10n.tr("区域过滤"),
        summary: L10n.tr("按国家或区域保留、过滤节点"),
        category: .filter,
        systemImage: "globe.asia.australia",
        defaultArguments: .object(["keep": .bool(true), "value": .array([])])
      ),
      .init(
        type: "Type Filter",
        title: L10n.tr("协议过滤"),
        summary: L10n.tr("按代理协议保留、过滤节点"),
        category: .filter,
        systemImage: "line.3.horizontal.decrease.circle",
        defaultArguments: .object(["keep": .bool(true), "value": .array([])])
      ),
      .init(
        type: "Regex Filter",
        title: L10n.tr("正则过滤"),
        summary: L10n.tr("按节点名称正则表达式过滤"),
        category: .filter,
        systemImage: "text.magnifyingglass",
        defaultArguments: .object(["keep": .bool(true), "regex": .array([])])
      ),
      .init(
        type: "Regex Sort Operator",
        title: L10n.tr("正则排序"),
        summary: L10n.tr("按正则表达式优先级排序"),
        category: .sortAndRename,
        systemImage: "list.number",
        defaultArguments: .object(["order": .string("asc"), "expressions": .array([])])
      ),
      .init(
        type: "Regex Delete Operator",
        title: L10n.tr("正则删除"),
        summary: L10n.tr("删除节点名称中的匹配字段"),
        category: .sortAndRename,
        systemImage: "scissors",
        defaultArguments: .array([])
      ),
      .init(
        type: "Regex Rename Operator",
        title: L10n.tr("正则重命名"),
        summary: L10n.tr("使用正则表达式替换节点名称"),
        category: .sortAndRename,
        systemImage: "character.cursor.ibeam",
        defaultArguments: .array([])
      ),
      .init(
        type: "Handle Duplicate Operator",
        title: L10n.tr("节点去重"),
        summary: L10n.tr("删除重复节点或为重名节点添加序号"),
        category: .sortAndRename,
        systemImage: "square.on.square.dashed",
        defaultArguments: .object([
          "action": .string("rename"),
          "link": .string("-"),
          "position": .string("back"),
          "template": .string("0 1 2 3 4 5 6 7 8 9"),
          "field": .array([.string("name")]),
        ])
      ),
      .init(
        type: "Script Filter",
        title: L10n.tr("脚本过滤"),
        summary: L10n.tr("使用 JavaScript 过滤节点"),
        category: .filter,
        systemImage: "curlybraces.square",
        defaultArguments: .object(["content": .string(""), "mode": .string("link")])
      ),
      .init(
        type: "Script Operator",
        title: L10n.tr("脚本操作"),
        summary: L10n.tr("使用 JavaScript 修改节点"),
        category: .scriptAndResponse,
        systemImage: "curlybraces",
        defaultArguments: .object(["content": .string(""), "mode": .string("link")])
      ),
      .init(
        type: "Response Transformer",
        title: L10n.tr("修改响应"),
        summary: L10n.tr("修改下载响应状态、响应头或正文"),
        category: .scriptAndResponse,
        systemImage: "arrow.left.arrow.right.square",
        defaultArguments: .object(["content": .string(""), "mode": .string("link")])
      ),
      .init(
        type: "Add Proxies From Subscription Operator",
        title: L10n.tr("从订阅添加节点"),
        summary: L10n.tr("将订阅输出写入 Mihomo proxies"),
        category: .networkAndMerge,
        systemImage: "plus.rectangle.on.folder",
        defaultArguments: .object([
          "sourceType": .string("subscription"),
          "sourceName": .string(""),
          "includeUnsupportedProxy": .bool(false),
          "position": .string("replace"),
        ])
      ),
    ]
  }

  static func definition(for type: String) -> ProcessDefinition? {
    all.first { $0.type == type }
  }

  /// 按 4 大分类分组并受 `allowedTypes` 过滤，自动隐藏空分组。
  static func grouped(allowedTypes: Set<String>?) -> [(
    category: ProcessCategory, items: [ProcessDefinition]
  )] {
    let filtered: [ProcessDefinition]
    if let allowedTypes {
      filtered = all.filter { allowedTypes.contains($0.type) }
    } else {
      filtered = all
    }
    return ProcessCategory.allCases.compactMap { category in
      let items = filtered.filter { $0.category == category }
      return items.isEmpty ? nil : (category, items)
    }
  }
}
