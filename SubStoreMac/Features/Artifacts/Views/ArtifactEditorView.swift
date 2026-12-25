import SwiftUI

/// macOS 同步产物（Artifact）桌面编辑器：
/// - 支持基础与外观 / 来源与同步双分段切换；
/// - 完整打通 `IconLibraryPickerSheet`、`ResourceTagPickerSheet`、`ResourceSourcePickerSheet`、`AgeKeyHelperSheet`；
/// - 内置脏状态检测与关闭防误关弹窗，支持 `Cmd+S` 保存。
struct ArtifactEditorView: View {
  enum WorkspaceTab: String, CaseIterable, Identifiable {
    case general
    case output

    var id: Self { self }

    var title: String {
      switch self {
      case .general: L10n.tr("基础与外观")
      case .output: L10n.tr("来源与同步")
      }
    }
  }

  let route: ArtifactsRoute
  let store: ArtifactsStore
  let isNodeBackend: Bool
  let onClose: () -> Void
  var onDidMutate: (() -> Void)?

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores: AppTabStores?
  @Environment(ResourceSyncBus.self) private var syncBus: ResourceSyncBus?

  @State private var draft = ArtifactDraft()
  @State private var baselineDraft = ArtifactDraft()
  @State private var selectedTab = WorkspaceTab.general
  @State private var isLoading = true
  @State private var loadError: String?
  @State private var showsDiscardConfirmation = false
  @State private var validationMessage: String?
  @State private var showsTagPicker = false
  @State private var showsIconLibrary = false
  @State private var showsAgeKeyHelper = false
  @State private var showsSourcePicker = false

  private var isEditing: Bool {
    draft.originalName != nil
  }

  private var isDirty: Bool {
    !isLoading && loadError == nil && draft != baselineDraft
  }

