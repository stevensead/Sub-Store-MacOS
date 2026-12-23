import AppKit
import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct MacUIUnificationStage1Tests {
  // MARK: - 问题 1：AppState 首次连接状态机与 canReturnToWorkspace

  @Test
  func appState首次连接中与失败态绝不暴露返回工作台且不提前污染currentProfile() async throws {
    let suiteName = "org.substore.tests.stage1.onboarding.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Stage1InMemorySecureStore()
    )
    let gate = Stage1ProbeGate()
    let client = Stage1ControlledAPIClient(gate: gate)
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    // 初始无任何已保存后端
    await appState.bootstrap()
    #expect(appState.phase == .needsConnection)
    #expect(appState.profiles.isEmpty)
    #expect(appState.currentProfile == nil)
    #expect(appState.canReturnToWorkspace == false)

    // 发起首次连接并阻塞在探测阶段（.connecting）
    appState.connect(address: "https://unreachable.example.com/magic", name: "首次尝试")
    await gate.waitUntilStarted()

    #expect(appState.phase == .connecting)
    #expect(appState.currentProfile == nil)
    #expect(appState.canReturnToWorkspace == false)

    // 令探测失败
    await gate.resume(with: .failure(NetworkError.httpStatus(code: 502, message: "网关不可达")))
    try await waitUntil {
      if case .failed = appState.phase { return true }
      return false
    }

    #expect(appState.currentProfile == nil)
    #expect(appState.profiles.isEmpty)
    #expect(appState.canReturnToWorkspace == false)

    // 无已保存后端时调用 dismissConnectionSetup 仍安全停留在 .needsConnection
    appState.dismissConnectionSetup()
    #expect(appState.phase == .needsConnection)
    #expect(appState.canReturnToWorkspace == false)
  }

  @Test
  func appState已有已连接后端时canReturnToWorkspace为true且可立即返回工作台() async throws {
    let suiteName = "org.substore.tests.stage1.return.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let profileStore = BackendProfileStore(
      defaults: defaults,
      secureStore: Stage1InMemorySecureStore()
    )
    let client = Stage1SuccessAPIClient()
    let appState = AppState(
      profileStore: profileStore,
      environmentService: EnvironmentService(client: client),
      apiClient: client
    )

    let saved = try await appState.addAndConnectBackend(
      address: "https://main.example.com/substore",
      name: "主力后端"
    )
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == saved.id)
    #expect(appState.canReturnToWorkspace == true)

    // 进入连接引导页后，应允许返回工作台并立即恢复 .connected
    appState.showConnectionSetup()
    #expect(appState.phase == .needsConnection)
    #expect(appState.canReturnToWorkspace == true)

    appState.dismissConnectionSetup()
    #expect(appState.phase == .connected)
    #expect(appState.currentProfile?.id == saved.id)
    #expect(appState.environment != nil)
  }

  // MARK: - 问题 2：自适应多列卡片网格纯函数列数与最大宽度上限契约

  @Test
  func adaptiveCardGrid响应式列数边界值与380pt最大宽度上限且宽屏无4列限制() {
    // 1 列区间：contentWidth < 590（availableWidth < 622）
    let narrow = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 320)
    #expect(narrow.contentWidth == 288)
    #expect(narrow.columnCount == 1)
    #expect(narrow.resolvedCardWidth == 288)

    let singleMax = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 621)
    #expect(singleMax.contentWidth == 589)
    #expect(singleMax.columnCount == 1)
    #expect(singleMax.resolvedCardWidth == 380)

    // 2 列区间：590..<890（availableWidth 622..<922）
    let twoColsMin = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 622)
    #expect(twoColsMin.contentWidth == 590)
    #expect(twoColsMin.columnCount == 2)
    #expect(twoColsMin.resolvedCardWidth == 290)

    let twoColsMax = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 921)
    #expect(twoColsMax.contentWidth == 889)
    #expect(twoColsMax.columnCount == 2)
    #expect(twoColsMax.resolvedCardWidth == 380)

    // 3 列区间：890..<1190（availableWidth 922..<1222）
    let threeColsMin = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 922)
    #expect(threeColsMin.contentWidth == 890)
    #expect(threeColsMin.columnCount == 3)
    #expect(threeColsMin.resolvedCardWidth == 290)

    let threeColsMax = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 1221)
    #expect(threeColsMax.contentWidth == 1189)
    #expect(threeColsMax.columnCount == 3)
    #expect(threeColsMax.resolvedCardWidth == 380)

    // 4 列区间：1190..<1490（availableWidth 1222..<1522）
    let fourColsMin = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 1222)
    #expect(fourColsMin.contentWidth == 1190)
    #expect(fourColsMin.columnCount == 4)
    #expect(fourColsMin.resolvedCardWidth == 290)

    // 宽屏 1920pt / 2560pt 自动突破 4 列上限，且单卡严格 <= 380pt
    let fullHD = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 1920)
    #expect(fullHD.columnCount == 6)
    #expect(fullHD.resolvedCardWidth <= 380)

    let wide2560 = SubStoreAdaptiveCardGridLayout.calculate(availableWidth: 2560)
    #expect(wide2560.columnCount == 8)
    #expect(wide2560.resolvedCardWidth <= 380)
  }

  // MARK: - 问题 6：CodeEditorScrollView 非零布局、6 色语法高亮与格式化

  @Test
  func codeEditorScrollView非零布局与尺寸变更后textView及textContainer宽度始终有效() throws {
    let built = CodeEditorTextViewFactory.makeEditorScrollView(
      frame: .zero,
      wrapsLines: true
    )
    let scrollView = built.scrollView
    let textView = built.textView

    // 即使传入 .zero 也必须使用非零初始尺寸，杜绝 1pt 折行空白
    #expect(textView.frame.width > 100)
    let initialContainer = try #require(textView.textContainer)
    #expect(initialContainer.containerSize.width > 100)
    #expect(initialContainer.widthTracksTextView == true)

    // 填入 Mihomo YAML 并模拟 Sheet 宽屏布局变化
    textView.string = """
      proxies:
        - name: "香港 01"
          type: vless
          port: 443
          udp: true
      """
    scrollView.setFrameSize(NSSize(width: 960, height: 640))
    scrollView.layout()

    #expect(textView.frame.width > 500)
    #expect(initialContainer.containerSize.width > 500)

    // 切换横向滚动模式
    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: false, force: true)
    #expect(scrollView.hasHorizontalScroller == true)
    #expect(textView.isHorizontallyResizable == true)
    #expect(initialContainer.widthTracksTextView == false)

    // 切回自动换行模式
    scrollView.syncTextViewLayoutIfNeeded(wrapsLines: true, force: true)
    #expect(scrollView.hasHorizontalScroller == false)
    #expect(textView.isHorizontallyResizable == false)
    #expect(initialContainer.widthTracksTextView == true)
    #expect(initialContainer.containerSize.width > 500)
  }

  @Test
  func 六色语法色板覆盖YAML与JS与TS并在深浅模式下正确解析() throws {
    let lightAppearance = try #require(NSAppearance(named: .aqua))
    let darkAppearance = try #require(NSAppearance(named: .darkAqua))

    // 验证 6 色关键 Token 在浅/深色下各自区分且不退化为纯黑
    let checkedTokens: [SubStoreCodeColors.Token] = [
      .keyword, .string, .constant, .function, .type, .comment, .invalid,
    ]
    for token in checkedTokens {
      let light = resolvedSRGB(SubStoreCodeColors.nsColor(token), appearance: lightAppearance)
      let dark = resolvedSRGB(SubStoreCodeColors.nsColor(token), appearance: darkAppearance)
      #expect(light != dark)
    }

    // YAML 锚点/特殊类型标签/键/字符串/数字/注释覆盖
    let yaml = """
      %YAML 1.2
      # comment
      defaults: &base
        port: !!int 443
        name: "HK"
      """
    let yamlSpans = SubStoreSyntaxHighlighter.tokenize(yaml, language: .yaml)
    #expect(yamlSpans.contains { $0.token == .keyword })
    #expect(yamlSpans.contains { $0.token == .type })
    #expect(yamlSpans.contains { $0.token == .tag })
    #expect(yamlSpans.contains { $0.token == .string })
    #expect(yamlSpans.contains { $0.token == .constant })
    #expect(yamlSpans.contains { $0.token == .comment })

    // TypeScript / JavaScript 类型名与函数名覆盖
    let ts =
      "async function mapNodes(list: Array<ProxyNode>): Promise<string> { return JSON.stringify(list) }"
    let tsSpans = SubStoreSyntaxHighlighter.tokenize(ts, language: .typescript)
    #expect(tsSpans.contains { $0.token == .keyword })
    #expect(tsSpans.contains { $0.token == .function })
    #expect(tsSpans.contains { $0.token == .type })
  }

  @Test
  func codeFormatter支持JSON与YAML与JS基础缩进规整与报错反馈() throws {
    // JSON 2 空格美化
    let jsonResult = try SubStoreCodeFormatter.format(#"{"z":1,"a":[true,"ok"]}"#, language: .json)
    #expect(jsonResult.didChange == true)
    #expect(jsonResult.formatted.contains("  \"a\": ["))

    // YAML 规范 Tab、行尾空白与连续空行
    let messyYAML = "proxies:\n\t- name: HK   \n\n\nrules:\n\t- MATCH,DIRECT  "
    let yamlResult = try SubStoreCodeFormatter.format(messyYAML, language: .yaml)
    #expect(yamlResult.didChange == true)
    #expect(!yamlResult.formatted.contains("\t"))
    #expect(!yamlResult.formatted.contains("\n\n\n"))
    #expect(yamlResult.formatted == "proxies:\n  - name: HK\n\nrules:\n  - MATCH,DIRECT")

    // JS 基础 2 空格大括号层级自动缩进
    let messyJS = """
      function operator(proxies) {
      return proxies.map(p => {
          return { ...p, udp: true }
      })
      }
      """
    let jsResult = try SubStoreCodeFormatter.format(messyJS, language: .javascript)
    #expect(jsResult.didChange == true)
    #expect(
      jsResult.formatted == """
        function operator(proxies) {
          return proxies.map(p => {
            return { ...p, udp: true }
          })
        }
        """
    )

    // JS 语法异常时返回明确报错提示
    let brokenJS = "function broken() {\n  const list = [1, 2\n}"
    let brokenResult = try SubStoreCodeFormatter.format(brokenJS, language: .javascript)
    #expect(
      brokenResult.message
        == L10n.tr("第 %lld 行符号 '%@' 与第 %lld 行的 '%@' 不匹配", 3, "}", 2, "[")
    )
  }

  // MARK: - 辅助工具

  private func waitUntil(
    timeoutNanoseconds: UInt64 = 3_000_000_000,
    condition: @MainActor () -> Bool
  ) async throws {
    let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
    while !condition() {
      if DispatchTime.now().uptimeNanoseconds > deadline {
        Issue.record("等待异步状态变更超时")
        return
      }
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  private func resolvedSRGB(
    _ color: NSColor,
    appearance: NSAppearance
  ) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    var result: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    appearance.performAsCurrentDrawingAppearance {
      if let srgb = color.usingColorSpace(.sRGB) {
        result = (srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
      }
    }
    return result
  }
}

private actor Stage1ProbeGate {
  private var started = false
  private var startedWaiter: CheckedContinuation<Void, Never>?
  private var probeContinuation: CheckedContinuation<Data, Error>?

  func enterProbe() async throws -> Data {
    started = true
    startedWaiter?.resume()
    startedWaiter = nil
    return try await withCheckedThrowingContinuation { continuation in
      probeContinuation = continuation
    }
  }

  func waitUntilStarted() async {
    if started { return }
    await withCheckedContinuation { continuation in
      startedWaiter = continuation
    }
  }

  func resume(with result: Result<Data, Error>) {
    probeContinuation?.resume(with: result)
    probeContinuation = nil
  }
}

private struct Stage1ControlledAPIClient: APIClient {
  let gate: Stage1ProbeGate

  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let data = try await gate.enterProbe()
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(data, response)
  }
}

private struct Stage1SuccessAPIClient: APIClient {
  func send<Response: Sendable>(
    _ endpoint: Endpoint<Response>,
    baseURL: URL
  ) async throws -> Response {
    let json =
      #"{"status":"success","data":{"backend":"Node","version":"2.34.6","feature":{"share":true,"archive":true}}}"#
    let response = HTTPURLResponse(
      url: baseURL,
      statusCode: 200,
      httpVersion: "HTTP/1.1",
      headerFields: nil
    )!
    return try endpoint.decode(Data(json.utf8), response)
  }
}

private final class Stage1InMemorySecureStore: SecureStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  func set(_ data: Data, for key: String) {
    lock.withLock { values[key] = data }
  }

  func data(for key: String) -> Data? {
    lock.withLock { values[key] }
  }

  func removeValue(for key: String) {
    lock.withLock { _ = values.removeValue(forKey: key) }
  }
}
