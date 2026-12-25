import Foundation

/// 双栏设置弹窗侧栏逻辑分组。
nonisolated enum MacSettingsSidebarGroup: String, CaseIterable, Identifiable, Sendable {
  case client
  case backend
  case about

  var id: Self { self }

  var sections: [MacSettingsSection] {
    switch self {
    case .client:
      [.general, .appearance, .backends]
    case .backend:
      [.tags, .syncBackup, .requestNetwork, .cacheLogs]
    case .about:
      [.about]
    }
  }
}

/// 双栏设置弹窗全量设置分类。
nonisolated enum MacSettingsSection: String, CaseIterable, Identifiable, Hashable, Sendable {
  case general
  case appearance
  case backends
  case tags
  case syncBackup
  case requestNetwork
  case cacheLogs
  case about

  var id: Self { self }

  var group: MacSettingsSidebarGroup {
    switch self {
    case .general, .appearance, .backends:
      .client
    case .tags, .syncBackup, .requestNetwork, .cacheLogs:
      .backend
    case .about:
      .about
    }
  }

  var isBackendScoped: Bool {
    group == .backend
  }

  var title: String {
    switch self {
    case .general: L10n.tr("通用")
    case .appearance: L10n.tr("外观")
    case .backends: L10n.tr("后端管理")
    case .tags: L10n.tr("标签管理")
    case .syncBackup: L10n.tr("同步与备份")
    case .requestNetwork: L10n.tr("请求与网络")
    case .cacheLogs: L10n.tr("缓存与日志")
    case .about: L10n.tr("关于")
    }
  }

  var subtitle: String {
    switch self {
    case .general: L10n.tr("配置界面语言、默认启动页以及剪贴板与订阅导出默认选项。")
    case .appearance: L10n.tr("自定义明暗外观、15 套主题配色、丝绸流光渐变背景、四档卡片材质与应用图标。")
    case .backends: L10n.tr("管理已保存的 Sub-Store 后端实例，支持测速、切换、编辑与 Magic Path 解析。")
    case .tags: L10n.tr("统一管理全局标签排序、新建、重命名、合并、删除与跨模块影响范围预览。")
    case .syncBackup: L10n.tr("配置当前所选后端的 GitHub / GitLab Gist 云同步与本地全量 JSON 备份恢复。")
    case .requestNetwork: L10n.tr("配置当前所选后端的全局默认代理、User-Agent、请求超时与并发限制。")
    case .cacheLogs: L10n.tr("管理当前所选后端的运行时缓存 TTL、持久化日志上限与数据清理。")
    case .about: L10n.tr("查看应用版本、后端运行环境诊断、开源协议与项目合规声明。")
    }
  }

  var systemImage: String {
    switch self {
    case .general: "gearshape"
    case .appearance: "paintbrush"
    case .backends: "server.rack"
    case .tags: "tag"
    case .syncBackup: "icloud.and.arrow.up"
    case .requestNetwork: "network"
    case .cacheLogs: "internaldrive"
    case .about: "info.circle"
    }
  }

  var searchKeywords: [String] {
    switch self {
    case .general: ["general", "通用", "默认", "导出", "语言"]
    case .appearance:
      [
        "appearance", "外观", "主题", "配色", "流光", "渐变", "材质", "液态玻璃", "亚克力",
        "深色", "浅色", "图标", "程序坞", "dock", "流量",
      ]
    case .backends: ["backend", "后端", "服务器", "实例", "连接", "magic path", "测速"]
    case .tags:
      [
        "tag", "tags", "tagorder", "customtags", "标签", "标签管理", "排序", "全局排序",
        "重命名", "合并", "删除", "影响预览", "关联订阅",
      ]
    case .syncBackup: ["sync", "backup", "同步", "备份", "gist", "github", "gitlab", "json", "恢复"]
    case .requestNetwork: ["request", "network", "请求", "网络", "代理", "proxy", "ua", "超时", "并发"]
    case .cacheLogs: ["cache", "log", "缓存", "日志", "ttl", "清理"]
    case .about:
      [
        "about", "关于", "版本", "版本号", "更新", "检查更新", "自动更新", "release", "update", "诊断", "开源", "协议",
        "隐私", "github", "token", "令牌", "限流", "rate limit", "gist", "配额", "quota",
      ]
    }
  }
}

