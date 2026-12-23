import AppKit
import SwiftUI

/// 首次启动与新增后端连接配置页（macOS 桌面居中极简引导卡片，最大宽度 520pt）：
/// - 支持直接粘贴完整后端 URL / 主机端口 / Magic Path 路径前缀（实时复用 `MagicPathContract` 解析预览）
/// - 支持连通性探测（展示往返延迟 ms、后端版本、运行环境与能力徽章）
/// - 连接成功后加密写入 `KeychainStore` 与 `BackendProfileStore`。
struct ConnectionSetupView: View {
  enum Mode: Equatable, Sendable {
    case onboarding
    case addBackend
  }

  let mode: Mode
  let onConnected: ((BackendProfile) -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications

  @State private var customName = ""
  @State private var address = ""
  @State private var shareBaseAddress = ""
  @State private var isAdding = false
  @State private var isProbing = false
  @State private var probeReport: BackendProbeReport?
  @State private var localErrorMessage: String?
  @State private var addTask: Task<Void, Never>?
  @State private var probeTask: Task<Void, Never>?

  init(
    mode: Mode = .onboarding,
    onConnected: ((BackendProfile) -> Void)? = nil
  ) {
    self.mode = mode
    self.onConnected = onConnected
  }

  private var isAddBackendMode: Bool {
    mode == .addBackend
  }

  private var showsAddBackendCopy: Bool {
    isAddBackendMode || appState.currentProfile != nil
  }

  private var canReturnToExistingBackend: Bool {
    !isAddBackendMode && appState.canReturnToWorkspace
  }

  private var isConnecting: Bool {
    isAddBackendMode ? isAdding : appState.phase == .connecting
  }

  private var activeErrorMessage: String? {
    if isAddBackendMode {
      return localErrorMessage
    }
    if case .failed(let message) = appState.phase {
      return message
    }
    return nil
  }

  private var magicPathPreview: MagicPathPreview? {
    try? MagicPathContract.preview(for: address)
  }

  private var inputError: String? {
    guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    do {
      _ = try MagicPathContract.preview(for: address)
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        if !isAddBackendMode {
          onboardingTopBar
        }

        VStack(alignment: .leading, spacing: 18) {
          headerSection
          inputFieldsSection
          magicPathPreviewSection
          probeResultSection
          errorAndWarningSection
          actionButtonsSection
          helpFooterSection
        }
        .padding(24)
        .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.card)
      }
      .frame(maxWidth: 520)
      .padding(.horizontal, 24)
      .padding(.vertical, isAddBackendMode ? 20 : 32)
      .frame(maxWidth: .infinity)
    }
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .onAppear {
      if !isAddBackendMode {
        applyPendingLink()
      }
    }
    .onChange(of: coordinator.target) { _, _ in
      if !isAddBackendMode {
        applyPendingLink()
      }
    }
    .onChange(of: address) { _, _ in
      probeReport = nil
      localErrorMessage = nil
    }
    .onDisappear {
      addTask?.cancel()
      addTask = nil
      probeTask?.cancel()
      probeTask = nil
    }
  }

  // MARK: - 顶部快捷语言/外观切换（仅首次引导页展示）

  private var onboardingTopBar: some View {
    HStack(spacing: 8) {
      if canReturnToExistingBackend {
        Button {
          handleCancel()
        } label: {
          Label("返回工作台", systemImage: "chevron.left")
        }
        .buttonStyle(.quiet(.small))
        .accessibilityIdentifier("引导页返回工作台")
      }

      Spacer()

      OnboardingMenuCapsule(
        systemImage: "circle.lefthalf.filled",
        prefix: "外观",
        value: preferences.appearance.title,
        helpText: "切换界面外观模式",
        accessibilityIdentifier: "引导页外观选择"
      ) {
        ForEach(AppPreferences.Appearance.allCases) { item in
          Button {
            guard preferences.appearance != item else { return }
            WindowCrossFade.perform {
              preferences.appearance = item
            }
          } label: {
            if preferences.appearance == item {
              Label(item.title, systemImage: "checkmark")
            } else {
              Text(verbatim: item.title)
            }
          }
        }
      }

      if AppPreferences.isSimplifiedChineseTransitionLocked {
        OnboardingMenuCapsule(
          systemImage: "globe",
          prefix: "语言",
          value: AppPreferences.Language.simplifiedChinese.title,
          helpText: "当前仅支持简体中文，更多语言正在完善中",
          accessibilityIdentifier: "引导页语言选择"
        ) {
          Button {} label: {
            Label(AppPreferences.Language.simplifiedChinese.title, systemImage: "checkmark")
          }
          Divider()
          Text("更多语言正在完善中")
        }
        .disabled(true)
      } else {
        OnboardingMenuCapsule(
          systemImage: "globe",
          prefix: "语言",
          value: preferences.language.title,
          helpText: "切换应用显示语言",
          accessibilityIdentifier: "引导页语言选择"
        ) {
          ForEach(AppPreferences.Language.allCases) { item in
            Button {
              guard preferences.language != item else { return }
              WindowCrossFade.perform {
                preferences.language = item
              }
            } label: {
              if preferences.language == item {
                Label(item.title, systemImage: "checkmark")
              } else {
                Text(verbatim: item.title)
              }
            }
          }
        }
      }
    }
  }

  // MARK: - 头部欢迎区

  private var headerSection: some View {
    HStack(alignment: .center, spacing: 14) {
      SubStoreBrandIconView(
        size: 48,
        cornerRadius: 12,
        respectsBrandFollowSetting: true,
        showsBorder: true
      )

      VStack(alignment: .leading, spacing: 3) {
        Text(showsAddBackendCopy ? "添加新后端" : "连接 Sub-Store 后端")
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(
          showsAddBackendCopy
            ? "支持完整 URL 与 Magic Path 实时解析，可先测速再保存。"
            : "输入自建或官方 Sub-Store 后端地址，凭据将加密写入系统钥匙串。"
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 4)

      if isAddBackendMode {
        Button("关闭") {
          handleCancel()
        }
        .buttonStyle(.quiet(.small))
        .keyboardShortcut(.cancelAction)
      }
    }
  }

  // MARK: - 输入表单区

  private var inputFieldsSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      fieldBlock(title: "后端地址 / Magic Path") {
        HStack(spacing: 8) {
          TextField("例如 https://sub.example.com/secret 或 /magic-path", text: $address)
            .font(SubStoreTypography.body)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .disabled(isConnecting)
            .onSubmit(connect)
            .accessibilityIdentifier("请输入后端路径或地址")

          Button {
            if let pasted = ClipboardService.currentString()?.trimmingCharacters(
              in: .whitespacesAndNewlines),
              !pasted.isEmpty
            {
              address = pasted
            }
          } label: {
            Label("粘贴", systemImage: "doc.on.clipboard")
          }
          .buttonStyle(.quiet(.small))
          .disabled(isConnecting)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
          SubStorePalette.subtle,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
            .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
        }
      }

      Text("支持：路径前缀（/path）、主机端口（host:port/path）或完整 HTTP/HTTPS 地址。")
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)

      HStack(spacing: 12) {
        fieldBlock(title: "自定义名称（可选）") {
          TextField("默认使用域名", text: $customName)
            .font(SubStoreTypography.body)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .disabled(isConnecting)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
              SubStorePalette.subtle,
              in: RoundedRectangle(
                cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
            )
            .overlay {
              RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
                .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
            .accessibilityIdentifier("后端名称输入")
        }

        fieldBlock(title: "独立分享域名（可选）") {
          TextField("shareBaseUrl", text: $shareBaseAddress)
            .font(SubStoreTypography.body)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .disabled(isConnecting)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
              SubStorePalette.subtle,
              in: RoundedRectangle(
                cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
            )
            .overlay {
              RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
                .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
        }
      }
    }
  }

  private func fieldBlock<Content: View>(
    title: LocalizedStringKey,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title)
        .font(SubStoreTypography.section)
        .foregroundStyle(SubStorePalette.ink2)
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: - Magic Path 实时解析预览

  @ViewBuilder
  private var magicPathPreviewSection: some View {
    if let preview = magicPathPreview {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Label("Magic Path 实时解析", systemImage: "wand.and.sparkles")
            .font(SubStoreTypography.facts.weight(.semibold))
            .foregroundStyle(SubStorePalette.ink2)
          Spacer()
          KindTag(verbatim: preview.type.title)
            .accessibilityIdentifier("Magic Path 输入类型")
        }

        Text(verbatim: preview.url.absoluteString)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink)
          .textSelection(.enabled)
          .lineLimit(2)
          .truncationMode(.middle)
          .accessibilityIdentifier("Magic Path 预览地址")

        if preview.usesInsecureHTTP {
          SubStoreBanner(tone: .warn, systemImage: "lock.open") {
            Text("主机与端口格式按 Web 兼容规则使用 HTTP，仅适合受信任的局域网或内网环境。")
          }
        }
      }
      .padding(12)
      .background(
        SubStorePalette.codeBlock,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularButton, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularButton, style: .continuous)
          .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
      }
    } else if let inputError {
      SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
        Text(verbatim: inputError)
          .accessibilityIdentifier("Magic Path 输入错误")
      }
    }
  }

  // MARK: - 连通性探测结果（延迟、后端版本、运行环境）

  @ViewBuilder
  private var probeResultSection: some View {
    if isProbing {
      HStack(spacing: 8) {
        ProgressView()
          .controlSize(.small)
        Text("正在探测后端版本与响应延迟…")
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink2)
        Spacer()
      }
      .padding(11)
      .background(
        SubStorePalette.subtle,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularButton, style: .continuous)
      )
    } else if let probeReport {
      switch probeReport.result {
      case .succeeded(let env):
        let versionText = env.version.map { "v\($0)" } ?? "未知版本"
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
              .foregroundStyle(SubStorePalette.ok)
            Text("连通性探测通过")
              .font(SubStoreTypography.facts.weight(.semibold))
              .foregroundStyle(SubStorePalette.success)
            Spacer()
            StatusPill(
              Text(verbatim: "\(probeReport.latencyMilliseconds) ms"),
              tone: probeReport.latencyMilliseconds < 300 ? .ok : .warn
            )
          }

          HStack(spacing: 6) {
            KindTag(verbatim: "环境 \(env.backend)")
            KindTag(verbatim: "版本 \(versionText)")
            if env.supportsArchive {
              StatusPill("归档回收站", tone: .violet)
            }
            if env.supportsShare {
              StatusPill("公开分享", tone: .blue)
            }
          }
        }
        .padding(12)
        .background(
          SubStorePalette.successTint,
          in: RoundedRectangle(
            cornerRadius: SubStoreMetrics.Radius.regularButton, style: .continuous)
        )
        .accessibilityIdentifier("后端探测成功结果")

      case .failed(let message):
        SubStoreBanner(tone: .bad, systemImage: "xmark.octagon.fill") {
          Text(verbatim: "探测失败（\(probeReport.latencyMilliseconds) ms）：\(message)")
        }
      }
    }
  }

  // MARK: - 错误与状态提示

  @ViewBuilder
  private var errorAndWarningSection: some View {
    if let message = activeErrorMessage {
      VStack(alignment: .leading, spacing: 8) {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: message)
            .accessibilityIdentifier("connection-error")
        }

        if !isAddBackendMode, appState.currentProfile != nil {
          Button {
            appState.retry()
          } label: {
            Label("重试当前后端", systemImage: "arrow.clockwise")
          }
          .buttonStyle(.secondary(.small))
        }
      }
    }

    if isConnecting {
      HStack(spacing: 10) {
        ProgressView()
          .controlSize(.small)
        Text("正在验证后端连通性并写入系统钥匙串…")
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink2)
        Spacer()
        Button("取消") {
          cancelInFlightConnection()
        }
        .buttonStyle(.quiet(.small))
      }
      .padding(10)
      .background(
        SubStorePalette.subtle,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularButton, style: .continuous)
      )
      .accessibilityIdentifier("connection-progress")
    }
  }

  // MARK: - 操作按钮组

  private var actionButtonsSection: some View {
    HStack(spacing: 10) {
      Button {
        probeConnection()
      } label: {
        Label("测试连通性", systemImage: "bolt.horizontal.circle")
      }
      .buttonStyle(.secondary(.regular, fill: true))
      .disabled(magicPathPreview == nil || isConnecting || isProbing)
      .accessibilityIdentifier("测试后端连通性")

      Button {
        connect()
      } label: {
        if isConnecting {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("连接并保存", systemImage: "arrow.right.circle.fill")
        }
      }
      .buttonStyle(.primary(.regular, fill: true))
      .disabled(magicPathPreview == nil || isConnecting)
      .keyboardShortcut(.defaultAction)
      .accessibilityIdentifier("连接")
    }
  }

  private var helpFooterSection: some View {
    HStack(spacing: 12) {
      Image(systemName: "key.fill")
        .font(SubStoreTypography.icon(12, .medium))
        .foregroundStyle(SubStorePalette.ink3)
      Text("后端地址与独立分享域名加密保存于系统钥匙串，管理接口无统一鉴权，切勿暴露至公网。")
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)
      Spacer(minLength: 4)
      if let guideURL = URL(string: "https://github.com/sub-store-org/Sub-Store") {
        Link("部署指南", destination: guideURL)
          .font(SubStoreTypography.tag.weight(.medium))
      }
    }
    .padding(.top, 4)
  }

  // MARK: - 动作实现

  private func probeConnection() {
    guard let preview = magicPathPreview else { return }
    probeTask?.cancel()
    isProbing = true
    probeReport = nil
    let candidate = BackendProfile(
      id: UUID(),
      name: AppState.resolvedBackendName(customName, fallbackURL: preview.url),
      baseURL: preview.url,
      shareBaseURL: nil,
      createdAt: .now
    )
    probeTask = Task { @MainActor in
      let report = await appState.testBackendDetailed(candidate)
      guard !Task.isCancelled else { return }
      probeReport = report
      isProbing = false
    }
  }

  private func connect() {
    guard let preview = magicPathPreview else { return }

    if isAddBackendMode {
      addTask?.cancel()
      localErrorMessage = nil
      isAdding = true
      let targetAddress = preview.url.absoluteString
      let targetName = customName
      let shareBase = shareBaseAddress
      addTask = Task { @MainActor in
        do {
          let profile = try await appState.addAndConnectBackend(
            address: targetAddress,
            name: targetName,
            shareBaseAddress: shareBase
          )
          isAdding = false
          addTask = nil
          notifications.show(
            title: "已添加并切换至 \(profile.name)",
            kind: .success,
            channel: "backend.add"
          )
          onConnected?(profile)
          dismiss()
        } catch let error as NetworkError where error == .canceled {
          isAdding = false
          addTask = nil
        } catch is CancellationError {
          isAdding = false
          addTask = nil
        } catch {
          isAdding = false
          addTask = nil
          localErrorMessage = error.localizedDescription
        }
      }
      return
    }

    appState.connect(
      address: preview.url.absoluteString,
      name: customName,
      shareBaseAddress: shareBaseAddress
    )
  }

  private func cancelInFlightConnection() {
    if isAddBackendMode {
      addTask?.cancel()
      addTask = nil
      isAdding = false
    } else {
      appState.cancelConnection()
    }
  }

  private func handleCancel() {
    if isAddBackendMode {
      addTask?.cancel()
      addTask = nil
      isAdding = false
      dismiss()
    } else {
      appState.dismissConnectionSetup()
    }
  }

  private func applyPendingLink() {
    guard
      case .connect(let api, let magicPath, let shareBaseURL, let sourceOrigin) =
        coordinator.target
    else { return }

    if let api, !api.isEmpty {
      address = api
    } else if let magicPath, !magicPath.isEmpty {
      let normalizedPath = magicPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      if let sourceOrigin {
        address = sourceOrigin.appending(path: normalizedPath).absoluteString
      } else {
        address = "/\(normalizedPath)"
      }
    }
    shareBaseAddress = shareBaseURL ?? ""
    coordinator.consumeTarget {
      if case .connect = $0 { return true }
      return false
    }
  }
}

