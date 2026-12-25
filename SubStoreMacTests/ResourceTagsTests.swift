import Foundation
import Testing

@testable import SubStoreMac

struct ResourceTagsTests {
  private let baseURL = URL(string: "https://example.com")!

  @Test
  func 标签文本会去空白去重并保留顺序() {
    #expect(ResourceTags.parse(" SO, Surge, SO, , iOS ") == ["SO", "Surge", "iOS"])
    #expect(ResourceTags.format([" SO ", "Surge", "SO", ""]) == "SO, Surge")
  }

  @Test
  func 标签建议会优先保留当前选择顺序() {
    #expect(
      ResourceTags.merged(
        ["Surge", "机场", "SO"],
        selected: ["SO", "iOS"]
      ) == ["SO", "iOS", "Surge", "机场"]
    )
  }

  @Test
  func orderedUniqueTags按首次出现顺序保序去重且过滤空字符串不做字母排序() {
    let result = orderedUniqueTags([
      ["Demo", "S2", ""],
      ["Surge", "   ", "S1", "Demo"],
      ["Flower", "S2"],
    ])
    #expect(result == ["Demo", "S2", "Surge", "S1", "Flower"])
  }

  @Test
  func backendEnvironment准确探测tags能力() throws {
    let modern = try JSONDecoder().decode(
      BackendEnvironment.self,
      from: Data(
        """
        {
          "backend": "Node",
          "version": "2.46.1",
          "feature": { "archive": true, "share": true, "tags": true }
        }
        """.utf8
      )
    )
    #expect(modern.capabilities.tags)
    #expect(modern.supportsTags)

    let legacy = try JSONDecoder().decode(
      BackendEnvironment.self,
      from: Data(
        """
        {
          "backend": "Node",
          "version": "2.45.0",
          "feature": { "archive": true, "share": false }
        }
        """.utf8
      )
    )
    #expect(!legacy.capabilities.tags)
    #expect(!legacy.supportsTags)
  }

  @Test
  func remoteSettings解码tagOrder与customTags并兼容逗号分隔脏数据() throws {
    let arraySettings = try JSONDecoder().decode(
      RemoteSettings.self,
      from: Data(
        """
        {
          "tagOrder": ["  Alpha ", "Beta", "Alpha", "", 123],
          "customTags": ["Custom1", " Custom2 ", "Custom1"]
        }
        """.utf8
      )
    )
    #expect(arraySettings.hasTagOrderField)
    #expect(arraySettings.hasCustomTagsField)
    #expect(arraySettings.tagOrder == ["Alpha", "Beta"])
    #expect(arraySettings.customTags == ["Custom1", "Custom2"])

    let legacyStringSettings = try JSONDecoder().decode(
      RemoteSettings.self,
      from: Data(
        """
        {
          "tagOrder": " Gamma , Alpha, Gamma, ",
          "customTags": "Spare, Unused, Spare"
        }
        """.utf8
      )
    )
    #expect(legacyStringSettings.tagOrder == ["Gamma", "Alpha"])
    #expect(legacyStringSettings.customTags == ["Spare", "Unused"])
  }

  @Test
  @MainActor
  func 全局tagOrder排序统一作用于订阅文件产物分享与归档() async {
    let globalOrder = ["VIP", "HK", "JP"]

    let subTags = sortTagsByGlobalOrder(["US", "JP", "VIP", "SG", "HK"], tagOrder: globalOrder)
    #expect(subTags == ["VIP", "HK", "JP", "US", "SG"])

    let client = RecordingTagAPIClient()
    await client.enqueueRoute(
      .get,
      ["api", "archives"],
      json: """
        {
          "status": "success",
          "data": [
            { "id": "a1", "itemType": "sub", "name": "sub1", "tag": ["Beta", "JP"] },
            { "id": "a2", "itemType": "file", "name": "file1", "tag": ["VIP", "HK"] }
          ]
        }
        """
    )
    let archivesStore = ArchivesStore()
    archivesStore.configure(client: client, baseURL: baseURL)
    await archivesStore.load(force: true)
    #expect(archivesStore.tags(orderedBy: globalOrder) == ["VIP", "HK", "JP", "Beta"])
  }

  @Test
  func 跨模块标签收集支持展示来源角标且关联订阅标签场景关闭跨模块建议() {
    let subs = [
      Subscription(name: "s1", source: .remote, tag: ["SubOnly", "Shared"], process: [])
    ]
    let collections = [
      Collection(name: "c1", process: [], subscriptions: [], subscriptionTags: ["LinkRef"])
    ]
    let files = [FileDefinition(name: "f1", tag: ["FileOnly", "Shared"])]
    let artifacts = [Artifact(name: "a1", tag: ["ArtifactOnly"])]
    let shares = [ShareRecord(type: .subscription, name: "s1", tag: ["ShareOnly"], token: "t1")]

    let withOtherModules = ResourceTags.collectCrossModuleTags(
      currentModule: .subCol,
      subs: subs,
      collections: collections,
      shares: shares,
      files: files,
      artifacts: artifacts,
      tagOrder: ["FileOnly", "SubOnly", "UnusedCustom"],
      customTags: ["UnusedCustom"],
      includeShares: true,
      includeOtherModules: true
    )
    #expect(withOtherModules.currentTags == ["SubOnly", "UnusedCustom", "Shared", "LinkRef"])
    #expect(withOtherModules.otherTags.map(\.name) == ["FileOnly", "ShareOnly", "ArtifactOnly"])
    #expect(withOtherModules.otherTags.first?.modules == [.file])

    // 组合订阅选择 subscriptionTags（关联订阅标签）时关闭跨模块建议与未使用自定义标签
    let linkTagMode = ResourceTags.collectCrossModuleTags(
      currentModule: .subCol,
      subs: subs,
      collections: collections,
      shares: shares,
      files: files,
      artifacts: artifacts,
      tagOrder: ["FileOnly", "SubOnly", "UnusedCustom"],
      customTags: ["UnusedCustom"],
      includeShares: true,
      includeOtherModules: false
    )
    #expect(linkTagMode.currentTags == ["SubOnly", "Shared", "LinkRef"])
    #expect(linkTagMode.otherTags.isEmpty)
  }

  @Test
  func tagService完整编解码七个原子端点且精确透传expectedImpact与冲突错误() async throws {
    let client = RecordingTagAPIClient()
    let service = TagService(client: client)

    // 1. GET /api/tags
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": {
          "tags": [
            {
              "name": "HK",
              "count": 3,
              "modules": { "subs": 1, "collections": 1, "shares": 0, "files": 1, "artifacts": 0 },
              "subscriptionTagRefs": 2
            }
          ],
          "tagOrder": ["HK"],
          "customTags": ["Unused"]
        }
      }
      """
    )
    let summary = try await service.getSummary(baseURL: baseURL)
    #expect(summary.tags.count == 1)
    #expect(summary.tags[0].subscriptionTagRefs == 2)
    #expect(summary.tagOrder == ["HK"])
    #expect(summary.customTags == ["Unused"])

    // 2. POST /api/tags
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": { "tag": "NewTag", "customTags": ["Unused", "NewTag"], "tagOrder": ["HK", "NewTag"] }
      }
      """,
      statusCode: 201
    )
    let created = try await service.createTag(name: "NewTag", baseURL: baseURL)
    #expect(created.tag == "NewTag")
    #expect(created.customTags == ["Unused", "NewTag"])

    // 3. POST /api/tags/preview
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": {
          "items": [
            { "scope": "subs", "name": "机场A (subA)" },
            { "scope": "collections", "name": "组合1", "subscriptionTags": true }
          ],
          "collections": [
            { "name": "组合1", "added": ["subB"], "removed": ["subA"], "shares": ["分享1"] }
          ]
        }
      }
      """
    )
    let impact = try await service.preview(.rename(from: "HK", to: "HongKong"), baseURL: baseURL)
    #expect(impact.items.count == 2)
    #expect(impact.subscriptionTagReferenceCount == 1)
    #expect(impact.collections.first?.shares == ["分享1"])

    // 4. POST /api/tags/rename (验证 expectedImpact 编码不含 subscriptionTags: null)
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": {
          "action": "rename",
          "from": "HK",
          "to": "HongKong",
          "scopes": ["subs", "collections", "shares", "files", "artifacts"],
          "updatedCounts": { "subs": 1, "collections": 0, "subscriptionTags": 1, "shares": 0, "files": 0, "artifacts": 0 },
          "totalUpdated": 2,
          "tagOrder": ["HongKong"],
          "customTags": ["Unused"]
        }
      }
      """
    )
    let renamed = try await service.rename(
      from: "HK",
      to: "HongKong",
      expectedImpact: impact,
      baseURL: baseURL
    )
    #expect(renamed.totalUpdated == 2)
    #expect(renamed.tagOrder == ["HongKong"])

    let renameRequest = try #require(await client.recordedRequests.last)
    #expect(renameRequest.pathSegments == ["api", "tags", "rename"])
    let renameBody = try #require(renameRequest.body)
    let renameJSON = try #require(
      JSONSerialization.jsonObject(with: renameBody) as? [String: Any]
    )
    let expectedImpactDict = try #require(renameJSON["expectedImpact"] as? [String: Any])
    let itemsArray = try #require(expectedImpactDict["items"] as? [[String: Any]])
    #expect(itemsArray[0]["subscriptionTags"] == nil)
    #expect(itemsArray[1]["subscriptionTags"] as? Bool == true)

    // 5. POST /api/tags/merge 遇到 400 TAG_IMPACT_CHANGED
    await client.enqueueJSON(
      """
      {
        "status": "failed",
        "error": {
          "code": "TAG_IMPACT_CHANGED",
          "type": "RequestInvalidError",
          "message": "受影响的条目已变化，请重新查看后再提交"
        }
      }
      """,
      statusCode: 400
    )
    do {
      _ = try await service.merge(
        sources: ["A", "B"],
        target: "C",
        expectedImpact: impact,
        baseURL: baseURL
      )
      Issue.record("预期抛出 TAG_IMPACT_CHANGED 错误")
    } catch let error as NetworkError {
      #expect(error.isTagImpactChanged)
    }

    // 6. POST /api/tags/delete
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": {
          "action": "delete",
          "tags": ["Obsolete"],
          "scopes": ["subs", "collections", "shares", "files", "artifacts"],
          "updatedCounts": { "subs": 1, "collections": 0, "subscriptionTags": 0, "shares": 0, "files": 0, "artifacts": 0 },
          "totalUpdated": 1,
          "tagOrder": [],
          "customTags": []
        }
      }
      """
    )
    let deleted = try await service.delete(
      tags: ["Obsolete"],
      expectedImpact: TagImpact(items: [], collections: []),
      baseURL: baseURL
    )
    #expect(deleted.action == "delete")
    #expect(deleted.totalUpdated == 1)

    // 7. POST /api/tags/order
    await client.enqueueJSON(
      """
      {
        "status": "success",
        "data": { "tagOrder": ["JP", "HK"] }
      }
      """
    )
    let ordered = try await service.updateOrder(tagOrder: ["JP", "HK"], baseURL: baseURL)
    #expect(ordered.tagOrder == ["JP", "HK"])
  }

  @Test
  @MainActor
  func 新后端标签变更冲突自动刷新预览且成功后同步本地内存筛选器草稿且刷新失败不回滚() async {
    let client = RecordingTagAPIClient()
    let tabStores = AppTabStores()
    let syncBus = ResourceSyncBus()
    let profile = BackendProfile(
      id: UUID(),
      name: "Modern",
      baseURL: baseURL,
      shareBaseURL: nil,
      createdAt: .now
    )
    tabStores.bindContext("modern-ctx", client: client, profile: profile)

    // 预置初始数据（通过一次 load 写入各 store）
    await client.enqueueRoute(
      .get, ["api", "subs"],
      json: """
        {"status":"success","data":[{"name":"sub1","source":"remote","url":"https://a.test","tag":["Old","Keep"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "collections"],
      json: """
        {"status":"success","data":[{"name":"col1","subscriptions":[],"subscriptionTags":["Old"],"tag":["Old"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "files"],
      json: """
        {"status":"success","data":[{"name":"file1","tag":["Old"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "artifacts"],
      json: """
        {"status":"success","data":[{"name":"art1","tag":["Old"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "tokens"],
      json: """
        {"status":"success","data":[{"type":"sub","name":"sub1","token":"tk1","tag":["Old"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "settings"],
      json: """
        {"status":"success","data":{"tagOrder":["Old","Keep"],"customTags":["Old"]}}
        """)

    await tabStores.subscriptions.load(force: true)
    await tabStores.files.load(force: true)
    await tabStores.artifacts.load(force: true)
    await tabStores.shares.load(force: true)
    await tabStores.settings.load(force: true)

    tabStores.subscriptions.listFilter = .tag("Old")
    tabStores.files.listFilter = .tag("Old")
    tabStores.artifacts.listFilter = .tag("Old")
    tabStores.shares.listFilter = .tag("Old")

    let controller = TagManagerController(
      client: client,
      baseURL: baseURL,
      supportsTagsAPI: true,
      includeShares: true,
      tabStores: tabStores,
      syncBus: syncBus,
      previewDebounceDuration: .zero
    )

    // 首次 preview
    await client.enqueueRoute(
      .post, ["api", "tags", "preview"],
      json: """
        {"status":"success","data":{"items":[{"scope":"subs","name":"sub1"}],"collections":[]}}
        """)
    controller.schedulePreview(for: .rename(from: "Old", to: "New"))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(controller.currentImpact?.items.count == 1)

    // 首次提交返回 TAG_IMPACT_CHANGED，触发自动重新 preview
    await client.enqueueRoute(
      .post,
      ["api", "tags", "rename"],
      json: """
        {"status":"failed","error":{"code":"TAG_IMPACT_CHANGED","message":"受影响条目已变化"}}
        """,
      statusCode: 400
    )
    await client.enqueueRoute(
      .post, ["api", "tags", "preview"],
      json: """
        {"status":"success","data":{"items":[{"scope":"subs","name":"sub1"},{"scope":"files","name":"file1"}],"collections":[]}}
        """)
    let conflictOutcome = await controller.commitMutation(.rename(from: "Old", to: "New"))
    if case .impactChanged = conflictOutcome {
      // 预期
    } else {
      Issue.record("预期返回 impactChanged，实际: \(conflictOutcome)")
    }
    #expect(controller.impactConflictNotice != nil)
    #expect(controller.currentImpact?.items.count == 2)

    // 第二次提交成功，但后续 GET /api/subs 失败 -> 验证本地变更已立即生效且不回滚！
    await client.enqueueRoute(
      .post, ["api", "tags", "rename"],
      json: """
        {
          "status":"success",
          "data":{
            "action":"rename",
            "from":"Old",
            "to":"New",
            "scopes":["subs","collections","shares","files","artifacts"],
            "updatedCounts":{"subs":1,"collections":1,"subscriptionTags":1,"shares":1,"files":1,"artifacts":1},
            "totalUpdated":5,
            "tagOrder":["New","Keep"],
            "customTags":["New"]
          }
        }
        """)
    await client.enqueueRoute(
      .get,
      ["api", "subs"],
      json: """
        {"status":"failed","error":{"message":"临时网络波动"}}
        """,
      statusCode: 500
    )
    await client.enqueueRoute(
      .get, ["api", "collections"],
      json: """
        {"status":"success","data":[{"name":"col1","subscriptions":[],"subscriptionTags":["New"],"tag":["New"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "files"],
      json: """
        {"status":"success","data":[{"name":"file1","tag":["New"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "artifacts"],
      json: """
        {"status":"success","data":[{"name":"art1","tag":["New"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "tokens"],
      json: """
        {"status":"success","data":[{"type":"sub","name":"sub1","token":"tk1","tag":["New"]}]}
        """)

    let commitOutcome = await controller.commitMutation(.rename(from: "Old", to: "New"))
    #expect(commitOutcome == .succeeded(totalUpdated: 5, refreshFailed: true))
    #expect(tabStores.subscriptions.subscriptions.first?.tag == ["New", "Keep"])
    #expect(tabStores.subscriptions.collections.first?.tag == ["New"])
    #expect(tabStores.subscriptions.collections.first?.subscriptionTags == ["New"])
    #expect(tabStores.subscriptions.listFilter == .tag("New"))
    #expect(tabStores.files.listFilter == .tag("New"))
    #expect(tabStores.artifacts.listFilter == .tag("New"))
    #expect(tabStores.shares.listFilter == .tag("New"))
    #expect(tabStores.settings.tagOrder == ["New", "Keep"])
    #expect(syncBus.tagMutationRevision == 1)
    #expect(syncBus.lastTagMutationEvent?.mutation == .rename(from: "Old", to: "New"))

    // 验证未关闭编辑器草稿同步语义（rename / merge / delete）
    let draftTags = ResourceTags.transformText(
      "Old, Keep", mutation: .rename(from: "Old", to: "New"))
    #expect(draftTags == "New, Keep")
    let mergedDraft = ResourceTags.transformText(
      "A, B, Keep",
      mutation: .merge(sources: ["A", "B"], target: "Unified")
    )
    #expect(mergedDraft == "Unified, Keep")
    let deletedDraft = ResourceTags.transformText("New, Keep", mutation: .delete(tags: ["New"]))
    #expect(deletedDraft == "Keep")

    // 验证 delete 对 listFilter 回落 .all
    tabStores.applyTagMutationLocally(TagMutationEvent(mutation: .delete(tags: ["New"])))
    #expect(tabStores.subscriptions.listFilter == .all)
    #expect(tabStores.files.listFilter == .all)
    #expect(tabStores.artifacts.listFilter == .all)
    #expect(tabStores.shares.listFilter == .all)
  }

  @Test
  @MainActor
  func 旧后端兜底路径通过逐条PATCH更新全部模块并持久化tagOrder与customTags() async {
    let client = RecordingTagAPIClient()
    let tabStores = AppTabStores()
    let syncBus = ResourceSyncBus()
    let defaults = UserDefaults(suiteName: "org.substore.tests.legacyTags.\(UUID().uuidString)")!
    let profile = BackendProfile(
      id: UUID(),
      name: "Legacy",
      baseURL: baseURL,
      shareBaseURL: nil,
      createdAt: .now
    )
    tabStores.bindContext("legacy-ctx", client: client, profile: profile)
    tabStores.settings.configure(
      client: client,
      baseURL: baseURL,
      profileID: profile.id,
      defaults: defaults
    )

    await client.enqueueRoute(
      .get, ["api", "subs"],
      json: """
        {"status":"success","data":[{"name":"sub1","source":"remote","url":"https://a.test","tag":["LegacyA","Keep"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "collections"],
      json: """
        {"status":"success","data":[{"name":"col1","subscriptions":[],"subscriptionTags":["LegacyA"],"tag":["LegacyB"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "files"],
      json: """
        {"status":"success","data":[{"name":"file1","tag":["LegacyB"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "artifacts"],
      json: """
        {"status":"success","data":[{"name":"art1","tag":["LegacyA"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "tokens"],
      json: """
        {"status":"success","data":[{"type":"sub","name":"sub1","token":"tk1","tag":["LegacyB"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "settings"],
      json: """
        {"status":"success","data":{"tagOrder":["LegacyA","LegacyB","Keep"],"customTags":["LegacyA"]}}
        """)

    await tabStores.subscriptions.load(force: true)
    await tabStores.files.load(force: true)
    await tabStores.artifacts.load(force: true)
    await tabStores.shares.load(force: true)
    await tabStores.settings.load(force: true)

    let controller = TagManagerController(
      client: client,
      baseURL: baseURL,
      supportsTagsAPI: false,
      includeShares: true,
      tabStores: tabStores,
      syncBus: syncBus,
      previewDebounceDuration: .zero
    )

    // 旧后端本地静态估算预览应立即可用
    let mergeMutation = TagMutation.merge(sources: ["LegacyA", "LegacyB"], target: "Merged")
    controller.schedulePreview(for: mergeMutation)
    #expect(controller.currentImpact?.items.count == 5)
    #expect(controller.currentImpact?.subscriptionTagReferenceCount == 1)

    // 逐条 PATCH 与分享删后重建响应
    await client.enqueueRoute(
      .get, ["api", "sub", "sub1"],
      json: """
        {"status":"success","data":{"name":"sub1","source":"remote","url":"https://a.test","tag":["LegacyA","Keep"],"process":[]}}
        """)
    await client.enqueueRoute(
      .patch, ["api", "sub", "sub1"],
      json: """
        {"status":"success","data":{"name":"sub1","source":"remote","url":"https://a.test","tag":["Merged","Keep"],"process":[]}}
        """)
    await client.enqueueRoute(
      .get, ["api", "collection", "col1"],
      json: """
        {"status":"success","data":{"name":"col1","subscriptions":[],"subscriptionTags":["LegacyA"],"tag":["LegacyB"],"process":[]}}
        """)
    await client.enqueueRoute(
      .patch, ["api", "collection", "col1"],
      json: """
        {"status":"success","data":{"name":"col1","subscriptions":[],"subscriptionTags":["Merged"],"tag":["Merged"],"process":[]}}
        """)
    await client.enqueueRoute(
      .get, ["api", "wholeFile", "file1"],
      json: """
        {"status":"success","data":{"name":"file1","type":"file","source":"local","content":"hello","tag":["LegacyB"]}}
        """)
    await client.enqueueRoute(
      .patch, ["api", "file", "file1"],
      json: """
        {"status":"success","data":{"name":"file1","type":"file","source":"local","content":"hello","tag":["Merged"]}}
        """)
    await client.enqueueRoute(
      .get, ["api", "artifact", "art1"],
      json: """
        {"status":"success","data":{"name":"art1","type":"subscription","source":"sub1","platform":"Stash","tag":["LegacyA"]}}
        """)
    await client.enqueueRoute(
      .patch, ["api", "artifact", "art1"],
      json: """
        {"status":"success","data":{"name":"art1","type":"subscription","source":"sub1","platform":"Stash","tag":["Merged"]}}
        """)
    await client.enqueueRoute(
      .delete, ["api", "token", "tk1"],
      json: """
        {"status":"success"}
        """)
    await client.enqueueRoute(
      .post, ["api", "token"],
      json: """
        {"status":"success","data":{"token":"tk1"}}
        """)
    await client.enqueueRoute(
      .patch, ["api", "settings"],
      json: """
        {"status":"success","data":{"tagOrder":["Merged","Keep"],"customTags":[]}}
        """)
    // 刷新列表
    await client.enqueueRoute(
      .get, ["api", "subs"],
      json: """
        {"status":"success","data":[{"name":"sub1","source":"remote","url":"https://a.test","tag":["Merged","Keep"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "collections"],
      json: """
        {"status":"success","data":[{"name":"col1","subscriptions":[],"subscriptionTags":["Merged"],"tag":["Merged"],"process":[]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "files"],
      json: """
        {"status":"success","data":[{"name":"file1","tag":["Merged"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "artifacts"],
      json: """
        {"status":"success","data":[{"name":"art1","tag":["Merged"]}]}
        """)
    await client.enqueueRoute(
      .get, ["api", "tokens"],
      json: """
        {"status":"success","data":[{"type":"sub","name":"sub1","token":"tk1","tag":["Merged"]}]}
        """)

    let outcome = await controller.commitMutation(mergeMutation)
    #expect(outcome == .succeeded(totalUpdated: 5, refreshFailed: false))
    #expect(tabStores.settings.tagOrder == ["Merged", "Keep"])
    #expect(tabStores.subscriptions.subscriptions.first?.tag == ["Merged", "Keep"])
    #expect(tabStores.subscriptions.collections.first?.subscriptionTags == ["Merged"])

    // 验证旧后端排序通过 PATCH /api/settings 保存
    await client.enqueueRoute(
      .patch, ["api", "settings"],
      json: """
        {"status":"success","data":{"tagOrder":["Keep","Merged"]}}
        """)
    let savedOrder = await controller.saveTagOrder(["Keep", "Merged"])
    #expect(savedOrder)
    #expect(tabStores.settings.tagOrder == ["Keep", "Merged"])
  }

  @Test
  func 设置搜索目录覆盖标签管理中英文关键词() {
    let zhResult = MacSettingsSearchCatalog.search("标签 合并")
    #expect(zhResult.matchingSections.contains(.tags))
    #expect(zhResult.matchesItem("tags.manage"))

    let enResult = MacSettingsSearchCatalog.search("tagOrder")
    #expect(enResult.matchingSections.contains(.tags))
    #expect(enResult.matchesItem("tags.order"))
  }
}

// MARK: - 测试用网络桩

private actor RecordingTagAPIClient: APIClient {
  struct RecordedRequest: Sendable {
    let method: HTTPMethod
    let pathSegments: [String]
    let body: Data?
  }

  struct StubResponse: Sendable {
    let data: Data
    let statusCode: Int
  }

  private(set) var recordedRequests: [RecordedRequest] = []
  private var sequentialQueue: [StubResponse] = []
  private var routeQueues: [String: [StubResponse]] = [:]

  func enqueueJSON(_ json: String, statusCode: Int = 200) {
    sequentialQueue.append(StubResponse(data: Data(json.utf8), statusCode: statusCode))
  }

  func enqueueRoute(
    _ method: HTTPMethod,
    _ pathSegments: [String],
    json: String,
    statusCode: Int = 200
  ) {
    let key = "\(method.rawValue):\(pathSegments.joined(separator: "/"))"
    routeQueues[key, default: []].append(
      StubResponse(data: Data(json.utf8), statusCode: statusCode)
    )
  }

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    recordedRequests.append(
      RecordedRequest(
        method: endpoint.method,
        pathSegments: endpoint.pathSegments,
        body: endpoint.body
      )
    )
    let key = "\(endpoint.method.rawValue):\(endpoint.pathSegments.joined(separator: "/"))"
    let stub: StubResponse
    if var list = routeQueues[key], !list.isEmpty {
      stub = list.removeFirst()
      routeQueues[key] = list
    } else if !sequentialQueue.isEmpty {
      stub = sequentialQueue.removeFirst()
    } else {
      throw NetworkError.httpStatus(code: 404, message: "No stub for \(key)")
    }

    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: stub.statusCode,
      httpVersion: nil,
      headerFields: ["Content-Type": "application/json"]
    )!
    return try endpoint.decode(stub.data, response)
  }
}