/// 单条可搜索设置项元数据（与右侧视图中的行 ID 一一对应）。
nonisolated struct MacSettingsSearchItem: Identifiable, Hashable, Sendable {
  let id: String
  let section: MacSettingsSection
  let groupTitle: String
  let title: String
  let description: String
  let keywords: [String]

  fileprivate func matches(tokens: [String]) -> Bool {
    guard !tokens.isEmpty else { return true }
    let corpus = [
      title,
      description,
      groupTitle,
      section.title,
      keywords.joined(separator: " "),
      section.searchKeywords.joined(separator: " "),
    ]
    .joined(separator: " ")
    .lowercased()

    return tokens.allSatisfy { corpus.contains($0) }
  }
}

/// 设置搜索纯函数过滤结果。
nonisolated struct MacSettingsSearchResult: Equatable, Sendable {
  let normalizedQuery: String
  let isSearching: Bool
  let matchedItems: [MacSettingsSearchItem]
  let matchedItemsBySection: [MacSettingsSection: [MacSettingsSearchItem]]
  let matchedItemIDs: Set<String>
  let matchingSections: Set<MacSettingsSection>

  func matchCount(for section: MacSettingsSection) -> Int {
    matchedItemsBySection[section]?.count ?? 0
  }

  func matchesSection(_ section: MacSettingsSection) -> Bool {
    !isSearching || matchingSections.contains(section)
  }

  func matchesItem(_ itemID: String) -> Bool {
    isSearching && matchedItemIDs.contains(itemID)
  }
}

