import Foundation
import SwiftUI
import Testing

@testable import SubStoreMac

@MainActor
struct MacUIUnificationStage2Tests {
  // MARK: - 1. 内联 ProcessChainBinding 双向绑定与越界安全

  @Test
  func makeProcessBinding按ID双向同步且删除前项后不会错写其他步骤() {
    let first = SubscriptionProcess(
      type: "Flag Operator",
      id: "step-1",
      customName: "原旗帜",
      args: .object(["mode": .string("add"), "tw": .string("cn"), "vendorTag": .string("v1")]),
      disabled: false
    )
    let second = SubscriptionProcess(
      type: "Sort Operator",
      id: "step-2",
      customName: "排序",
      args: .string("asc"),
      disabled: false
    )
    var list = [first, second]
    let listBinding = Binding(get: { list }, set: { list = $0 })

    let firstBinding = ProcessChainBinding.makeProcessBinding(
      for: first,
      fallbackIndex: 0,
      processes: listBinding
    )
    let secondBinding = ProcessChainBinding.makeProcessBinding(
      for: second,
      fallbackIndex: 1,
      processes: listBinding
    )

    // 修改第一步自定义名称实时同步至数组
    firstBinding.wrappedValue.customName = "新旗帜名称"
    #expect(list[0].customName == "新旗帜名称")

    // 移除第一步后，firstBinding 安全忽略写入，secondBinding 仍按 ID 精准定位到新下标 0
    list.removeFirst()
    firstBinding.wrappedValue.customName = "幽灵写入"
    #expect(list.count == 1)
    #expect(list[0].id == "step-2")
    #expect(list[0].customName == "排序")

    secondBinding.wrappedValue.args = .string("desc")
    #expect(list[0].args == .string("desc"))
  }

  // MARK: - 2. 内联可视化表单双向绑定 + 未知扩展字段 preservedArguments 无损保留

  @Test
  func makeVisualDraftBinding修改可视化字段实时同步且保留未知扩展字段() {
    var processes: [SubscriptionProcess] = [
      SubscriptionProcess(
        type: "Resolve Domain Operator",
        id: "rdo-inline",
        customName: "自定义解析",
        args: .object([
          "provider": .string("Cloudflare"),
          "type": .string("IPv4"),
          "filter": .string("disabled"),
          "cache": .string("enabled"),
          "experimentalFlag": .object(["retry": .number(3), "tag": .string("keep")]),
        ]),
        disabled: false
      ),
      SubscriptionProcess(
        type: "Regex Filter",
        id: "rf-inline",
        customName: nil,
        args: .object([
          "keep": .bool(true),
          "regex": .array([.string("HK|香港")]),
          "futureRuleMeta": .string("preserve-me"),
        ]),
        disabled: false
      ),
    ]

    let listBinding = Binding(get: { processes }, set: { processes = $0 })

    // 验证 Resolve Domain 实时写回
    let rdoProcessBinding = ProcessChainBinding.makeProcessBinding(
      for: processes[0],
      fallbackIndex: 0,
      processes: listBinding
    )
    let rdoDraftBinding = ProcessChainBinding.makeVisualDraftBinding(for: rdoProcessBinding)

    guard case .resolveDomain(var rdoDraft) = rdoDraftBinding.wrappedValue else {
      Issue.record("Resolve Domain 应解析为 .resolveDomain 草稿")
      return
    }
    rdoDraft.provider = .ali
    rdoDraft.type = .ipv6
    rdoDraft.filter = .removeFailed
    rdoDraftBinding.wrappedValue = .resolveDomain(rdoDraft)

    let rdoArgs = processes[0].args?.objectValue ?? [:]
    #expect(rdoArgs["provider"] == .string("Ali"))
    #expect(rdoArgs["type"] == .string("IPv6"))
    #expect(rdoArgs["filter"] == .string("removeFailed"))
    #expect(rdoArgs["experimentalFlag"] == .object(["retry": .number(3), "tag": .string("keep")]))
    #expect(processes[0].customName == "自定义解析")
    #expect(processes[0].id == "rdo-inline")

    // 验证 Regex Filter 实时写回
    let rfProcessBinding = ProcessChainBinding.makeProcessBinding(
      for: processes[1],
      fallbackIndex: 1,
      processes: listBinding
    )
    let rfDraftBinding = ProcessChainBinding.makeVisualDraftBinding(for: rfProcessBinding)

    guard case .regexFilter(var rfDraft) = rfDraftBinding.wrappedValue else {
      Issue.record("Regex Filter 应解析为 .regexFilter 草稿")
      return
    }
    rfDraft.keep = false
    rfDraft.rules.append(RegexPatternRule(pattern: "过期|剩余"))
    rfDraftBinding.wrappedValue = .regexFilter(rfDraft)

    let rfArgs = processes[1].args?.objectValue ?? [:]
    #expect(rfArgs["keep"] == .bool(false))
    #expect(rfArgs["regex"] == .array([.string("HK|香港"), .string("过期|剩余")]))
    #expect(rfArgs["futureRuleMeta"] == .string("preserve-me"))
  }

