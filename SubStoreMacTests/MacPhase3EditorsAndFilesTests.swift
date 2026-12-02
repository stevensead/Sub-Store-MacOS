import AppKit
import Foundation
import Testing

@testable import SubStoreMac

struct MacPhase3EditorsAndFilesTests {
  // MARK: - 1. 订阅 / 组合顶层未知扩展字段无损保留

  @Test func subscriptionDraftPreservesUnknownTopLevelFieldsThroughRoundTrip() throws {
    let rawJSON = """
      {
        "name": "airport-main",
        "displayName": "主力机场",
        "source": "remote",
        "url": "https://example.com/sub",
        "process": [
          {
            "type": "Quick Setting Operator",
            "args": {
              "useless": "ENABLED",
              "udp": "ENABLED",
              "ecn": "ENABLED",
              "futureQuickFlag": "keep-me"
            }
          }
        ],
        "x-future-meta": { "tier": "vip", "weight": 3 },
        "customFlag": true
      }
      """

    let subscription = try JSONDecoder().decode(Subscription.self, from: Data(rawJSON.utf8))
    #expect(subscription.preservedFields["customFlag"] == .bool(true))
    #expect(
      subscription.preservedFields["x-future-meta"]
        == .object(["tier": .string("vip"), "weight": .number(3)])
    )

    var draft = SubscriptionDraft(subscription: subscription)
    draft.displayName = "主力机场（已改）"
    draft.quickSetting.setValue("on", for: .blockQuic)

