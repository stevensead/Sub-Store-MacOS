import Foundation
import Testing

@testable import SubStoreMac

struct OperatorContractsTests {
  // MARK: - QuickSettingContract（9 项 CommonBlock）

  @Test
  func 常用快捷配置支持9项切换旧值兼容及未知字段无损保留() {
    #expect(QuickSettingOptionKey.allCases.count == 9)

    let legacyProcess = SubscriptionProcess(
      type: QuickSettingContract.processType,
      id: "qs-1",
      customName: nil,
      args: .object([
        "useless": .string("ENABLED"),
        "udp": .string("DISABLED"),
        "ecn": .string("ENABLED"),
        "block-quic": .string("on"),
        "ip-version": .string("prefer-v6"),
        "surge-hybrid": .string("FORCE_OPEN"),
      ]),
      disabled: false
    )

    let (quick, remaining) = QuickSettingContract.extract(from: [
      legacyProcess,
      SubscriptionProcess(type: "Sort Operator", id: "sort-1", args: .string("asc")),
    ])

    #expect(remaining.count == 1)
    #expect(quick.isConfigured(.useless))
    #expect(quick.isConfigured(.udp))
    #expect(quick.value(for: .ecn) == "on")
    #expect(quick.value(for: .blockQuic) == "on")
    #expect(quick.value(for: .ipVersion) == "prefer-v6")
    #expect(!quick.isConfigured(.tfo))
    #expect(quick.preservedArguments["surge-hybrid"] == .string("FORCE_OPEN"))

    // 兼容 ecn DISABLED -> off
    var disabledECN = QuickSettingContract.draft(
      from: SubscriptionProcess(
        type: QuickSettingContract.processType,
        args: .object(["ecn": .string("DISABLED")])
      )
    )
    #expect(disabledECN.value(for: .ecn) == "off")

    // 切换与移除
    disabledECN.toggle(.tfo)
    #expect(disabledECN.isConfigured(.tfo))
    #expect(disabledECN.value(for: .tfo) == "ENABLED")
    disabledECN.remove(.tfo)
    #expect(!disabledECN.isConfigured(.tfo))
    #expect(disabledECN.value(for: .tfo) == "DEFAULT")

    // 序列化写回首部且保留未知字段
    let encoded = QuickSettingContract.makeProcess(from: quick)
    #expect(encoded.type == QuickSettingContract.processType)
    #expect(encoded.id == "qs-1")
    #expect(encoded.args?.objectValue?["ecn"] == .string("on"))
    #expect(encoded.args?.objectValue?["useless"] == .string("ENABLED"))
    #expect(encoded.args?.objectValue?["tfo"] == .string("DEFAULT"))
    #expect(encoded.args?.objectValue?["surge-hybrid"] == .string("FORCE_OPEN"))
  }

  @Test
  func 订阅草稿序列化将QuickSetting置于process首部() throws {
    let subscription = Subscription(
      name: "demo",
      url: "https://example.com/sub",
      source: .remote,
      process: [
        SubscriptionProcess(
          type: "Quick Setting Operator",
          args: .object(["udp": .string("ENABLED"), "ecn": .string("ENABLED")])
        ),
        SubscriptionProcess(type: "Sort Operator", id: "s1", args: .string("desc")),
      ]
    )

    var draft = SubscriptionDraft(subscription: subscription)
    #expect(draft.quickSetting.value(for: .udp) == "ENABLED")
    #expect(draft.quickSetting.value(for: .ecn) == "on")
    #expect(draft.processes.count == 1)

    draft.quickSetting.enable(.blockQuic)
    let data = try JSONEncoder().encode(SubscriptionPatchRequest(draft: draft))
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let processes = try #require(json["process"] as? [[String: Any]])
    #expect(processes.count == 2)
    #expect(processes.first?["type"] as? String == "Quick Setting Operator")
    let quickArgs = try #require(processes.first?["args"] as? [String: Any])
    #expect(quickArgs["block-quic"] as? String == "auto")
    #expect(quickArgs["ecn"] as? String == "on")
  }

  // MARK: - 家族 A：Flag / Sort / Resolve Domain