  // MARK: - 3. 内联脚本表单双向绑定 + 未知扩展字段保留

  @Test
  func makeScriptDraftBinding本地与远程模式实时同步并无损保留未知扩展字段() {
    var processes: [SubscriptionProcess] = [
      SubscriptionProcess(
        type: "Script Operator",
        id: "script-inline",
        customName: "节点加工脚本",
        args: .object([
          "mode": .string("script"),
          "content": .string("function operator(proxies) { return proxies }"),
          "editorLanguage": .string("javascript"),
          "arguments": .object(["region": .string("HK")]),
          "customRunnerHint": .string("sandbox-v2"),
        ]),
        disabled: false
      )
    ]

    let listBinding = Binding(get: { processes }, set: { processes = $0 })
    let processBinding = ProcessChainBinding.makeProcessBinding(
      for: processes[0],
      fallbackIndex: 0,
      processes: listBinding
    )
    let scriptBinding = ProcessChainBinding.makeScriptDraftBinding(for: processBinding)

    var draft = scriptBinding.wrappedValue
    draft.editorLanguage = "typescript"
    draft.scriptContent = "async function operator(proxies) { return proxies.slice(0, 10) }"
    draft.parameters.append(ScriptProcessParameter(key: "strict", value: "", isFlag: true))
    scriptBinding.wrappedValue = draft

    let updatedArgs = processes[0].args?.objectValue ?? [:]
    #expect(updatedArgs["mode"] == .string("script"))
    #expect(updatedArgs["editorLanguage"] == .string("typescript"))
    #expect(
      updatedArgs["content"]
        == .string("async function operator(proxies) { return proxies.slice(0, 10) }")
    )
    #expect(
      updatedArgs["arguments"]
        == .object(["region": .string("HK"), "strict": .bool(true)])
    )
    #expect(updatedArgs["customRunnerHint"] == .string("sandbox-v2"))
    #expect(processes[0].customName == "节点加工脚本")
  }

  // MARK: - 4. 单步「表单 ↔ JSON」双向同步与未知扩展字段往返保留

  @Test
  func 单步表单与JSON双向切换往返保留未知扩展字段且非法JSON不破坏原步骤() throws {
    let initial = SubscriptionProcess(
      type: "Flag Operator",
      id: "flag-step",
      customName: "国家旗帜",
      args: .object([
        "mode": .string("add"),
        "tw": .string("cn"),
        "preservedKey": .string("keep-through-json"),
      ]),
      disabled: false
    )

    // 1. 导出单步 JSON
    let encodedJSON = InlineProcessJSONContract.encodeArguments(of: initial)
    #expect(encodedJSON.contains("\"preservedKey\""))
    #expect(encodedJSON.contains("\"keep-through-json\""))

    // 2. 在单步 JSON 中修改已知字段并注入新扩展字段
    let editedJSON = """
      {
        "mode": "add",
        "tw": "ws",
        "preservedKey": "keep-through-json",
        "nestedExt": { "level": 2 }
      }
      """
    let synced = try InlineProcessJSONContract.synchronizeFromJSON(editedJSON, into: initial)
    #expect(synced.process.id == "flag-step")
    #expect(synced.process.customName == "国家旗帜")
    #expect(synced.process.args?.objectValue?["tw"] == .string("ws"))
    #expect(synced.process.args?.objectValue?["nestedExt"] == .object(["level": .number(2)]))

    // 3. 切回可视化表单再修改 mode，验证全部未知扩展字段依然存在
    guard case .flag(var flagDraft) = OperatorArgumentsContract.draft(from: synced.process) else {
      Issue.record("Flag Operator 应解析为 .flag 草稿")
      return
    }
    #expect(flagDraft.tw == .ws)
    flagDraft.mode = .remove
    let afterFormEdit = OperatorArgumentsContract.applying(.flag(flagDraft), to: synced.process)
    #expect(afterFormEdit.args?.objectValue?["mode"] == .string("remove"))
    #expect(afterFormEdit.args?.objectValue?["preservedKey"] == .string("keep-through-json"))
    #expect(afterFormEdit.args?.objectValue?["nestedExt"] == .object(["level": .number(2)]))

    // 4. 非法 JSON 抛错，不破坏已有步骤
    #expect(throws: Error.self) {
      _ = try InlineProcessJSONContract.applyingArgumentsJSON("{ broken json", to: afterFormEdit)
    }
  }

  // MARK: - 5. 整链「可视化管线 ↔ JSON 原文」+ 后端扩展处理器无损往返

  @Test
  func 整链可视化与JSON双向往返完整保留标准处理器与未知扩展处理器() throws {
    let originalChain: [SubscriptionProcess] = [
      SubscriptionProcess(
        type: "Handle Duplicate Operator",
        id: "dup-1",
        customName: "重名编号",
        args: .object([
          "action": .string("rename"),
          "link": .string("-"),
          "position": .string("back"),
          "template": .string("0 1 2 3 4 5 6 7 8 9"),
          "field": .array([.string("name")]),
          "extMeta": .bool(true),
        ]),
        disabled: false
      ),
      SubscriptionProcess(
        type: "Custom Backend Plugin",
        id: "plugin-1",
        customName: "未知扩展步骤",
        args: .object([
          "endpoint": .string("https://plugin.example.com"),
          "weights": .array([.number(1), .number(2)]),
        ]),
        disabled: true
      ),
    ]

    let rawJSON = ProcessChainJSONSync.encode(originalChain)
    let decoded = try ProcessChainJSONSync.decode(rawJSON)
    #expect(decoded.count == 2)
    #expect(decoded[0].args?.objectValue?["extMeta"] == .bool(true))
    #expect(decoded[1].type == "Custom Backend Plugin")
    #expect(decoded[1].disabled == true)
    #expect(
      decoded[1].args?.objectValue?["weights"] == .array([.number(1), .number(2)])
    )

    // 单步预览排除下标计算正确
    let excludedAfterFirst = ProcessChainJSONSync.excludedIDsForStepPreview(
      processes: decoded,
      throughIndex: 0
    )
    #expect(excludedAfterFirst == ["plugin-1"])
  }

  // MARK: - 6. 桌面两列快捷配置实时写回契约验证

  @Test
  func 快捷配置两列平铺点击设值与二次重置均实时写回且保留未知扩展字段() {
    var draft = QuickSettingDraft(
      id: "qs-desktop",
      preservedArguments: ["vendorExtra": .string("keep")]
    )
    #expect(draft.configuredCount == 0)

    // 模拟点击二态/三态/枚举选项直接设值
    draft.setValue("ENABLED", for: .udp)
    draft.setValue("on", for: .blockQuic)
    draft.setValue("prefer-v6", for: .ipVersion)
    #expect(draft.configuredCount == 3)
    #expect(draft.isConfigured(.udp))
    #expect(draft.value(for: .blockQuic) == "on")
    #expect(draft.value(for: .ipVersion) == "prefer-v6")

    // 模拟再次点击当前高亮项移除覆写
    draft.remove(.udp)
    #expect(!draft.isConfigured(.udp))
    #expect(draft.configuredCount == 2)

    let process = QuickSettingContract.makeProcess(from: draft)
    #expect(process.args?.objectValue?["udp"] == .string("DEFAULT"))
    #expect(process.args?.objectValue?["block-quic"] == .string("on"))
    #expect(process.args?.objectValue?["ip-version"] == .string("prefer-v6"))
    #expect(process.args?.objectValue?["vendorExtra"] == .string("keep"))
  }
}
