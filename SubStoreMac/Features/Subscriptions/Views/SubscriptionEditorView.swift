import SwiftUI

/// macOS 宽屏订阅 & 组合桌面编辑器：
/// - 承载单条订阅（远程 / 本地）与组合订阅的创建与编辑；
/// - 内置脏状态追踪与 `.interactiveDismissDisabled(hasUnsavedChanges)`，存在未保存改动时关闭弹确认弹窗；
/// - 完整对齐 `SubscriptionDraft`、`QuickSettingContract` 与顶层未知扩展字段无损保留；
/// - 集成 `CommonBlockView`、14 类可视化 `ProcessChainEditor`（含单步/整链即时预览）与 AppKit 代码编辑器。
struct SubscriptionEditorView: View {
  enum WorkspaceTab: String, CaseIterable, Identifiable {
    case general
    case pipeline

    var id: Self { self }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let route: SubscriptionsRoute
  let initialSource: SubscriptionSource
  let store: SubscriptionsStore
  let onClose: () -> Void
  var onDidMutate: (() -> Void)?

  @State private var draft: SubscriptionDraft
  @State private var baselineDraft: SubscriptionDraft
  @State private var selectedTab = WorkspaceTab.general
  @State private var isLoading = true
  @State private var loadError: String?
  @State private var previewPresentation: PreviewPresentation?
  @State private var previewError: String?
  @State private var previewExcludedProcessIDs: Set<String> = []
  @State private var isPreviewing = false
  @State private var previewTask: Task<Void, Never>?
  @State private var showsDiscardConfirmation = false
  @State private var validationMessage: String?
  @State private var showsTagPicker = false
  @State private var showsSubscriptionTagPicker = false
  @State private var showsLocalContentEditor = false
  @State private var showsIconLibrary = false
  @State private var expandsAdvanced = false
  @State private var isGeneratingAgeKey = false

  init(
    route: SubscriptionsRoute,
    initialSource: SubscriptionSource = .remote,
    store: SubscriptionsStore,
    onClose: @escaping () -> Void,
    onDidMutate: (() -> Void)? = nil
  ) {
    self.route = route
    self.initialSource = initialSource
    self.store = store
    self.onClose = onClose
    self.onDidMutate = onDidMutate
    let initialKind: SubscriptionResourceKind =
      switch route {
      case .create(let kind): kind
      case .editSubscription: .subscription
      case .editCollection: .collection
      }
    let initialDraft = SubscriptionDraft(kind: initialKind, source: initialSource)
    _draft = State(initialValue: initialDraft)
    _baselineDraft = State(initialValue: initialDraft)
  }

  private var hasUnsavedChanges: Bool {
    !isLoading && draft != baselineDraft
  }

  private var headerTitle: String {
    if draft.originalName == nil {
      return "新建\(draft.kind.title)"
    }
    return "编辑\(draft.kind.title) · \(previewDisplayTitle)"
  }

  private var pipelineBadgeCount: Int {
    draft.processes.count + (draft.quickSetting.configuredCount > 0 ? 1 : 0)
  }