/// 统一设置搜索索引与纯函数过滤引擎（无 UI 副作用，便于直接单元测试）。
nonisolated enum MacSettingsSearchCatalog {
  static var allItems: [MacSettingsSearchItem] {
    [
      // MARK: 通用
      MacSettingsSearchItem(
        id: "general.language",
        section: .general,
        groupTitle: L10n.tr("基础偏好"),
        title: L10n.tr("应用语言"),
        description: L10n.tr("支持跟随系统、简体中文与 English，切换后即时生效"),
        keywords: [
          "language", "locale", "zh", "chinese", "english", "中文", "简体中文", "英文", "多语言",
        ]
      ),
      MacSettingsSearchItem(
        id: "general.defaultSection",
        section: .general,
        groupTitle: L10n.tr("基础偏好"),
        title: L10n.tr("默认启动页面"),
        description: L10n.tr("打开主窗口时默认进入的工作区（订阅、文件、同步产物或分享等）"),
        keywords: ["default", "launch", "startup", "home", "默认页", "启动页", "工作区"]
      ),
      MacSettingsSearchItem(
        id: "general.exportNoCache",
        section: .general,
        groupTitle: L10n.tr("剪贴板与导出默认开关"),
        title: L10n.tr("导出默认关闭缓存 (noCache)"),
        description: L10n.tr("复制或导出订阅链接时默认附加 noCache 参数以强制拉取最新节点"),
        keywords: ["export", "clipboard", "nocache", "导出", "剪贴板", "链接", "缓存"]
      ),
      MacSettingsSearchItem(
        id: "general.exportUnsupported",
        section: .general,
        groupTitle: L10n.tr("剪贴板与导出默认开关"),
        title: L10n.tr("导出默认包含不支持协议"),
        description: L10n.tr("保留目标客户端可能不支持的协议节点（includeUnsupportedProxy）"),
        keywords: ["export", "unsupported", "proxy", "protocol", "协议", "节点"]
      ),
      MacSettingsSearchItem(
        id: "general.exportPrettyYaml",
        section: .general,
        groupTitle: L10n.tr("剪贴板与导出默认开关"),
        title: L10n.tr("导出默认格式化 YAML"),
        description: L10n.tr("生成更易阅读的缩进 YAML 配置输出"),
        keywords: ["export", "yaml", "pretty", "format", "格式化"]
      ),
      MacSettingsSearchItem(
        id: "general.exportNoFlow",
        section: .general,
        groupTitle: L10n.tr("剪贴板与导出默认开关"),
        title: L10n.tr("导出默认隐藏流量信息"),
        description: L10n.tr("导出订阅时不附带剩余流量与到期时间响应头（noFlow）"),
        keywords: ["export", "noflow", "flow", "流量", "隐藏"]
      ),
      MacSettingsSearchItem(
        id: "general.resetLocal",
        section: .general,
        groupTitle: L10n.tr("偏好重置"),
        title: L10n.tr("恢复本机默认偏好"),
        description: L10n.tr("将外观、语言、默认页与图标显示设置重置为默认值"),
        keywords: ["reset", "restore", "default", "重置", "恢复"]
      ),

      // MARK: 外观
      MacSettingsSearchItem(
        id: "appearance.theme",
        section: .appearance,
        groupTitle: L10n.tr("主题与配色"),
        title: L10n.tr("外观模式"),
        description: L10n.tr("选择跟随系统、浅色或深色界面主题，即时无闪烁切换"),
        keywords: ["theme", "dark", "light", "system", "深色", "暗色", "浅色", "夜间", "外观", "模式"]
      ),
      MacSettingsSearchItem(
        id: "appearance.themePalette",
        section: .appearance,
        groupTitle: L10n.tr("主题与配色"),
        title: L10n.tr("主题配色（15 套）"),
        description: L10n.tr("极简黑白默认外观与 14 套 ClashSurf 同源标准双色配色"),
        keywords: [
          "palette", "color", "accent", "配色", "主题色", "双色", "克莱因蓝", "湖水青", "樱花粉", "莫兰迪",
        ]
      ),
      MacSettingsSearchItem(
        id: "appearance.cardMaterial",
        section: .appearance,
        groupTitle: L10n.tr("流光背景与卡片材质"),
        title: L10n.tr("卡片材质"),
        description: L10n.tr("在纯色、渐变、亚克力与液态玻璃四档卡片表面之间自由切换"),
        keywords: [
          "material", "glass", "acrylic", "solid", "gradient",
          "材质", "纯色", "渐变", "亚克力", "液态玻璃", "磨砂",
        ]
      ),
      MacSettingsSearchItem(
        id: "appearance.backdropMode",
        section: .appearance,
        groupTitle: L10n.tr("流光背景与卡片材质"),
        title: L10n.tr("画布背景与流动速度"),
        description: L10n.tr("切换纯色默认、静谧渐变与 60fps 缓流渐变，并调节 0.5×–2.0× 流速"),
        keywords: ["backdrop", "mesh", "flowing", "speed", "流光", "渐变", "背景", "流速", "丝绸"]
      ),
      MacSettingsSearchItem(
        id: "appearance.appIcon",
        section: .appearance,
        groupTitle: L10n.tr("应用图标"),
        title: L10n.tr("应用图标切换"),
        description: L10n.tr("通过 3D 封面流与快速宫格切换 12 款应用图标"),
        keywords: ["appicon", "icon", "coverflow", "图标", "封面流", "切换", "蓝图", "霓虹", "火漆", "像素"]
      ),
      MacSettingsSearchItem(
        id: "appearance.dockIconFollowsTheme",
        section: .appearance,
        groupTitle: L10n.tr("应用图标"),
        title: L10n.tr("程序坞图标随主题色"),
        description: L10n.tr("开启后程序坞图标自动使用当前主题双色样式实时联动"),
        keywords: ["dock", "theme", "icon", "程序坞", "跟随主题", "联动"]
      ),
      MacSettingsSearchItem(
        id: "appearance.brandFollowsIcon",
        section: .appearance,
        groupTitle: L10n.tr("应用图标"),
        title: L10n.tr("应用内品牌标志跟随所选图标"),
        description: L10n.tr("侧边栏、冷启动页、连接引导页与关于页中的品牌标志同步切换"),
        keywords: ["brand", "logo", "icon", "标志", "品牌", "跟随图标"]
      ),
      MacSettingsSearchItem(
        id: "appearance.quotaDisplay",
        section: .appearance,
        groupTitle: L10n.tr("订阅与流量展示"),
        title: L10n.tr("订阅流量显示样式"),
        description: L10n.tr("切换卡片进度背景、配额环 + 摘要、仅文字摘要或隐藏"),
        keywords: ["quota", "flow", "progress", "ring", "流量", "进度条", "配额"]
      ),
      MacSettingsSearchItem(
        id: "appearance.showIcons",
        section: .appearance,
        groupTitle: L10n.tr("卡片与图标风格"),
        title: L10n.tr("显示资源自定义图标"),
        description: L10n.tr("在订阅、文件、产物与分享卡片中展示自定义图标"),
        keywords: ["icon", "card", "图标", "卡片"]
      ),
      MacSettingsSearchItem(
        id: "appearance.iconColor",
        section: .appearance,
        groupTitle: L10n.tr("卡片与图标风格"),
        title: L10n.tr("自定义图标保留原色"),
        description: L10n.tr("关闭时以单色风格渲染图标，开启时保持原图色彩"),
        keywords: ["icon", "color", "tint", "原色", "图标"]
      ),
      MacSettingsSearchItem(
        id: "appearance.iconFit",
        section: .appearance,
        groupTitle: L10n.tr("卡片与图标风格"),
        title: L10n.tr("默认图标填充模式"),
        description: L10n.tr("设置资源图标在容器中的缩放裁切策略（contain / cover / fill）"),
        keywords: ["icon", "fit", "contain", "cover", "填充", "缩放"]
      ),
      MacSettingsSearchItem(
        id: "appearance.hideHomepage",
        section: .appearance,
        groupTitle: L10n.tr("卡片与图标风格"),
        title: L10n.tr("隐藏订阅官网快捷入口"),
        description: L10n.tr("隐藏订阅卡片上的外部官网直达按钮"),
        keywords: ["homepage", "link", "官网", "隐藏"]
      ),
      MacSettingsSearchItem(
        id: "appearance.invalidShareFakeNode",
        section: .appearance,
        groupTitle: L10n.tr("跨端与共享偏好"),
        title: L10n.tr("无效分享返回假节点"),
        description: L10n.tr("分享链接过期或次数耗尽时返回占位提示节点，并可同步至后端"),
        keywords: ["share", "fake", "web", "分享", "假节点", "前端同步"]
      ),

      // MARK: 后端管理
      MacSettingsSearchItem(
        id: "backends.list",
        section: .backends,
        groupTitle: L10n.tr("已保存的后端实例"),
        title: L10n.tr("多后端列表与切换"),
        description: L10n.tr("查看、切换、测试延迟、编辑地址或删除已保存的 Sub-Store 后端实例"),
        keywords: ["backend", "profile", "switch", "probe", "latency", "后端", "切换", "测速", "延迟"]
      ),
      MacSettingsSearchItem(
        id: "backends.add",
        section: .backends,
        groupTitle: L10n.tr("连接操作"),
        title: L10n.tr("添加后端与 Magic Path"),
        description: L10n.tr("新增自建或托管 Sub-Store 后端连接，支持自动识别 Magic Path 与独立分享域名"),
        keywords: ["add", "magic path", "url", "新增", "添加", "地址", "分享域名"]
      ),

      // MARK: 标签管理
      MacSettingsSearchItem(
        id: "tags.manage",
        section: .tags,
        groupTitle: L10n.tr("全局标签中心"),
        title: L10n.tr("集中管理与影响预览"),
        description: L10n.tr("新建、重命名、合并与删除全局标签，实时预览对订阅、组合订阅成员及分享的影响"),
        keywords: [
          "tag", "tags", "rename", "merge", "delete", "preview", "impact", "customtags",
          "标签", "标签管理", "重命名", "合并", "删除", "影响预览", "关联订阅",
        ]
      ),
      MacSettingsSearchItem(
        id: "tags.order",
        section: .tags,
        groupTitle: L10n.tr("全局排序"),
        title: L10n.tr("全局标签显示顺序"),
        description: L10n.tr("自定义并同步跨模块与归档页统一的全局标签顺序（tagOrder）"),
        keywords: [
          "tag", "order", "sort", "tagorder", "archive", "reset",
          "排序", "全局排序", "顺序", "重置排序", "归档",
        ]
      ),

      // MARK: 同步与备份
      MacSettingsSearchItem(
        id: "sync.localBackup",
        section: .syncBackup,
        groupTitle: L10n.tr("本地全量备份"),
        title: L10n.tr("导出与恢复本地 JSON 备份"),
        description: L10n.tr("通过系统保存/打开面板导出或恢复包含订阅、文件、产物、分享、归档与设置的快照"),
        keywords: ["backup", "restore", "json", "local", "本地备份", "导入", "导出", "恢复", "快照"]
      ),
      MacSettingsSearchItem(
        id: "sync.gistActions",
        section: .syncBackup,
        groupTitle: L10n.tr("云端同步操作"),
        title: L10n.tr("Gist / Snippet 一键上传与下载"),
        description: L10n.tr("将当前后端数据上传到 GitHub Gist / GitLab Snippet 或从云端下载覆盖恢复"),
        keywords: ["gist", "snippet", "github", "gitlab", "upload", "download", "云同步", "上传", "下载"]
      ),
      MacSettingsSearchItem(
        id: "sync.credentials",
        section: .syncBackup,
        groupTitle: L10n.tr("同步账号与加密"),
        title: L10n.tr("同步平台、Token 与 age 加密"),
        description: L10n.tr("配置 GitHub/GitLab 用户名、Token、上传编码（明文/Base64/age）与 age 解密私钥"),
        keywords: ["token", "age", "key", "secret", "encode", "凭据", "私钥", "密钥", "加密"]
      ),
      MacSettingsSearchItem(
        id: "sync.apiProxy",
        section: .syncBackup,
        groupTitle: L10n.tr("API 与加速代理"),
        title: L10n.tr("GitHub API URL、超时与加速代理"),
        description: L10n.tr("自定义 API 端点、请求超时、Artifact 同步批次与代理反代正则"),
        keywords: ["api", "proxy", "timeout", "batch", "mirror", "代理", "加速", "批次"]
      ),

      // MARK: 请求与网络
      MacSettingsSearchItem(
        id: "request.proxy",
        section: .requestNetwork,
        groupTitle: L10n.tr("默认网络参数"),
        title: L10n.tr("默认代理 / 策略"),
        description: L10n.tr("后端拉取远程订阅或文件时默认使用的代理节点或策略名"),
        keywords: ["proxy", "policy", "direct", "代理", "策略", "网络"]
      ),
      MacSettingsSearchItem(
        id: "request.userAgent",
        section: .requestNetwork,
        groupTitle: L10n.tr("默认网络参数"),
        title: L10n.tr("默认 User-Agent 与流量 UA"),
        description: L10n.tr("配置全局拉取请求与流量响应头查询所使用的默认 User-Agent"),
        keywords: ["ua", "user-agent", "useragent", "flow", "请求头"]
      ),
      MacSettingsSearchItem(
        id: "request.timeout",
        section: .requestNetwork,
        groupTitle: L10n.tr("默认网络参数"),
        title: L10n.tr("默认请求超时"),
        description: L10n.tr("后端访问外部订阅源的默认网络超时时间（毫秒）"),
        keywords: ["timeout", "ms", "超时", "网络"]
      ),
      MacSettingsSearchItem(
        id: "request.concurrency",
        section: .requestNetwork,
        groupTitle: L10n.tr("后端并发控制"),
        title: L10n.tr("后端最大并发数与等待时间"),
        description: L10n.tr("限制后端同时拉取远程资源的并发上限及批次等待间隔"),
        keywords: ["concurrency", "wait", "limit", "并发", "限流", "等待"]
      ),

      // MARK: 缓存与日志
      MacSettingsSearchItem(
        id: "cache.ttl",
        section: .cacheLogs,
        groupTitle: L10n.tr("运行时缓存参数"),
        title: L10n.tr("缓存阈值与 TTL 过期时间"),
        description: L10n.tr("配置缓存字节阈值，以及资源、响应头、脚本三类缓存的过期时间（TTL）"),
        keywords: ["cache", "ttl", "threshold", "expire", "缓存", "过期", "阈值", "脚本"]
      ),
      MacSettingsSearchItem(
        id: "cache.logs",
        section: .cacheLogs,
        groupTitle: L10n.tr("后端日志持久化"),
        title: L10n.tr("最大持久日志条数与日志查看"),
        description: L10n.tr("控制后端持久化日志最大保留条数（设为 0 禁用）并快捷进入日志工作区"),
        keywords: ["log", "logs", "maxcount", "日志", "持久化", "记录"]
      ),
      MacSettingsSearchItem(
        id: "cache.maintenance",
        section: .cacheLogs,
        groupTitle: L10n.tr("缓存与数据维护"),
        title: L10n.tr("清理后端缓存与清空后端数据"),
        description: L10n.tr("立即刷新 Artifact Store 并清理运行时缓存，或二次确认清空当前后端全部数据"),
        keywords: ["clear", "refresh", "clean", "purge", "清理", "刷新缓存", "清空"]
      ),

      // MARK: 关于
      MacSettingsSearchItem(
        id: "about.version",
        section: .about,
        groupTitle: L10n.tr("应用信息"),
        title: L10n.tr("应用版本与项目入口"),
        description: L10n.tr("查看 Sub-Store for macOS 版本号、系统架构、GitHub 源码与部署指南"),
        keywords: ["version", "build", "github", "guide", "版本", "版本号", "架构", "部署指南"]
      ),
      MacSettingsSearchItem(
        id: "about.update",
        section: .about,
        groupTitle: L10n.tr("更新"),
        title: L10n.tr("软件更新与检查更新"),
        description: L10n.tr("检查 GitHub Releases 最新正式版本、查看更新内容并一键下载重启安装"),
        keywords: [
          "update", "upgrade", "release", "check", "changelog", "更新", "检查更新", "升级", "更新内容", "版本号",
        ]
      ),
      MacSettingsSearchItem(
        id: "about.autoUpdate",
        section: .about,
        groupTitle: L10n.tr("更新"),
        title: L10n.tr("自动更新偏好与更新来源"),
        description: L10n.tr("切换启动时自动检查或仅手动检查更新，直达 GitHub Releases 发布页"),
        keywords: ["auto", "update", "releases", "自动更新", "启动检查", "手动检查", "更新来源"]
      ),
      MacSettingsSearchItem(
        id: "about.githubToken",
        section: .about,
        groupTitle: L10n.tr("更新"),
        title: L10n.tr("GitHub API 令牌与更新限流"),
        description: L10n.tr("复用 GitHub Gist 令牌或配置独立个人访问令牌以解除匿名限流并查看配额"),
        keywords: [
          "token", "github", "pat", "gist", "rate limit", "ratelimit", "quota",
          "令牌", "限流", "配额", "更新",
        ]
      ),
      MacSettingsSearchItem(
        id: "about.diagnostics",
        section: .about,
        groupTitle: L10n.tr("后端环境与诊断"),
        title: L10n.tr("后端环境与脱敏诊断报告"),
        description: L10n.tr("查看后端版本、归档/分享能力支持状态，一键复制或导出脱敏诊断报告"),
        keywords: ["diagnostics", "report", "environment", "诊断", "环境", "脱敏", "报告"]
      ),
      MacSettingsSearchItem(
        id: "about.compliance",
        section: .about,
        groupTitle: L10n.tr("项目与合规"),
        title: L10n.tr("开源协议、隐私说明与社区链接"),
        description: L10n.tr("GPL-3.0 开源许可、零第三方依赖说明、本地钥匙串隐私保障与社区文档"),
        keywords: ["license", "gpl", "privacy", "open source", "协议", "隐私", "合规", "开源", "社区"]
      ),
    ]
  }

  /// 按关键词执行实时过滤（空关键词返回全部项与全部分类）。
  static func search(_ query: String) -> MacSettingsSearchResult {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let tokens =
      trimmed
      .lowercased()
      .split(whereSeparator: \.isWhitespace)
      .map(String.init)

    guard !tokens.isEmpty else {
      let grouped = Dictionary(grouping: allItems, by: \.section)
      return MacSettingsSearchResult(
        normalizedQuery: "",
        isSearching: false,
        matchedItems: allItems,
        matchedItemsBySection: grouped,
        matchedItemIDs: Set(allItems.map(\.id)),
        matchingSections: Set(MacSettingsSection.allCases)
      )
    }

    let matched = allItems.filter { $0.matches(tokens: tokens) }
    let grouped = Dictionary(grouping: matched, by: \.section)
    return MacSettingsSearchResult(
      normalizedQuery: trimmed,
      isSearching: true,
      matchedItems: matched,
      matchedItemsBySection: grouped,
      matchedItemIDs: Set(matched.map(\.id)),
      matchingSections: Set(grouped.keys)
    )
  }
}