  var body: some View {
    VStack(spacing: 0) {
      topHeaderBar

      ZStack {
        if isLoading {
          MacFormEditorSkeleton(
            showsSegmented: false,
            showsIconCard: true,
            accessibilityLabelText: L10n.tr("正在加载同步产物配置")
          )
          .transition(.opacity)
        } else if let loadError {
          ScrollView {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: L10n.tr("加载失败"),
              message: "\(loadError)",
              tone: .bad,
              actionTitle: L10n.tr("重试"),
              actionSystemImage: "arrow.clockwise"
            ) {
              Task { await loadDraft() }
            }
            .frame(maxWidth: 460)
            .padding(32)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(SubStorePalette.desk)
          .transition(.opacity)
        } else {
          editorBody
            .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: isLoading ? 0 : (loadError != nil ? 1 : 2))
    }
    .frame(minWidth: 660, idealWidth: 740, minHeight: 560, idealHeight: 650)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .interactiveDismissDisabled(isDirty || store.writeState == .submitting)
    .task { await loadDraft() }
    .sheet(isPresented: $showsTagPicker) {
      ResourceTagPickerSheet(
        tagsText: $draft.tags,
        suggestions: store.tags(orderedBy: tabStores?.settings.tagOrder ?? []),
        currentModule: .artifact,
        showOtherModules: true
      )
    }
    .onChange(of: syncBus?.tagMutationRevision ?? 0) { _, _ in
      guard let event = syncBus?.lastTagMutationEvent, event.modules.contains(.artifact) else {
        return
      }
      draft.tags = ResourceTags.transformText(draft.tags, mutation: event.mutation)
      baselineDraft.tags = ResourceTags.transformText(baselineDraft.tags, mutation: event.mutation)
    }
    .sheet(isPresented: $showsIconLibrary) {
      IconLibraryPickerSheet(iconURL: $draft.icon)
        .environment(appState)
        .environment(notifications)
    }
    .sheet(isPresented: $showsAgeKeyHelper) {
      AgeKeyHelperSheet(value: $draft.agePublicKey, mode: .publicKey)
        .environment(appState)
        .environment(notifications)
    }
    .sheet(isPresented: $showsSourcePicker) {
      ResourceSourcePickerSheet(
        groups: sourceGroups,
        selection: ResourceSourceSelection(
          groupID: draft.type.rawValue,
          itemID: draft.source
        )
      ) { selection in
        draft.type = ArtifactSourceType(rawValue: selection.groupID)
        draft.source = selection.itemID
        if case .unknown(let value) = draft.platform, value.isEmpty {
          draft.platform = .stash
        }
      }
    }
    .alert(
      L10n.tr("无法继续"),
      isPresented: Binding(
        get: { validationMessage != nil },
        set: { if !$0 { validationMessage = nil } }
      )
    ) {
      Button(L10n.tr("确定")) { validationMessage = nil }
    } message: {
      Text(validationMessage ?? "")
    }
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("放弃未保存的更改"),
        headingIcon: "exclamationmark.triangle.fill",
        reason: L10n.tr("当前 Artifact 的修改尚未保存，放弃后无法恢复。"),
        confirmTitle: L10n.tr("放弃更改"),
        cancelTitle: L10n.tr("继续编辑")
      ) {
        draft = baselineDraft
        onClose()
      }
    }
  }

  // MARK: - 顶栏

  private var topHeaderBar: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Button {
          showsIconLibrary = true
        } label: {
          ResourceIconView(
            urlString: draft.icon,
            name: previewDisplayTitle,
            isIconColor: draft.isIconColor,
            iconFit: draft.iconFit ?? .contain,
            fallbackSystemImage: draft.type.systemImage,
            size: 38,
            cornerRadius: 10
          )
        }
        .buttonStyle(.plain)
        .help(L10n.tr("从图标仓库选择图标"))

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text(isEditing ? L10n.tr("编辑同步产物") : L10n.tr("新建同步产物"))
              .font(SubStoreTypography.navTitle)
              .foregroundStyle(SubStorePalette.ink)
            if isDirty {
              StatusPill(L10n.tr("未保存修改"), tone: .attention)
            }
          }
          Text(verbatim: sourceSummary)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }

        Spacer()

        Button(L10n.tr("取消")) {
          requestDismiss()
        }
        .buttonStyle(.secondary(.small))
        .disabled(store.writeState == .submitting)
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("关闭 Artifact 编辑")

        Button {
          submitSave()
        } label: {
          if store.writeState == .submitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.small))
        .disabled(isLoading || loadError != nil || store.writeState == .submitting)
        .keyboardShortcut("s", modifiers: .command)
        .accessibilityIdentifier("顶栏保存 Artifact")
      }

      SubStoreSegmented(
        selection: $selectedTab,
        options: WorkspaceTab.allCases
      ) { tab in
        Text(verbatim: tab.title)
      }
      .accessibilityIdentifier("Artifact 编辑分段")
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 14)
    .background(SubStorePalette.card)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 主表单

  private var editorBody: some View {
    Form {
      switch selectedTab {
      case .general:
        identitySection
        appearanceSection
      case .output:
        sourceSection
        syncSection
        if draft.type == .subscription || draft.type == .collection {
          outputPlatformSection
        }
      }
    }
    .deskForm(.compact, bottomMargin: 28)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text(
          verbatim: draft.isValid
            ? L10n.tr("校验通过，可保存至后端")
            : L10n.tr("请填写有效名称并选择来源资源")
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(draft.isValid ? SubStorePalette.ink3 : SubStorePalette.warning)

        Spacer()

        Button(L10n.tr("取消")) {
          requestDismiss()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(store.writeState == .submitting)

        Button {
          submitSave()
        } label: {
          if store.writeState == .submitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存 Artifact"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(store.writeState == .submitting)
        .accessibilityIdentifier("保存 Artifact")
      }
    }
  }

  // MARK: - 标识与分组

  private var identitySection: some View {
    Section {
      LabeledContent(L10n.tr("名称（必填）")) {
        TextField(L10n.tr("例如 my-clash-config"), text: $draft.name)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .disabled(isEditing)
          .frame(maxWidth: 360)
          .accessibilityIdentifier("Artifact 名称")
      }

      LabeledContent(L10n.tr("显示名称")) {
        TextField(L10n.tr("可选，用于界面友好展示"), text: $draft.displayName)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 360)
      }

      LabeledContent(L10n.tr("备注")) {
        TextField(L10n.tr("可选备注信息"), text: $draft.remark, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...4)
          .frame(maxWidth: 360)
      }

      Button {
        showsTagPicker = true
      } label: {
        FormChevronRow {
          HStack(spacing: 8) {
            Text(L10n.tr("标签"))
              .foregroundStyle(SubStorePalette.ink)
            Spacer()
            if draft.normalizedTags.isEmpty {
              Text(L10n.tr("点击选择或新建标签"))
                .font(SubStoreTypography.formValue)
                .foregroundStyle(SubStorePalette.ink3)
            } else {
              HStack(spacing: 6) {
                ForEach(draft.normalizedTags.prefix(6), id: \.self) { tag in
                  KindTag(verbatim: tag)
                }
              }
            }
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("选择标签")
      .accessibilityValue(tagSummary)
    } header: {
      Text(L10n.tr("标识与分组"))
    } footer: {
      Text(L10n.tr("名称保存后不可修改，仅允许字母、数字、点、下划线和连字符。"))
    }
  }

  // MARK: - 外观与图标

  private var appearanceSection: some View {
    Section {
      HStack(spacing: 14) {
        Button {
          showsIconLibrary = true
        } label: {
          ResourceIconView(
            urlString: draft.icon,
            name: previewDisplayTitle,
            isIconColor: draft.isIconColor,
            iconFit: draft.iconFit ?? .contain,
            fallbackSystemImage: draft.type.systemImage,
            size: 52,
            cornerRadius: 14
          )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.tr("从图标仓库选择图标"))
        .accessibilityIdentifier("打开图标仓库")

        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: previewDisplayTitle)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(L10n.tr("点击左侧图标或右侧按钮打开在线图标仓库，也可直接粘贴图标 URL"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }

        Spacer(minLength: 8)

        Button {
          showsIconLibrary = true
        } label: {
          Label(L10n.tr("从图标库选择"), systemImage: "square.grid.2x2")
        }
        .buttonStyle(.secondary(.small))
      }
      .padding(.vertical, 4)

      LabeledContent(L10n.tr("图标 URL")) {
        HStack(spacing: 8) {
          TextField(L10n.tr("https://...（可选）"), text: $draft.icon)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("图标链接")
          if !draft.icon.isEmpty {
            Button(L10n.tr("清除")) { draft.icon = "" }
              .buttonStyle(.quiet(.small))
          }
        }
        .frame(maxWidth: 420)
      }

      Toggle(L10n.tr("原色显示图标"), isOn: $draft.isIconColor)
        .toggleStyle(.soft)

      ImageFitPicker(selection: $draft.iconFit)
    } header: {
      Text(L10n.tr("外观与图标"))
    }
  }

  // MARK: - 源资源

  private var sourceSection: some View {
    Section {
      Button {
        showsSourcePicker = true
      } label: {
        FormChevronRow {
          HStack {
            Label(L10n.tr("来源资源"), systemImage: draft.type.systemImage)
              .foregroundStyle(SubStorePalette.ink)
            Spacer()
            Text(verbatim: sourceSummary)
              .font(SubStoreTypography.formValue)
              .foregroundStyle(SubStorePalette.ink2)
              .lineLimit(1)
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("Artifact 来源选择")
      .accessibilityValue(sourceSummary)
    } header: {
      Text(L10n.tr("数据源"))
    }
  }

  // MARK: - 同步、定时与加密

  private var syncSection: some View {
    Section {
      Toggle(L10n.tr("加入全部同步（Sync All）"), isOn: $draft.sync)
        .toggleStyle(.soft)

      Toggle(L10n.tr("上传产物至云端 Gist"), isOn: $draft.upload)
        .toggleStyle(.soft)

      VStack(alignment: .leading, spacing: 6) {
        LabeledContent(L10n.tr("独立 Cron 表达式")) {
          TextField(L10n.tr("例如 0 */6 * * *"), text: $draft.cron)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .font(SubStoreTypography.code)
            .disabled(!isNodeBackend)
            .frame(maxWidth: 320)
        }
        if !isNodeBackend {
          Text(L10n.tr("当前后端不是 Node，独立 Cron 不会自动执行，仍可通过 API 或手动触发。"))
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.ink3)
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(L10n.tr("age 输出加密公钥（可选）"))
            .foregroundStyle(SubStorePalette.ink)
          Spacer()
          Button {
            showsAgeKeyHelper = true
          } label: {
            Label(L10n.tr("打开 age 密钥助手"), systemImage: "key.horizontal")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("打开 age 密钥助手")
        }

        TextField(L10n.tr("age1…（留空则明文输出）"), text: $draft.agePublicKey, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...3)
          .autocorrectionDisabled()
          .font(SubStoreTypography.code)
      }
      .padding(.vertical, 2)
    } header: {
      Text(L10n.tr("同步与加密"))
    }
  }

  // MARK: - 14 输出平台

  private var outputPlatformSection: some View {
    Section {
      SubStoreMenuSelectRow(
        L10n.tr("输出平台"),
        selection: $draft.platform,
        options: platformOptions,
        optionLabel: \.title
      )

      Toggle(L10n.tr("包含不支持的代理协议"), isOn: $draft.includeUnsupportedProxy)
        .toggleStyle(.soft)

      Toggle(L10n.tr("格式化输出 YAML（prettyYaml）"), isOn: $draft.prettyYaml)
        .toggleStyle(.soft)
    } header: {
      Text(L10n.tr("客户端输出格式"))
    }
  }

  // MARK: - 辅助逻辑

  private var previewDisplayTitle: String {
    let display = draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !display.isEmpty { return display }
    let name = draft.normalizedName
    if !name.isEmpty { return name }
    return L10n.tr("未命名 Artifact")
  }

  private var tagSummary: String {
    let tags = draft.normalizedTags
    return tags.isEmpty ? L10n.tr("未选择") : tags.joined(separator: L10n.tr("、"))
  }

  private var platformOptions: [ArtifactPlatform] {
    if ArtifactPlatform.knownCases.contains(draft.platform) {
      return ArtifactPlatform.knownCases
    }
    return [draft.platform] + ArtifactPlatform.knownCases
  }

  private var sourceNames: [String] {
    sourceNames(for: draft.type)
  }

  private func sourceNames(for type: ArtifactSourceType) -> [String] {
    switch type {
    case .subscription:
      store.subscriptions.map(\.name)
    case .collection:
      store.collections.map(\.name)
    case .file:
      store.files.map(\.name)
    case .unknown:
      []
    }
  }

  private func displayName(
    for name: String,
    type: ArtifactSourceType? = nil
  ) -> String {
    switch type ?? draft.type {
    case .subscription:
      store.subscriptions.first { $0.name == name }?.displayName ?? name
    case .collection:
      store.collections.first { $0.name == name }?.displayName ?? name
    case .file:
      store.files.first { $0.name == name }?.displayName ?? name
    case .unknown:
      name
    }
  }

  private var sourceGroups: [ResourceSourceGroup] {
    var groups: [ResourceSourceGroup] =
      ArtifactSourceType.knownCases.map { type in
        var items = sourceNames(for: type).map {
          ResourceSourceItem(
            id: $0,
            title: displayName(for: $0, type: type)
          )
        }
        if type == draft.type,
          !draft.source.isEmpty,
          !items.contains(where: { $0.id == draft.source })
        {
          items.insert(
            ResourceSourceItem(
              id: draft.source,
              title: draft.source,
              isAvailable: false
            ),
            at: 0
          )
        }
        return ResourceSourceGroup(
          id: type.rawValue,
          title: type.title,
          systemImage: type.systemImage,
          items: items
        )
      }

    if !ArtifactSourceType.knownCases.contains(draft.type) {
      groups.insert(
        ResourceSourceGroup(
          id: draft.type.rawValue,
          title: draft.type.title,
          systemImage: draft.type.systemImage,
          items: draft.source.isEmpty
            ? []
            : [
              ResourceSourceItem(
                id: draft.source,
                title: draft.source,
                isAvailable: false
              )
            ]
        ),
        at: 0
      )
    }
    return groups
  }

  private var sourceSummary: String {
    let name =
      draft.source.isEmpty
      ? L10n.tr("未选择来源")
      : displayName(for: draft.source)
    return "\(draft.type.title) · \(name)"
  }

  private func loadDraft() async {
    isLoading = true
    loadError = nil
    do {
      draft = try await store.draft(for: route)
      if draft.originalName == nil, draft.source.isEmpty {
        draft.source = sourceNames.first ?? ""
      }
      baselineDraft = draft
      isLoading = false
    } catch {
      loadError = error.localizedDescription
      isLoading = false
    }
  }

  private func requestDismiss() {
    if isDirty {
      showsDiscardConfirmation = true
    } else {
      onClose()
    }
  }

  private func submitSave() {
    if !draft.isValid {
      if draft.normalizedName.isEmpty
        || draft.normalizedName.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) == nil
      {
        selectedTab = .general
        validationMessage = L10n.tr("请输入有效的 Artifact 名称（仅允许字母、数字、点、下划线和连字符）")
      } else {
        selectedTab = .output
        validationMessage = L10n.tr("请先选择有效的源资源")
      }
      return
    }
    Task {
      if await store.save(draft) {
        onDidMutate?()
        onClose()
      } else if case .failed(let message) = store.writeState {
        validationMessage = message
      }
    }
  }
}