  var body: some View {
    VStack(spacing: 0) {
      topHeaderBar

      Divider()
        .overlay(SubStorePalette.line)

      ZStack {
        if isLoading {
          MacFormEditorSkeleton(
            showsSegmented: true,
            showsIconCard: true,
            accessibilityLabelText: "正在加载订阅配置"
          )
          .transition(.opacity)
        } else if let loadError {
          VStack {
            Spacer()
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: "加载失败",
              message: "\(loadError)",
              tone: .bad,
              actionTitle: "重试",
              actionSystemImage: "arrow.clockwise"
            ) {
              Task { await loadDraft() }
            }
            .frame(maxWidth: 420)
            Spacer()
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .transition(.opacity)
        } else {
          editorBody
            .transition(.opacity)
        }
      }
      .background(SubStorePalette.desk)
      .subStoreContentReveal(value: isLoading ? 0 : (loadError != nil ? 1 : 2))

      if !isLoading && loadError == nil {
        bottomActionBar
      }
    }
    .frame(minWidth: 920, idealWidth: 1020, minHeight: 700, idealHeight: 780)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .interactiveDismissDisabled(hasUnsavedChanges || store.writeState == .submitting)
    .task {
      await loadDraft()
    }
    .alert(
      "预览失败",
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button("确定") {}
    } message: {
      Text(previewError ?? "")
    }
    .alert(
      "无法保存",
      isPresented: Binding(
        get: { validationMessage != nil },
        set: { if !$0 { validationMessage = nil } }
      )
    ) {
      Button("确定") {}
    } message: {
      Text(validationMessage ?? "")
    }
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: "放弃未保存的更改",
        headingIcon: "exclamationmark.triangle.fill",
        reason: "当前订阅的修改尚未保存，放弃后无法恢复。",
        confirmTitle: "放弃更改",
        cancelTitle: "继续编辑"
      ) {
        draft = baselineDraft
        onClose()
      }
    }
    .sheet(item: $previewPresentation) { presentation in
      SubscriptionPreviewView(
        title: presentation.title,
        result: presentation.result,
        store: store
      ) {
        try await store.preview(presentation.draft)
      }
      .environment(notifications)
    }
    .sheet(isPresented: $showsTagPicker) {
      ResourceTagPickerSheet(tagsText: $draft.tags, suggestions: store.tags, title: "选择订阅标签")
    }
    .sheet(isPresented: $showsSubscriptionTagPicker) {
      ResourceTagPickerSheet(
        tagsText: $draft.subscriptionTags,
        suggestions: store.tags,
        title: "选择按标签动态包含的订阅"
      )
    }
    .sheet(isPresented: $showsLocalContentEditor) {
      LocalSubscriptionContentEditorSheet(
        title: draft.normalizedName.isEmpty ? "本地节点源码" : draft.normalizedName,
        content: $draft.content
      )
    }
    .sheet(isPresented: $showsIconLibrary) {
      IconLibraryPickerSheet(iconURL: $draft.icon)
        .environment(appState)
        .environment(notifications)
    }
    .onDisappear {
      previewTask?.cancel()
    }
  }

  // MARK: - 顶部标题与工作区切换栏

  private var topHeaderBar: some View {
    HStack(spacing: 12) {
      Button {
        showsIconLibrary = true
      } label: {
        ResourceIconView(
          urlString: draft.icon,
          name: previewDisplayTitle,
          isIconColor: draft.isIconColor,
          iconFit: draft.iconFit ?? .contain,
          fallbackSystemImage: draft.kind == .collection
            ? "square.stack.3d.up"
            : (draft.source == .remote ? "link" : "doc.plaintext"),
          size: 36,
          cornerRadius: 10
        )
      }
      .buttonStyle(.plain)
      .help("从在线图标库选择图标")

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) {
          Text(verbatim: headerTitle)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          if hasUnsavedChanges {
            StatusPill("未保存修改", tone: .attention)
          }
          if !draft.preservedFields.isEmpty {
            StatusPill(
              Text(verbatim: "保留 \(draft.preservedFields.count) 项扩展字段"),
              tone: .blue
            )
          }
        }
        Text(
          verbatim: draft.kind == .collection
            ? "组合订阅 · 已选 \(draft.subscriptions.count) 条来源 · \(draft.processes.count) 步操作"
            : "\(draft.source.title) · \(draft.processes.count) 步操作"
        )
        .font(SubStoreTypography.facts)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
      }

      Spacer(minLength: 10)

      if !isLoading && loadError == nil {
        SubStoreSegmented(
          selection: $selectedTab,
          options: WorkspaceTab.allCases,
          small: true
        ) { tab in
          switch tab {
          case .general:
            Text("基础与来源")
          case .pipeline:
            Text("快捷配置与操作管线 (\(pipelineBadgeCount))")
          }
        }
        .frame(width: 320)
        .accessibilityIdentifier("订阅编辑分段")
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 表单主体

  @ViewBuilder
  private var editorBody: some View {
    switch selectedTab {
    case .general:
      Form {
        identityAndAppearanceSection
        sourceSection
        advancedSection
      }
      .deskForm(bottomMargin: 28)

    case .pipeline:
      ScrollViewReader { scrollProxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            CommonBlockView(quickSetting: $draft.quickSetting)
            ProcessChainEditor(
              processes: $draft.processes,
              previewExcludedProcessIDs: $previewExcludedProcessIDs,
              context: .subscription,
              onDidAddProcess: { addedID in
                Task { @MainActor in
                  if reduceMotion {
                    scrollProxy.scrollTo(addedID, anchor: .top)
                  } else {
                    withAnimation(.easeOut(duration: 0.22)) {
                      scrollProxy.scrollTo(addedID, anchor: .top)
                    }
                  }
                }
              }
            ) { customExcludedIDs in
              triggerPreview(excluding: customExcludedIDs)
            }
          }
          .padding(.horizontal, 20)
          .padding(.top, 16)
          .padding(.bottom, 28)
        }
        .background(SubStorePalette.desk)
      }
    }
  }

  // MARK: - 基本信息与外观

  private var identityAndAppearanceSection: some View {
    Section {
      LabeledContent("唯一名称（必填）") {
        TextField("例如 Airport-HK（不可含 /）", text: $draft.name)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .frame(maxWidth: 420)
          .accessibilityIdentifier("订阅名称")
      }

      if draft.originalName != nil {
        Text("提示：修改唯一名称会同步变更该订阅的外部下载链接路径。")
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.ink3)
      }

      LabeledContent("显示名称") {
        TextField("可选，列表优先展示", text: $draft.displayName)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 420)
          .accessibilityIdentifier("显示名称")
      }

      LabeledContent("备注") {
        TextField("可选备注说明", text: $draft.remark, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...4)
          .frame(maxWidth: 420)
      }

      Button {
        showsTagPicker = true
      } label: {
        FormChevronRow {
          HStack(spacing: 10) {
            Text("标签")
              .foregroundStyle(SubStorePalette.ink)
            Spacer()
            if draft.normalizedTags.isEmpty {
              Text("点击选择或新建标签")
                .font(SubStoreTypography.formValue)
                .foregroundStyle(SubStorePalette.ink3)
            } else {
              HStack(spacing: 6) {
                ForEach(draft.normalizedTags.prefix(6), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
                if draft.normalizedTags.count > 6 {
                  Text(verbatim: "+\(draft.normalizedTags.count - 6)")
                    .font(SubStoreTypography.tag)
                    .foregroundStyle(SubStorePalette.ink3)
                }
              }
            }
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("选择标签")

      LabeledContent("图标 URL") {
        HStack(spacing: 8) {
          TextField("https://...（可选）", text: $draft.icon)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("图标链接")
          Button {
            showsIconLibrary = true
          } label: {
            Label("图标库", systemImage: "square.grid.2x2")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("打开图标仓库")
          if !draft.icon.isEmpty {
            Button("清除") {
              draft.icon = ""
            }
            .buttonStyle(.quiet(.small))
          }
        }
        .frame(maxWidth: 460)
      }

      Toggle("原色显示图标", isOn: $draft.isIconColor)
        .toggleStyle(.soft)

      ImageFitPicker(selection: $draft.iconFit)
    } header: {
      Text("基本信息与外观")
    }
  }

  // MARK: - 来源配置

  @ViewBuilder
  private var sourceSection: some View {
    if draft.kind == .subscription {
      Section {
        SubStoreSegmented(
          selection: $draft.source,
          options: SubscriptionSource.allCases
        ) { source in
          Text(source.title)
        }
        .padding(.vertical, 4)

        if draft.source == .remote {
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text("远程订阅地址（支持多行，每行一条 URL 或后端路径）")
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink3)
              Spacer()
              Text(verbatim: "\(remoteLinkCount) 条链接")
                .font(SubStoreTypography.tag)
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.faint)
            }
            TextEditor(text: $draft.url)
              .font(SubStoreTypography.code)
              .scrollContentBackground(.hidden)
              .padding(8)
              .frame(minHeight: 88, maxHeight: 150)
              .background(
                SubStorePalette.codeBlock,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
              )
              .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                  .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
              }
              .accessibilityIdentifier("远程订阅链接")
          }
          .padding(.vertical, 4)
        } else {
          VStack(alignment: .leading, spacing: 8) {
            SubStoreCodePreviewCard(
              content: draft.content,
              language: SubStoreCodeLanguage.detect(content: draft.content),
              placeholder: "点击使用原生代码编辑器编辑节点 URI / Base64 / YAML 源码",
              previewLines: 8
            ) {
              showsLocalContentEditor = true
            }
            .accessibilityIdentifier("打开本地源码编辑")

            HStack {
              Button {
                showsLocalContentEditor = true
              } label: {
                Label("打开宽屏代码编辑器", systemImage: "arrow.up.left.and.arrow.down.right")
              }
              .buttonStyle(.secondary(.small))

              Spacer()

              if !draft.content.isEmpty {
                Button("复制源码") {
                  ClipboardService.copy(draft.content)
                  notifications.show(title: "已复制本地订阅源码", kind: .success, channel: "sub.editor")
                }
                .buttonStyle(.quiet(.small))
              }
            }
          }
          .padding(.vertical, 4)
        }
      } header: {
        Text("来源内容")
      }
    } else {
      collectionSourceSection
    }
  }

  private var collectionSourceSection: some View {
    Section {
      Button {
        showsSubscriptionTagPicker = true
      } label: {
        FormChevronRow {
          HStack(spacing: 10) {
            Text("按标签动态包含")
              .foregroundStyle(SubStorePalette.ink)
            Spacer()
            if draft.normalizedSubscriptionTags.isEmpty {
              Text("未选择")
                .font(SubStoreTypography.formValue)
                .foregroundStyle(SubStorePalette.ink3)
            } else {
              HStack(spacing: 6) {
                ForEach(draft.normalizedSubscriptionTags.prefix(6), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
              }
            }
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("选择关联订阅标签")

      Toggle("透传首条来源订阅的流量信息", isOn: $draft.firstSubFlow)
        .toggleStyle(.soft)

      if !draft.subscriptions.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("已选来源合并顺序（已选 \(draft.subscriptions.count) 条 · 支持上下调整与拖拽）")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
            Spacer()
            Button("清空已选") {
              draft.subscriptions.removeAll()
            }
            .buttonStyle(.quiet(.small))
          }

          List {
            ForEach(Array(draft.subscriptions.enumerated()), id: \.element) { index, name in
              HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                  .font(SubStoreTypography.icon(11))
                  .foregroundStyle(SubStorePalette.faint)
                Text(verbatim: "\(index + 1).")
                  .font(SubStoreTypography.facts)
                  .monospacedDigit()
                  .foregroundStyle(SubStorePalette.ink3)
                  .frame(width: 24, alignment: .leading)
                Text(verbatim: subscriptionTitle(for: name))
                  .font(SubStoreTypography.body)
                  .foregroundStyle(SubStorePalette.ink)
                  .lineLimit(1)
                if subscriptionTitle(for: name) != name {
                  Text(verbatim: name)
                    .font(SubStoreTypography.tag)
                    .foregroundStyle(SubStorePalette.ink3)
                    .lineLimit(1)
                }
                Spacer()
                Button {
                  moveSelectedSubscription(at: index, offset: -1)
                } label: {
                  Image(systemName: "arrow.up")
                    .font(SubStoreTypography.icon(11, .semibold))
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink2)

                Button {
                  moveSelectedSubscription(at: index, offset: 1)
                } label: {
                  Image(systemName: "arrow.down")
                    .font(SubStoreTypography.icon(11, .semibold))
                }
                .buttonStyle(.plain)
                .disabled(index == draft.subscriptions.count - 1)
                .foregroundStyle(
                  index == draft.subscriptions.count - 1
                    ? SubStorePalette.disabled
                    : SubStorePalette.ink2
                )

                Button {
                  draft.subscriptions.removeAll { $0 == name }
                } label: {
                  Image(systemName: "xmark.circle.fill")
                    .font(SubStoreTypography.icon(13))
                    .foregroundStyle(SubStorePalette.ink3)
                }
                .buttonStyle(.plain)
              }
              .padding(.vertical, 2)
            }
            .onMove { offsets, destination in
              draft.subscriptions.move(fromOffsets: offsets, toOffset: destination)
            }
          }
          .listStyle(.inset)
          .frame(height: min(max(CGFloat(draft.subscriptions.count) * 34 + 12, 84), 210))
          .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }
        .padding(.vertical, 4)
      }

      if store.subscriptions.isEmpty {
        Text("当前后端还没有单条订阅，请先创建单条订阅或使用上方「按标签动态包含」。")
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
      } else {
        ForEach(store.subscriptions) { subscription in
          Toggle(
            subscription.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? subscription.name,
            isOn: subscriptionSelectionBinding(subscription.name)
          )
          .toggleStyle(.soft)
        }
      }
    } header: {
      Text("关联单条订阅")
    }
  }

  // MARK: - 高级与安全配置

  private var advancedSection: some View {
    Section {
      FormDisclosureRow(
        title: "高级与安全配置（UA / 代理 / 合并 / 加密）",
        isExpanded: $expandsAdvanced
      ) {
        if hasNonDefaultAdvancedValues(draft) {
          KindTag("已配置")
        }
      }
      .accessibilityIdentifier("订阅高级配置折叠行")

      if expandsAdvanced {
        if draft.kind == .subscription, draft.source == .remote {
          Toggle("透传客户端 User-Agent (passThroughUA)", isOn: $draft.passThroughUA)
            .toggleStyle(.soft)

          LabeledContent("自定义 User-Agent") {
            TextField("默认跟随全局设置", text: $draft.userAgent)
              .textFieldStyle(.roundedBorder)
              .disabled(draft.passThroughUA)
              .autocorrectionDisabled()
              .frame(maxWidth: 400)
          }
        }

        if draft.kind == .subscription {
          SubStoreMenuSelectRow(
            "合并来源 (mergeSources)",
            selection: $draft.mergeSources,
            options: ["", "localFirst", "remoteFirst"],
            optionLabel: { value in
              switch value {
              case "localFirst": "本地优先 (localFirst)"
              case "remoteFirst": "远程优先 (remoteFirst)"
              default: "不合并"
              }
            }
          )

          SubStoreMenuSelectRow(
            "远程失败策略",
            selection: $draft.ignoreFailedRemoteSub,
            options: ["disabled", "quiet", "cache"],
            optionLabel: { value in
              switch value {
              case "quiet": "静默忽略"
              case "cache": "使用缓存"
              default: "严格报错"
              }
            }
          )
        }

        LabeledContent("自定义流量信息 (subUserinfo)") {
          TextField("upload=0; download=0; total=...", text: $draft.subUserinfo)
            .textFieldStyle(.roundedBorder)
            .font(SubStoreTypography.code)
            .autocorrectionDisabled()
            .frame(maxWidth: 400)
        }

        LabeledContent("代理 / 节点 / 策略 (proxy)") {
          TextField("可选", text: $draft.proxy)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: 400)
        }

        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("age 输出加密公钥 (age-public-key)")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
            Spacer()
            Button {
              Task { await generateAgePublicKey() }
            } label: {
              if isGeneratingAgeKey {
                ProgressView()
                  .controlSize(.small)
              } else {
                Label("后端生成新密钥对", systemImage: "key.horizontal")
              }
            }
            .buttonStyle(.secondary(.small))
            .disabled(isGeneratingAgeKey)
            .accessibilityIdentifier("生成age公钥")
          }

          TextField("age1...", text: $draft.agePublicKey, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .font(SubStoreTypography.code)
            .lineLimit(1...3)
            .autocorrectionDisabled()
            .accessibilityIdentifier("age 加密公钥字段")
        }
        .padding(.vertical, 2)
      }
    } header: {
      Text("高级与安全")
    }
  }

  // MARK: - 底部操作栏

  private var bottomActionBar: some View {
    FormBottomActionBar {
      Button("取消") {
        requestDismiss()
      }
      .buttonStyle(.secondary(.regular))
      .keyboardShortcut(.cancelAction)
      .disabled(store.writeState == .submitting)
      .accessibilityIdentifier("关闭订阅编辑")

      Spacer()

      Button {
        if isPreviewing {
          previewTask?.cancel()
        } else {
          triggerPreview(excluding: previewExcludedProcessIDs)
        }
      } label: {
        if isPreviewing {
          HStack(spacing: 6) {
            ProgressView()
              .controlSize(.small)
            Text("取消预览")
          }
        } else {
          Label("即时预览", systemImage: "eye")
        }
      }
      .buttonStyle(.secondary(.regular))
      .accessibilityIdentifier("即时预览")

      Button {
        submitSave()
      } label: {
        if store.writeState == .submitting {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("保存订阅", systemImage: "checkmark")
        }
      }
      .buttonStyle(.primary(.regular))
      .disabled(store.writeState == .submitting)
      .keyboardShortcut("s", modifiers: .command)
      .accessibilityIdentifier("保存订阅")
    }
  }

  // MARK: - 业务与状态逻辑

  private var previewDisplayTitle: String {
    let display = draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !display.isEmpty { return display }
    let name = draft.normalizedName
    if !name.isEmpty { return name }
    return "未命名\(draft.kind.title)"
  }

  private var remoteLinkCount: Int {
    draft.url.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .count
  }

  private func subscriptionTitle(for name: String) -> String {
    if let match = store.subscriptions.first(where: { $0.name == name }) {
      let display = match.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
      if let display, !display.isEmpty { return display }
    }
    return name
  }

  private func moveSelectedSubscription(at index: Int, offset: Int) {
    let target = index + offset
    guard draft.subscriptions.indices.contains(index),
      draft.subscriptions.indices.contains(target)
    else { return }
    draft.subscriptions.swapAt(index, target)
  }

  private func subscriptionSelectionBinding(_ name: String) -> Binding<Bool> {
    Binding {
      draft.subscriptions.contains(name)
    } set: { selected in
      if selected {
        if !draft.subscriptions.contains(name) {
          draft.subscriptions.append(name)
        }
      } else {
        draft.subscriptions.removeAll { $0 == name }
      }
    }
  }

  private func loadDraft() async {
    isLoading = true
    loadError = nil
    do {
      var loaded = try await store.detailDraft(for: route)
      if case .create(.subscription) = route {
        loaded.source = initialSource
      }
      draft = loaded
      baselineDraft = loaded
      previewExcludedProcessIDs.removeAll()
      expandsAdvanced = hasNonDefaultAdvancedValues(loaded)
      isLoading = false
    } catch {
      loadError = error.localizedDescription
      isLoading = false
    }
  }

  private func hasNonDefaultAdvancedValues(_ value: SubscriptionDraft) -> Bool {
    value.passThroughUA
      || !value.userAgent.isEmpty
      || !value.mergeSources.isEmpty
      || !value.subUserinfo.isEmpty
      || !value.proxy.isEmpty
      || !value.agePublicKey.isEmpty
      || value.ignoreFailedRemoteSub != "disabled"
  }

  private func requestDismiss() {
    if hasUnsavedChanges {
      showsDiscardConfirmation = true
    } else {
      onClose()
    }
  }

  private func submitSave() {
    guard validateDraft() else { return }
    Task {
      if await store.save(draft) {
        onDidMutate?()
        onClose()
      } else if case .failed(let message) = store.writeState {
        validationMessage = message
      }
    }
  }

  private func validateDraft() -> Bool {
    guard let issue = store.validationIssue(for: draft) else { return true }
    selectedTab = .general
    validationMessage = issue.message
    return false
  }

  private func triggerPreview(excluding excludedIDs: Set<String>) {
    guard validateDraft() else { return }
    previewTask?.cancel()
    previewTask = Task { await runPreview(excluding: excludedIDs) }
  }

  private func runPreview(excluding excludedIDs: Set<String>) async {
    isPreviewing = true
    defer {
      isPreviewing = false
      previewTask = nil
    }
    do {
      var previewDraft = draft
      previewDraft.processes = ProcessPreviewContract.processesForPreview(
        draft.processes,
        excluding: excludedIDs
      )
      let result = try await store.preview(previewDraft)
      try Task.checkCancellation()
      previewPresentation = PreviewPresentation(
        title: previewDisplayTitle,
        result: result,
        draft: previewDraft
      )
    } catch NetworkError.canceled {
      return
    } catch is CancellationError {
      return
    } catch {
      previewError = error.localizedDescription
    }
  }

  private func generateAgePublicKey() async {
    guard let baseURL = appState.currentProfile?.baseURL else {
      notifications.show(title: "尚未连接后端，无法生成密钥", kind: .error, channel: "age.key")
      return
    }
    isGeneratingAgeKey = true
    defer { isGeneratingAgeKey = false }
    let ageStore = AgeKeyHelperStore(service: AgeService(client: appState.apiClient))
    ageStore.configure(baseURL: baseURL, initialValue: draft.agePublicKey, mode: .publicKey)
    await ageStore.generate()
    if let error = ageStore.errorMessage {
      notifications.show(title: error, kind: .error, channel: "age.key")
    } else if !ageStore.publicKey.isEmpty {
      draft.agePublicKey = ageStore.publicKey
      ClipboardService.copy(ageStore.secretKey)
      notifications.show(
        title: "已填入新 age 公钥，对应私钥已复制到剪贴板，请妥善保存",
        kind: .success,
        duration: 5,
        channel: "age.key"
      )
    }
  }
}