  @Test
  func 旗帜与排序处理器序列化与摘要正确() {
    let flagProcess = SubscriptionProcess(
      type: "Flag Operator",
      id: "flag-1",
      args: .object(["mode": .string("add"), "tw": .string("ws"), "extra": .bool(true)])
    )
    var flagDraft = FlagOperatorDraft.parse(from: flagProcess.args)
    #expect(flagDraft.mode == .add)
    #expect(flagDraft.tw == .ws)
    #expect(flagDraft.preservedArguments["extra"] == .bool(true))
    #expect(ProcessSummaryFormatter.summarize(flagProcess) == L10n.tr("添加旗帜 · TW→%@", "WS"))

    flagDraft.mode = .remove
    let updatedFlag = OperatorArgumentsContract.applying(.flag(flagDraft), to: flagProcess)
    #expect(updatedFlag.args?.objectValue?["mode"] == .string("remove"))
    #expect(updatedFlag.args?.objectValue?["extra"] == .bool(true))
    #expect(ProcessSummaryFormatter.summarize(updatedFlag) == L10n.tr("移除旗帜"))

    // Sort Operator 必须是顶层 JSON String
    let sortProcess = SubscriptionProcess(
      type: "Sort Operator", id: "sort-1", args: .string("random"))
    let sortDraft = SortOperatorDraft.parse(from: sortProcess.args)
    #expect(sortDraft.order == .random)
    #expect(sortDraft.encodeToJSONValue() == .string("random"))
    #expect(ProcessSummaryFormatter.summarize(sortProcess) == L10n.tr("随机排序"))
  }