    let encoded = try JSONEncoder().encode(SubscriptionPatchRequest(draft: draft))
    let decodedObject = try JSONDecoder().decode([String: JSONValue].self, from: encoded)
    #expect(decodedObject["displayName"] == .string("主力机场（已改）"))
    #expect(decodedObject["customFlag"] == .bool(true))
    #expect(
      decodedObject["x-future-meta"]
        == .object(["tier": .string("vip"), "weight": .number(3)])
    )

    // 验证 Quick Setting Operator 始终位于首位且保留未知参数与 ecn 规范化
    let processes = try #require(decodedObject["process"]?.arrayValue)
    let firstProcess = try #require(processes.first?.objectValue)
    #expect(firstProcess["type"] == .string("Quick Setting Operator"))
    let quickArgs = try #require(firstProcess["args"]?.objectValue)
    #expect(quickArgs["ecn"] == .string("on"))
    #expect(quickArgs["block-quic"] == .string("on"))
    #expect(quickArgs["futureQuickFlag"] == .string("keep-me"))
  }

  @Test func collectionDraftPreservesUnknownTopLevelFields() throws {
    let rawJSON = """
      {
        "name": "daily-mix",
        "displayName": "日常组合",
        "subscriptions": ["sub-a", "sub-b"],
        "subscriptionTags": ["香港"],
        "firstSubFlow": true,
        "process": [],
        "vendorExt": "v9"
      }
      """

    let collection = try JSONDecoder().decode(Collection.self, from: Data(rawJSON.utf8))
    #expect(collection.preservedFields["vendorExt"] == .string("v9"))

    var draft = SubscriptionDraft(collection: collection)
    draft.subscriptions = ["sub-b", "sub-a"]

    let encoded = try JSONEncoder().encode(CollectionPatchRequest(draft: draft))
    let obj = try JSONDecoder().decode([String: JSONValue].self, from: encoded)
    #expect(obj["vendorExt"] == .string("v9"))
    #expect(obj["subscriptions"] == .array([.string("sub-b"), .string("sub-a")]))
  }

  // MARK: - 2. 文件 & Mihomo 顶层未知扩展字段无损保留与多来源切换暂存

  @Test func fileDraftPreservesUnknownTopLevelFieldsAndMihomoSourceCache() throws {
    let rawJSON = """
      {
        "name": "mihomo-main.yaml",
        "type": "mihomoConfig",
        "sourceType": "subscription",
        "sourceName": "sub-hk",
        "editorLanguage": "yaml",
        "process": [],
        "extraBackendHint": 42
      }
      """

    let file = try JSONDecoder().decode(FileDefinition.self, from: Data(rawJSON.utf8))
    #expect(file.preservedFields["extraBackendHint"] == .number(42))

    var draft = FileDraft(file: file)
    #expect(draft.kind == .mihomo)
    #expect(draft.sourceType == .subscription)
    #expect(draft.sourceName == "sub-hk")

    // 切换至组合订阅并选择名称，再切回单条订阅不丢失原选择
    draft.selectMihomoSourceType(.collection)
    #expect(draft.sourceName.isEmpty)
    draft.sourceName = "col-all"
    draft.selectMihomoSourceType(.subscription)
    #expect(draft.sourceName == "sub-hk")
    draft.selectMihomoSourceType(.collection)
    #expect(draft.sourceName == "col-all")

    let encoded = try JSONEncoder().encode(FileWriteRequest(draft: draft))
    let obj = try JSONDecoder().decode([String: JSONValue].self, from: encoded)
    #expect(obj["extraBackendHint"] == .number(42))
    #expect(obj["sourceType"] == .string("collection"))
    #expect(obj["sourceName"] == .string("col-all"))
  }

  // MARK: - 3. 14 类处理器全目录覆盖与往返零字段丢失

  @Test func allFourteenProcessDefinitionsCoverVisualAndScriptOperators() throws {
    #expect(ProcessDefinition.all.count == 14)

    var visualCount = 0
    var scriptCount = 0

    for definition in ProcessDefinition.all {
      var process = definition.makeProcess()
      #expect(process.id?.isEmpty == false)

      if ScriptProcessContract.supports(process.type) {
        scriptCount += 1
        var scriptDraft = ScriptProcessContract.draft(from: process)
        scriptDraft.mode = .script
        scriptDraft.scriptContent = ScriptProcessContract.placeholder(
          for: process.type,
          context: .subscription
        )
        scriptDraft.parameters = [
          ScriptProcessParameter(key: "region", value: "HK", isFlag: false),
          ScriptProcessParameter(key: "strict", value: "", isFlag: true),
        ]
        scriptDraft.preservedArguments["customScriptExt"] = .string("keep")

        let updated = ScriptProcessContract.applying(scriptDraft, to: process)
        let reparsed = ScriptProcessContract.draft(from: updated)
        #expect(reparsed.mode == .script)
        #expect(reparsed.parameters.count == 2)
        #expect(reparsed.preservedArguments["customScriptExt"] == .string("keep"))
      } else {
        visualCount += 1
        // 注入未知参数，验证所有支持对象参数的处理器往返零丢失
        if case .object(var dict) = process.args {
          dict["x-unknown-arg"] = .string("preserved")
          process.args = .object(dict)
        }
        let visual = OperatorArgumentsContract.draft(from: process)
        #expect(visual.supportsVisualForm)
        let updated = OperatorArgumentsContract.applying(visual, to: process)
        let jsonText = OperatorArgumentsContract.prettyJSONString(from: updated.args)
        let reparsedJSON = try OperatorArgumentsContract.parseJSONValue(from: jsonText)
        if case .object(let dict) = reparsedJSON,
          case .object(let originalDict) = process.args,
          originalDict["x-unknown-arg"] != nil
        {
          #expect(dict["x-unknown-arg"] == .string("preserved"))
        }
        #expect(!ProcessSummaryFormatter.summarize(updated).isEmpty)
      }
    }

    #expect(visualCount == 11)
    #expect(scriptCount == 3)
  }

  // MARK: - 4. 操作链可视化 / JSON 双模式同步与单步预览契约

  @Test func processChainJSONSyncRoundTripDuplicateAndStepPreview() throws {
    let step1 = SubscriptionProcess(
      type: "Flag Operator",
      id: "step-1",
      customName: "加国旗",
      args: .object(["mode": .string("add"), "tw": .string("cn"), "ext": .number(1)]),
      disabled: false
    )
    let step2 = SubscriptionProcess(
      type: "Sort Operator",
      id: "step-2",
      customName: nil,
      args: .string("asc"),
      disabled: false
    )
    let step3 = SubscriptionProcess(
      type: "Response Transformer",
      id: "step-3",
      customName: "改响应头",
      args: .object(["mode": .string("script"), "content": .string("$res.status = 200")]),
      disabled: false
    )

    let encoded = ProcessChainJSONSync.encode([step1, step2, step3])
    let decoded = try ProcessChainJSONSync.decode(encoded)
    #expect(decoded == [step1, step2, step3])

    // 复制步骤应生成不冲突新 ID 且保留全部参数
    let copied = ProcessChainJSONSync.duplicate(
      step1,
      existingIDs: Set(decoded.compactMap(\.id))
    )
    #expect(copied.id != step1.id)
    #expect(copied.args == step1.args)
    #expect(copied.customName == step1.customName)

    // 单步预览至第 1 步（index 0）时，排除后续步骤并遵守 Response Transformer 不可预览规则
    let excludedAfterStep1 = ProcessChainJSONSync.excludedIDsForStepPreview(
      processes: decoded,
      throughIndex: 0
    )
    #expect(excludedAfterStep1 == Set(["step-2", "step-3"]))
    let previewed = ProcessPreviewContract.processesForPreview(
      decoded,
      excluding: excludedAfterStep1
    )
    #expect(previewed.map(\.id) == ["step-1"])

    // 重复或缺失 ID 的 JSON 解码后自动去重补齐
    let dupJSON = """
      [
        { "type": "Sort Operator", "id": "dup", "args": "asc" },
        { "type": "Sort Operator", "id": "dup", "args": "desc" },
        { "type": "Sort Operator", "args": "random" }
      ]
      """
    let normalized = try ProcessChainJSONSync.decode(dupJSON)
    #expect(normalized.count == 3)
    #expect(Set(normalized.compactMap(\.id)).count == 3)

    // 非法 JSON 抛错
    #expect(throws: ProcessChainJSONSync.SyncError.invalidJSON) {
      _ = try ProcessChainJSONSync.decode("{broken json")
    }
  }

  // MARK: - 5. AppKit 正则输入框与代码格式化器校验

  @MainActor
  @Test func regexSafeTextFieldDisablesSmartSubstitutions() {
    let textView = NSTextView()
    textView.isAutomaticQuoteSubstitutionEnabled = true
    textView.isAutomaticDashSubstitutionEnabled = true
    textView.isAutomaticTextReplacementEnabled = true
    textView.isContinuousSpellCheckingEnabled = true

    RegexSafeTextField.Coordinator.configureCodeTextView(textView)

    #expect(textView.isAutomaticQuoteSubstitutionEnabled == false)
    #expect(textView.isAutomaticDashSubstitutionEnabled == false)
    #expect(textView.isAutomaticTextReplacementEnabled == false)
    #expect(textView.isContinuousSpellCheckingEnabled == false)
    #expect(textView.isGrammarCheckingEnabled == false)
    #expect(textView.smartInsertDeleteEnabled == false)
  }

  @Test func codeFormatterFormatsJSONAndValidatesSyntax() throws {
    let raw = #"{"b":1,"a":[true,false]}"#
    let result = try SubStoreCodeFormatter.format(raw, language: .json)
    #expect(result.formatted.contains("\n"))
    let validation = SubStoreCodeFormatter.validate(result.formatted, language: .json)
    #expect(validation.isValid)

    let badValidation = SubStoreCodeFormatter.validate("{invalid", language: .json)
    #expect(!badValidation.isValid)
  }

  @MainActor
  @Test func fileEditorValidationAndFilePreviewContractWorkAsExpected() {
    let store = FilesStore()
    var invalidRegular = FileDraft(kind: .regular)
    invalidRegular.name = "bad/name"
    #expect(store.validationIssue(for: invalidRegular) != nil)

    var remoteRegular = FileDraft(kind: .regular)
    remoteRegular.name = "rules.yaml"
    remoteRegular.source = .remote
    remoteRegular.url = ""
    #expect(store.validationIssue(for: remoteRegular) != nil)
    remoteRegular.url = "https://example.com/rules.yaml"
    #expect(store.validationIssue(for: remoteRegular) == nil)

    var mihomo = FileDraft(kind: .mihomo)
    mihomo.name = "clash.yaml"
    mihomo.sourceType = .subscription
    mihomo.sourceName = ""
    #expect(store.validationIssue(for: mihomo) != nil)
    mihomo.sourceName = "airport-a"
    #expect(store.validationIssue(for: mihomo) == nil)

    let preview = FilePreviewResult(
      original: "port: 7890\nmode: rule",
      processed: "port: 7890\nmode: rule\nproxies:\n  - name: HK-01"
    )
    #expect(FilePreviewContract.content(preview, side: .original).contains("7890"))
    #expect(
      FilePreviewContract.filteredContent(
        FilePreviewContract.content(preview, side: .processed),
        query: "HK-01"
      ) == "  - name: HK-01"
    )
  }
}