/// 宽屏本地订阅源码编辑器弹窗（单层极简工具栏 + AppKit `SubStoreCodeEditorView`）。
private struct LocalSubscriptionContentEditorSheet: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  @Binding var content: String

  @State private var draftContent: String
  @State private var baselineContent: String
  @State private var language: SubStoreCodeLanguage
  @State private var baselineLanguage: SubStoreCodeLanguage
  @State private var wrapsLines = true
  @State private var showsFindBar = false
  @State private var statusBanner: (text: String, tone: SubStoreTone)?
  @State private var showsDiscardConfirmation = false

  private static let toolbarLanguages: [SubStoreCodeLanguage] = [
    .yaml, .json, .ini, .javascript, .plainText,
  ]

  init(title: String, content: Binding<String>) {
    self.title = title
    _content = content
    let initial = content.wrappedValue
    let detected = SubStoreCodeLanguage.detect(content: initial)
    _draftContent = State(initialValue: initial)
    _baselineContent = State(initialValue: initial)
    _language = State(initialValue: detected)
    _baselineLanguage = State(initialValue: detected)
  }

  private var hasUnsavedChanges: Bool {
    draftContent != baselineContent || language != baselineLanguage
  }

  private var metricsText: String {
    let stats = SubStoreSyntaxHighlighter.metrics(for: draftContent)
    let bytes = ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file)
    return "\(language.title) · \(stats.lines) 行 · \(bytes)"
  }

  var body: some View {
    VStack(spacing: 0) {
      topToolbar

      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)

      if let statusBanner {
        SubStoreBanner(
          tone: statusBanner.tone,
          systemImage: statusBanner.tone == .bad
            ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
        ) {
          HStack {
            Text(verbatim: statusBanner.text)
            Spacer()
            Button {
              self.statusBanner = nil
            } label: {
              Image(systemName: "xmark")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(SubStorePalette.desk)
      }

      SubStoreCodeEditorView(
        title: title,
        text: $draftContent,
        language: $language,
        embedded: true,
        showsToolbar: false,
        allowsLanguageSwitching: true,
        allowsFileImport: true,
        allowsFormatting: true,
        externalWrapsLines: $wrapsLines,
        externalShowsFindBar: $showsFindBar,
        editorAccessibilityIdentifier: "全屏代码编辑器"
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 920, idealWidth: 980, minHeight: 680, idealHeight: 720)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .tint(SubStorePalette.control)
    .interactiveDismissDisabled(hasUnsavedChanges)
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: "放弃未保存的源码修改",
        headingIcon: "exclamationmark.triangle.fill",
        reason: "本地订阅内容已有修改尚未应用，放弃后将丢失这些改动。",
        confirmTitle: "放弃更改",
        cancelTitle: "继续编辑"
      ) {
        dismiss()
      }
    }
  }

  private var languageOptions: [SubStoreCodeLanguage] {
    var items = Self.toolbarLanguages
    if language == .typescript && !items.contains(.typescript) {
      items.append(.typescript)
    }
    return items
  }

  private var topToolbar: some View {
    HStack(spacing: 10) {
      SubStoreTile(
        systemImage: "doc.text",
        tone: .blue,
        size: .small
      )

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
          if hasUnsavedChanges {
            StatusPill("已修改", tone: .attention)
              .fixedSize()
          }
        }
        Text(verbatim: metricsText)
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
          .truncationMode(.tail)
      }
      .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 8) {
        SubStoreMenuSelect(
          selection: $language,
          options: languageOptions,
          minWidth: 108,
          label: \.title
        )
        .accessibilityLabel("代码语言")

        Button {
          formatContent()
        } label: {
          Label("格式化", systemImage: "text.alignleft")
        }
        .buttonStyle(.secondary(.small))
        .fixedSize()
        .keyboardShortcut("f", modifiers: [.shift, .option])
        .help("一键格式化代码 (⇧⌥F)")

        Button {
          withAnimation(.snappy(duration: 0.18)) {
            showsFindBar.toggle()
          }
        } label: {
          Label("查找", systemImage: "magnifyingglass")
            .foregroundStyle(showsFindBar ? SubStorePalette.control : SubStorePalette.ink2)
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()
        .keyboardShortcut("f", modifiers: .command)
        .help("查找与替换 (⌘F)")

        Button {
          wrapsLines.toggle()
        } label: {
          Image(
            systemName: wrapsLines ? "text.word.spacing" : "arrow.left.and.right.text.vertical"
          )
          .foregroundStyle(wrapsLines ? SubStorePalette.control : SubStorePalette.ink2)
          .frame(width: 16)
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()
        .help(wrapsLines ? "当前已开启自动换行，点击切换为横向滚动" : "当前为横向滚动，点击切换为自动换行")
        .accessibilityLabel(wrapsLines ? "切换为横向滚动" : "切换为自动换行")

        Button {
          ClipboardService.copy(draftContent)
          statusBanner = ("已复制源码全文", .ok)
        } label: {
          Label("复制", systemImage: "doc.on.doc")
        }
        .buttonStyle(.quiet(.small))
        .fixedSize()

        Divider()
          .frame(height: 18)

        Button("取消") {
          if hasUnsavedChanges {
            showsDiscardConfirmation = true
          } else {
            dismiss()
          }
        }
        .buttonStyle(.secondary(.small))
        .fixedSize()
        .keyboardShortcut(.cancelAction)

        Button {
          content = draftContent
          dismiss()
        } label: {
          Label("保存应用", systemImage: "checkmark")
        }
        .buttonStyle(.primary(.small))
        .fixedSize()
        .keyboardShortcut("s", modifiers: .command)
      }
      .fixedSize()
      .layoutPriority(1)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(SubStorePalette.card)
    .fixedSize(horizontal: false, vertical: true)
    .zIndex(2)
  }

  private func formatContent() {
    do {
      let result = try SubStoreCodeFormatter.format(draftContent, language: language)
      draftContent = result.formatted
      statusBanner = (result.message, .ok)
    } catch {
      statusBanner = (error.localizedDescription, .bad)
    }
  }
}

private struct PreviewPresentation: Identifiable {
  let id = UUID()
  let title: String
  let result: SubscriptionPreviewResult
  let draft: SubscriptionDraft
}