  @Test
  func 域名解析支持IP4P兼容空字段裁剪及IPAPIIPv6冲突检测() {
    let legacyProcess = SubscriptionProcess(
      type: "Resolve Domain Operator",
      id: "rdo-1",
      args: .object([
        "provider": .string("IP-API"),
        "type": .string("IP4P"),
        "filter": .string("removeFailed"),
        "cache": .string("disabled"),
        "cacheTtl": .string("300"),
        "edns": .string("   "),
        "timeout": .number(3000),
        "futureFlag": .string("keep-me"),
      ])
    )

    var draft = ResolveDomainOperatorDraft.parse(from: legacyProcess.args)
    #expect(draft.provider == .ipAPI)
    #expect(draft.type == .ipv6)
    #expect(draft.hasIPAPIIPv6Conflict == true)
    #expect(draft.timeout == "3000")
    #expect(draft.edns.isEmpty)
    #expect(draft.preservedArguments["futureFlag"] == .string("keep-me"))

    let encoded = draft.encodeToJSONValue()
    let object = encoded.objectValue ?? [:]
    #expect(object["type"] == .string("IPv6"))
    #expect(object["edns"] == nil)
    #expect(object["cacheTtl"] == nil)  // cache == disabled 时裁剪
    #expect(object["url"] == nil)
    #expect(object["timeout"] == .string("3000"))
    #expect(object["futureFlag"] == .string("keep-me"))

    // 切换为 Custom + enabled cache
    draft.provider = .custom
    draft.url = "https://1.1.1.1/dns-query\n8.8.8.8"
    draft.tlsSkipCertVerify = .enabled
    draft.dnsConcurrency = "8"
    draft.cache = .enabled
    draft.cacheTtl = "600"
    #expect(draft.hasIPAPIIPv6Conflict == false)

    let customEncoded = draft.encodeToJSONValue().objectValue ?? [:]
    #expect(customEncoded["url"] == .string("https://1.1.1.1/dns-query\n8.8.8.8"))
    #expect(customEncoded["tlsSkipCertVerify"] == .string("enabled"))
    #expect(customEncoded["dnsConcurrency"] == .string("8"))
    #expect(customEncoded["cacheTtl"] == .string("600"))

    let summaryProcess = OperatorArgumentsContract.applying(
      .resolveDomain(draft), to: legacyProcess)
    #expect(
      ProcessSummaryFormatter.summarize(summaryProcess)
        == "\(L10n.tr("自定义 DNS")) · IPv6 · \(L10n.tr("移除失败"))"
    )
  }

  // MARK: - 家族 B：Region Filter / Type Filter（含 31 协议与旧数组兼容）

  @Test
  func 区域与协议过滤兼容旧裸数组保留自定义项并完整覆盖31种协议() throws {
    #expect(ProxyProtocolOption.all.count == 31)
    #expect(ProxyProtocolOption.displayTitle(for: "tsubasa") == "Tsubasa")
    let juicityIndex = try #require(ProxyProtocolOption.all.firstIndex { $0.code == "juicity" })
    let tsubasaIndex = try #require(ProxyProtocolOption.all.firstIndex { $0.code == "tsubasa" })
    #expect(tsubasaIndex == juicityIndex + 1)
    #expect(ProxyProtocolOption.all[tsubasaIndex].isCommon == false)

    // 旧版裸数组兼容 Region Filter
    let legacyRegion = SubscriptionProcess(
      type: "Region Filter",
      id: "rf-1",
      args: .array([.string("HK"), .string("JP"), .string("CUSTOM_AREA")])
    )
    var regionDraft = RegionFilterDraft.parse(from: legacyRegion.args)
    #expect(regionDraft.keep == true)
    #expect(regionDraft.values == ["HK", "JP", "CUSTOM_AREA"])
    #expect(regionDraft.customCodes == ["CUSTOM_AREA"])
    regionDraft.clearPresets()
    #expect(regionDraft.values == ["CUSTOM_AREA"])
    regionDraft.selectAllPresets()
    #expect(regionDraft.values.count == 9)

    let savedRegion = OperatorArgumentsContract.applying(
      .regionFilter(regionDraft), to: legacyRegion)
    #expect(savedRegion.args?.objectValue?["keep"] == .bool(true))
    let expectedRegionList = L10n.tr("%@ 等 %lld %@", "HK, TW, SG, JP", 9, L10n.tr("项"))
    #expect(
      ProcessSummaryFormatter.summarize(savedRegion)
        == L10n.tr("%@ · %@", L10n.tr("保留"), expectedRegionList)
    )

    // 旧版裸数组兼容 Type Filter
    let legacyType = SubscriptionProcess(
      type: "Type Filter",
      id: "tf-1",
      args: .array([
        .string("vless"), .string("hysteria2"), .string("trojan"), .string("future-proto"),
      ])
    )
    let typeDraft = TypeFilterDraft.parse(from: legacyType.args)
    #expect(typeDraft.keep == true)
    #expect(typeDraft.values == ["vless", "hysteria2", "trojan", "future-proto"])
    #expect(typeDraft.encodeToJSONValue().objectValue?["keep"] == .bool(true))
    let expectedTypeList = L10n.tr("%@ 等 %lld %@", "VLESS, HY2, Trojan", 4, L10n.tr("种协议"))
    #expect(
      ProcessSummaryFormatter.summarize(legacyType)
        == L10n.tr("%@ · %@", L10n.tr("保留"), expectedTypeList)
    )
  }

  // MARK: - 家族 C：4 种正则处理器

  @Test
  func 四种正则处理器兼容旧格式与顶层数组契约() {
    // Regex Filter
    let filterProcess = SubscriptionProcess(
      type: "Regex Filter",
      id: "rgf-1",
      args: .object([
        "keep": .bool(false), "regex": .array([.string("过期"), .string("剩余")]), "x": .number(1),
      ])
    )
    let filterDraft = RegexFilterDraft.parse(from: filterProcess.args)
    #expect(filterDraft.keep == false)
    #expect(filterDraft.rules.map(\.pattern) == ["过期", "剩余"])
    #expect(filterDraft.encodeToJSONValue().objectValue?["x"] == .number(1))
    #expect(
      ProcessSummaryFormatter.summarize(filterProcess)
        == L10n.tr("%@ · %lld 条正则", L10n.tr("移除"), 2)
    )

    // Regex Sort Operator（兼容旧版裸数组）
    let legacySort = SubscriptionProcess(
      type: "Regex Sort Operator",
      id: "rgs-1",
      args: .array([.string("HK"), .string("SG")])
    )
    let sortDraft = RegexSortOperatorDraft.parse(from: legacySort.args)
    #expect(sortDraft.order == .asc)
    #expect(sortDraft.expressions.map(\.pattern) == ["HK", "SG"])
    let encodedSort = sortDraft.encodeToJSONValue()
    #expect(encodedSort.objectValue?["order"] == .string("asc"))
    #expect(encodedSort.objectValue?["expressions"]?.arrayValue?.count == 2)
    #expect(
      ProcessSummaryFormatter.summarize(legacySort)
        == L10n.tr("正则排序 (%@) · %lld 条", "asc", 2)
    )

    // Regex Delete Operator（顶层 Array）
    let deleteProcess = SubscriptionProcess(
      type: "Regex Delete Operator",
      id: "rgd-1",
      args: .array([.string("\\[.*?\\]"), .string("广告")])
    )
    let deleteDraft = RegexDeleteOperatorDraft.parse(from: deleteProcess.args)
    #expect(deleteDraft.expressions.map(\.pattern) == ["\\[.*?\\]", "广告"])
    #expect(deleteDraft.encodeToJSONValue() == deleteProcess.args)
    #expect(
      ProcessSummaryFormatter.summarize(deleteProcess)
        == L10n.tr("删除匹配 · %lld 条正则", 2)
    )

    // Regex Rename Operator（顶层 Array of Objects + 未知字段保留）
    let renameProcess = SubscriptionProcess(
      type: "Regex Rename Operator",
      id: "rgr-1",
      args: .array([
        .object(["expr": .string("Hong Kong"), "now": .string("香港"), "flags": .string("i")])
      ])
    )
    let renameDraft = RegexRenameOperatorDraft.parse(from: renameProcess.args)
    #expect(renameDraft.rules.count == 1)
    #expect(renameDraft.rules[0].expr == "Hong Kong")
    #expect(renameDraft.rules[0].now == "香港")
    #expect(renameDraft.encodeToJSONValue() == renameProcess.args)
    #expect(
      ProcessSummaryFormatter.summarize(renameProcess)
        == L10n.tr("重命名 · %lld 组规则", 1)
    )

    // 非法正则返回错误提示
    #expect(RegexSyntaxChecker.validationMessage(for: "[unclosed") != nil)
    #expect(RegexSyntaxChecker.validationMessage(for: "^HK.*$") == nil)
  }

  // MARK: - 家族 D：去重与从订阅添加节点

  @Test
  func 节点去重往返序列化与实时命名效果预览正确() {
    let dupProcess = SubscriptionProcess(
      type: "Handle Duplicate Operator",
      id: "dup-1",
      args: .object([
        "field": .array([.string("name"), .string("server")]),
        "action": .string("rename"),
        "position": .string("back"),
        "template": .string("0 1 2 3 4 5 6 7 8 9"),
        "link": .string("-"),
        "extra": .string("ok"),
      ])
    )
    var draft = HandleDuplicateOperatorDraft.parse(from: dupProcess.args)
    #expect(draft.fields == ["name", "server"])
    #expect(draft.previewRenamedSamples(baseName: "香港", count: 3) == ["香港-1", "香港-2", "香港-3"])
    #expect(
      ProcessSummaryFormatter.summarize(dupProcess)
        == L10n.tr("重命名 · %@ \"%@\" · 按 %@", L10n.tr("后缀"), "-", "name, server")
    )

    draft.position = .front
    draft.link = " "
    draft.template = "⓪ ① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨"
    #expect(draft.previewRenamedSamples(baseName: "香港", count: 2) == ["① 香港", "② 香港"])

    draft.action = .delete
    let updated = OperatorArgumentsContract.applying(.handleDuplicate(draft), to: dupProcess)
    #expect(updated.args?.objectValue?["extra"] == .string("ok"))
    #expect(
      ProcessSummaryFormatter.summarize(updated) == L10n.tr("删除重复 · 按 %@", "name, server")
    )
  }

  @Test
  func 从订阅添加节点往返与未知处理器透传完整() {
    let addProcess = SubscriptionProcess(
      type: "Add Proxies From Subscription Operator",
      id: "add-1",
      args: .object([
        "sourceType": .string("collection"),
        "sourceName": .string("主力机场"),
        "includeUnsupportedProxy": .bool(true),
        "position": .string("replace"),
        "custom": .number(42),
      ])
    )
    let draft = AddProxiesFromSubscriptionDraft.parse(from: addProcess.args)
    #expect(draft.sourceType == .collection)
    #expect(draft.sourceName == "主力机场")
    #expect(draft.includeUnsupportedProxy == true)
    #expect(draft.position == .replace)
    #expect(draft.encodeToJSONValue() == addProcess.args)
    #expect(
      ProcessSummaryFormatter.summarize(addProcess)
        == L10n.tr("%@「%@」· %@", L10n.tr("组合"), "主力机场", L10n.tr("替换 proxies"))
    )

    // 未知第三方扩展处理器回退为 unsupported 并完整透传 args
    let unknown = SubscriptionProcess(
      type: "ThirdParty Custom Operator",
      id: "ext-1",
      args: .object(["foo": .array([.string("bar")])])
    )
    let unknownDraft = OperatorArgumentsContract.draft(from: unknown)
    #expect(!unknownDraft.supportsVisualForm)
    #expect(OperatorArgumentsContract.applying(unknownDraft, to: unknown).args == unknown.args)
  }

  @Test
  func 全部14种默认处理器均可无损往返且生成非空摘要() {
    #expect(ProcessDefinition.all.count == 14)
    #expect(ProcessDefinition.grouped(allowedTypes: nil).count == 4)

    for definition in ProcessDefinition.all {
      let process = definition.makeProcess()
      let summary = ProcessSummaryFormatter.summarize(process)
      #expect(!summary.isEmpty)

      if ScriptProcessContract.supports(definition.type) {
        let draft = ScriptProcessContract.draft(from: process)
        let applied = ScriptProcessContract.applying(draft, to: process)
        #expect(applied.type == definition.type)
      } else {
        let draft = OperatorArgumentsContract.draft(from: process)
        #expect(draft.supportsVisualForm)
        let applied = OperatorArgumentsContract.applying(draft, to: process)
        #expect(applied.type == definition.type)
        #expect(applied.args != nil)
      }
    }
  }
}