/// 引导页顶栏语义化选择菜单胶囊（图标 + 含义前缀 + 当前选中值 + 双箭头，0.5pt 发丝描边与 Hover 提亮）。
private struct OnboardingMenuCapsule<MenuContent: View>: View {
  let systemImage: String
  let prefix: String
  let value: String
  let helpText: String
  let accessibilityIdentifier: String
  @ViewBuilder var menuContent: () -> MenuContent

  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.smallButton,
      style: .continuous
    )
    Menu {
      menuContent()
    } label: {
      HStack(spacing: 5) {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(12, .medium))
          .foregroundStyle(SubStorePalette.iconInk)

        Text(verbatim: prefix)
          .font(SubStoreTypography.scaled(12, .medium, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.ink3)

        Text(verbatim: "·")
          .font(SubStoreTypography.scaled(12, .regular, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.faint)

        Text(verbatim: value)
          .font(SubStoreTypography.scaled(12, .medium, relativeTo: .caption))
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)

        Image(systemName: "chevron.up.chevron.down")
          .font(SubStoreTypography.icon(9.5, .semibold))
          .foregroundStyle(SubStorePalette.faint)
      }
      .padding(.horizontal, 10)
      .frame(height: 28)
      .background(SubStorePalette.subtle, in: shape)
      .overlay {
        shape.strokeBorder(
          isHovered ? SubStorePalette.lineStrong : SubStorePalette.lineSubtle,
          lineWidth: SubStoreMetrics.Size.hairline
        )
      }
      .contentShape(shape)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { hovering in
      isHovered = hovering
    }
    .help(helpText)
    .accessibilityLabel("\(prefix)：\(value)")
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}
