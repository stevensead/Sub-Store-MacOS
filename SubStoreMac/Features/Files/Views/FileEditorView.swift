import SwiftUI

/// macOS 宽屏文件 & Mihomo 配置桌面编辑器：
/// - 支持普通文件与 Mihomo Profile 切换；
/// - 多来源联动（本地内容 / 远程 URL / 关联单条订阅 / 关联组合订阅），切换时暂存来源名称不丢失；
/// - 集成 `CodeEditorSheet`、`ProcessChainEditor`（含单步/整链预览）、`ResourceTagPickerSheet`、`ResourceSourcePickerSheet`；
/// - 内置脏状态 `.interactiveDismissDisabled(hasUnsavedChanges)` 防误关确认与顶层扩展字段无损保留。
struct FileEditorView: View {
  enum WorkspaceTab: String, CaseIterable, Identifiable {
    case general
    case pipeline

    var id: Self { self }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores: AppTabStores?
  @Environment(ResourceSyncBus.self) private var syncBus: ResourceSyncBus?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let route: FilesRoute
  let store: FilesStore
  let onClose: () -> Void
  var onDidMutate: (() -> Void)?

  @State private var draft = FileDraft(kind: .regular)
  @State private var baselineDraft = FileDraft(kind: .regular)
  @State private var selectedTab = WorkspaceTab.general
  @State private var isLoading = true
  @State private var loadError: String?
  @State private var showsCodeEditor = false
  @State private var preview: FilePreviewPresentation?
  @State private var previewError: String?
  @State private var previewExcludedProcessIDs: Set<String> = []
  @State private var previewTask: Task<Void, Never>?
  @State private var isPreviewing = false
  @State private var showsDiscardConfirmation = false
  @State private var validationMessage: String?
  @State private var showsTagPicker = false
  @State private var showsSourcePicker = false
  @State private var showsIconLibrary = false
  @State private var expandsAdvanced = false
  @State private var isGeneratingAgeKey = false

  private var hasUnsavedChanges: Bool {
    !isLoading && draft != baselineDraft
  }

  private var headerTitle: String {
    if draft.originalName == nil {
      return L10n.tr("新建%@", draft.kind.title)
    }
    return L10n.tr("编辑%@ · %@", draft.kind.title, previewDisplayTitle)
  }

  private var previewDisplayTitle: String {
    let display = draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !display.isEmpty { return display }
    let name = draft.normalizedName
    if !name.isEmpty { return name }
    return L10n.tr("未命名%@", draft.kind.title)
  }

  private var effectiveSource: SubscriptionSource {
    draft.kind == .regular ? draft.source : draft.effectiveSource
  }

  private var showsFileSourceFields: Bool {
    draft.kind == .regular || [.local, .remote].contains(draft.sourceType)
  }

  private var allowedProcessTypes: Set<String> {
    var types: Set<String> = ["Script Operator", "Response Transformer"]
    if draft.kind == .mihomo {
      types.insert("Add Proxies From Subscription Operator")
    }
    return types
  }

  private var mihomoSourceGroups: [ResourceSourceGroup] {
    [
      ResourceSourceGroup(
        id: FileSourceType.subscription.rawValue,
        title: L10n.tr("单条订阅"),
        systemImage: "link",
        items: store.subscriptions.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
      ResourceSourceGroup(
        id: FileSourceType.collection.rawValue,
        title: L10n.tr("组合订阅"),
        systemImage: "square.stack.3d.up",
        items: store.collections.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
    ]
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
            accessibilityLabelText: L10n.tr("正在加载完整文件配置")
          )
          .transition(.opacity)
        } else if let loadError {
          VStack {
            Spacer()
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
    .task { await loadDraft() }
    .onDisappear { previewTask?.cancel() }
    .sheet(isPresented: $showsCodeEditor) {
      CodeEditorSheet(
        title: draft.normalizedName.isEmpty ? draft.kind.title : draft.normalizedName,
        language: $draft.editorLanguage,
        content: $draft.content
      )
    }
    .sheet(item: $preview) { value in
      FilePreviewView(
        fileName: value.draft.normalizedName.isEmpty
          ? value.draft.kind.title : value.draft.normalizedName,
        downloadURL: value.draft.originalName.flatMap { store.downloadURL(name: $0) },
        result: value.result,
        language: value.draft.kind == .mihomo ? .yaml : value.draft.editorLanguage,
        onRefresh: { try await store.preview(value.draft) },
        onLanguageChange: { newLanguage in
          draft.editorLanguage = newLanguage
          if let originalName = value.draft.originalName {
            return await store.persistPreviewLanguage(name: originalName, language: newLanguage)
          }
          return true
        }
      )
      .environment(notifications)
    }
    .sheet(isPresented: $showsTagPicker) {
      ResourceTagPickerSheet(
        tagsText: $draft.tags,
        suggestions: store.tags(orderedBy: tabStores?.settings.tagOrder ?? []),
        title: L10n.tr("选择文件标签"),
        currentModule: .file,
        showOtherModules: true
      )
    }
    .onChange(of: syncBus?.tagMutationRevision ?? 0) { _, _ in
      guard let event = syncBus?.lastTagMutationEvent, event.modules.contains(.file) else {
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
    .sheet(isPresented: $showsSourcePicker) {
      ResourceSourcePickerSheet(
        title: L10n.tr("选择 Mihomo 来源"),
        groups: mihomoSourceGroups,
        selection: ResourceSourceSelection(
          groupID: draft.sourceType.rawValue,
          itemID: draft.sourceName
        )
      ) { chosen in
        if let type = FileSourceType(rawValue: chosen.groupID) {
          draft.selectMihomoSourceType(type)
        }
        draft.sourceName = chosen.itemID
      }
    }
    .alert(
      L10n.tr("预览失败"),
      isPresented: Binding(
        get: { previewError != nil },
        set: { if !$0 { previewError = nil } }
      )
    ) {
      Button(L10n.tr("确定")) {}
    } message: {
      Text(previewError ?? "")
    }
    .alert(
      L10n.tr("无法保存"),
      isPresented: Binding(
        get: { validationMessage != nil },
        set: { if !$0 { validationMessage = nil } }
      )
    ) {
      Button(L10n.tr("确定")) {}
    } message: {
      Text(validationMessage ?? "")
    }
    .sheet(isPresented: $showsDiscardConfirmation) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("放弃未保存的更改"),
        headingIcon: "exclamationmark.triangle.fill",
        reason: L10n.tr("当前文件的修改尚未保存，放弃后无法恢复。"),
        confirmTitle: L10n.tr("放弃更改"),
        cancelTitle: L10n.tr("继续编辑")
      ) {
        draft = baselineDraft
        onClose()
      }
    }
  }

  // MARK: - 顶部标题与分段栏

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
          fallbackSystemImage: draft.kind == .mihomo ? "slider.horizontal.3" : "doc.text",
          size: 36,
          cornerRadius: 10
        )
      }
      .buttonStyle(.plain)
      .help(L10n.tr("从在线图标库选择图标"))

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) {
          Text(verbatim: headerTitle)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          if hasUnsavedChanges {
            StatusPill(L10n.tr("未保存修改"), tone: .attention)
          }
          if !draft.preservedFields.isEmpty {
            StatusPill(
              L10n.tr("保留 %lld 项扩展字段", draft.preservedFields.count),
              tone: .blue
            )
          }
        }
        Text(
          verbatim: L10n.tr(
            "%@ · %@ · %lld 步操作",
            draft.kind.title,
            draft.editorLanguage.title,
            draft.processes.count
          )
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
            Text(L10n.tr("基础与来源"))
          case .pipeline:
            Text(L10n.tr("操作管线 (%lld)", draft.processes.count))
          }
        }
        .frame(width: 280)
        .accessibilityIdentifier("文件编辑分段")
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 主表单

  @ViewBuilder
  private var editorBody: some View {
    switch selectedTab {
    case .general:
      Form {
        identityAndAppearanceSection
        fileTypeAndLanguageSection
        if draft.kind == .mihomo {
          mihomoSourceSection
        } else {
          regularSourceSection
        }
        if showsFileSourceFields {
          sourceContentSection
        }
        advancedSection
      }
      .deskForm(bottomMargin: 28)

    case .pipeline:
      ScrollViewReader { scrollProxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            ProcessChainEditor(
              processes: $draft.processes,
              previewExcludedProcessIDs: $previewExcludedProcessIDs,
              allowedTypes: allowedProcessTypes,
              context: .file(draft.kind),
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
            ) { customExcluded in
              triggerPreview(excluding: customExcluded)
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

  // MARK: - 标识与外观

  private var identityAndAppearanceSection: some View {
    Section {
      LabeledContent(L10n.tr("唯一名称（必填）")) {
        TextField(L10n.tr("例如 mihomo.yaml（不可含 /）"), text: $draft.name)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .frame(maxWidth: 420)
          .accessibilityIdentifier("文件名称")
      }

      if draft.originalName != nil {
        Text(L10n.tr("提示：修改唯一名称会同步更新 /api/file/:name 外部访问路径。"))
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.ink3)
      }

      LabeledContent(L10n.tr("显示名称")) {
        TextField(L10n.tr("可选，列表优先展示"), text: $draft.displayName)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 420)
          .accessibilityIdentifier("显示名称")
      }

      Toggle(L10n.tr("作为附件下载 (download)"), isOn: $draft.downloadEnabled)
        .toggleStyle(.soft)

      LabeledContent(L10n.tr("备注")) {
        TextField(L10n.tr("可选备注说明"), text: $draft.remark, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .lineLimit(1...4)
          .frame(maxWidth: 420)
      }

      Button {
        showsTagPicker = true
      } label: {
        FormChevronRow {
          HStack(spacing: 10) {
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

      LabeledContent(L10n.tr("图标 URL")) {
        HStack(spacing: 8) {
          TextField(L10n.tr("https://...（可选）"), text: $draft.icon)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("图标链接")
          Button {
            showsIconLibrary = true
          } label: {
            Label(L10n.tr("图标库"), systemImage: "square.grid.2x2")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("打开图标仓库")
          if !draft.icon.isEmpty {
            Button(L10n.tr("清除")) { draft.icon = "" }
              .buttonStyle(.quiet(.small))
          }
        }
        .frame(maxWidth: 460)
      }

      Toggle(L10n.tr("原色显示图标"), isOn: $draft.isIconColor)
        .toggleStyle(.soft)

      ImageFitPicker(selection: $draft.iconFit)
    } header: {
      Text(L10n.tr("基本信息与外观"))
    }
  }

  // MARK: - 类型与语法

  private var fileTypeAndLanguageSection: some View {
    Section {
      SubStoreSegmented(
        selection: $draft.kind,
        options: FileKind.allCases
      ) { kind in
        Text(verbatim: kind.title)
      }
      .accessibilityIdentifier("文件类型分段")
      .formBareRow()

      SubStoreMenuSelectRow(
        L10n.tr("高亮与编辑语言"),
        selection: $draft.editorLanguage,
        options: EditorLanguage.allCases,
        optionLabel: \.title
      )
    } header: {
      Text(L10n.tr("文件模式与语法"))
    }
  }

  // MARK: - 普通文件来源

  private var regularSourceSection: some View {
    Section {
      SubStoreSegmented(
        selection: $draft.source,
        options: [SubscriptionSource.local, SubscriptionSource.remote]
      ) { source in
        Text(source == .local ? L10n.tr("本地内容") : L10n.tr("远程 URL"))
      }
      .formBareRow()
    } header: {
      Text(L10n.tr("内容来源"))
    }
  }

  // MARK: - Mihomo 多来源联动（对齐 fdea554 暂存已选名称）

  private var mihomoSourceSection: some View {
    let sourceTypeBinding = Binding<FileSourceType>(
      get: { draft.sourceType },
      set: { draft.selectMihomoSourceType($0) }
    )

    return Section {
      SubStoreMenuSelectRow(
        L10n.tr("Mihomo 来源类型"),
        selection: sourceTypeBinding,
        options: FileSourceType.allCases,
        optionLabel: \.title
      )
      .accessibilityIdentifier("Mihomo来源类型")

      if [.subscription, .collection].contains(draft.sourceType) {
        Button {
          showsSourcePicker = true
        } label: {
          FormChevronRow {
            HStack {
              Text(L10n.tr("关联%@", draft.sourceType.title))
                .foregroundStyle(SubStorePalette.ink)
              Spacer()
              Text(verbatim: draft.sourceName.isEmpty ? L10n.tr("点击选择来源") : draft.sourceName)
                .font(SubStoreTypography.formValue)
                .foregroundStyle(
                  draft.sourceName.isEmpty ? SubStorePalette.ink3 : SubStorePalette.control
                )
            }
          }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("Mihomo来源选择弹窗")

        SubStoreMenuSelectRow(
          L10n.tr("或快速下拉选择"),
          selection: $draft.sourceName,
          options: [""] + sourceNames,
          placeholder: L10n.tr("请选择"),
          optionLabel: { $0.isEmpty ? L10n.tr("请选择") : $0 }
        )
        .accessibilityIdentifier("Mihomo来源名称")
      }

      if [.local, .remote].contains(draft.sourceType) {
        SubStoreMenuSelectRow(
          L10n.tr("处理模式"),
          selection: $draft.mode,
          options: ["config", "proxy"],
          optionLabel: { $0 == "proxy" ? L10n.tr("转为节点（proxy）") : L10n.tr("作为配置（config）") }
        )
      }

      if [.subscription, .collection].contains(draft.sourceType) || draft.mode == "proxy" {
        Toggle(
          L10n.tr("包含不支持的代理协议 (includeUnsupportedProxy)"),
          isOn: $draft.includeUnsupportedProxy
        )
        .toggleStyle(.soft)
      }

      LabeledContent(L10n.tr("生成模式 (produceType)")) {
        TextField(L10n.tr("可选"), text: $draft.produceType)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .frame(maxWidth: 360)
      }
    } header: {
      Text(L10n.tr("Mihomo Profile 来源配置"))
    } footer: {
      Text(L10n.tr("在单条订阅与组合订阅之间切换时会自动记住各自已选名称，来回切换不会丢失。"))
    }
  }

  // MARK: - 源码或远程链接

  private var sourceContentSection: some View {
    Section {
      if effectiveSource == .remote {
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("远程文件 URL（支持多行）"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
          TextEditor(text: $draft.url)
            .font(SubStoreTypography.code)
            .scrollContentBackground(.hidden)
            .padding(8)
            .frame(minHeight: 84, maxHeight: 140)
            .background(
              SubStorePalette.codeBlock,
              in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
              RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
            }
            .accessibilityIdentifier("文件远程链接")
        }
        .padding(.vertical, 2)

        LabeledContent(L10n.tr("User-Agent（可选）")) {
          TextField(L10n.tr("默认跟随全局设置"), text: $draft.userAgent)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: 400)
        }
      } else {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text(L10n.tr("本地源码"))
              .font(SubStoreTypography.section)
              .foregroundStyle(SubStorePalette.ink2)
            Spacer()
            Text(verbatim: contentStatsText)
              .font(SubStoreTypography.facts)
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.ink3)
          }

          SubStoreCodePreviewCard(
            content: draft.content,
            language: SubStoreCodeLanguage(
              editorLanguage: draft.kind == .mihomo ? .yaml : draft.editorLanguage,
              content: draft.content,
              filenameHint: draft.name
            ),
            placeholder: L10n.tr("点击打开宽屏语法高亮代码编辑器（YAML / JSON / Conf / JS / Plain）"),
            previewLines: 8
          ) {
            showsCodeEditor = true
          }
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("文件内容编辑器")

          HStack(spacing: 8) {
            Button {
              showsCodeEditor = true
            } label: {
              Label(L10n.tr("打开宽屏代码编辑器"), systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.secondary(.small))
            .accessibilityIdentifier("打开全屏代码编辑器")

            Spacer()

            if !draft.content.isEmpty {
              Button(L10n.tr("复制全文")) {
                ClipboardService.copy(draft.content)
                notifications.show(
                  title: L10n.tr("已复制文件源码"), kind: .success, channel: "file.editor")
              }
              .buttonStyle(.quiet(.small))
            }
          }
          .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
      }
    } header: {
      Text(effectiveSource == .remote ? L10n.tr("远程文件内容") : L10n.tr("本地文件内容"))
    }
  }

  // MARK: - 高级选项

  private var advancedSection: some View {
    Section {
      FormDisclosureRow(
        title: L10n.tr("高级与安全配置（UA / 代理 / 合并 / 加密）"),
        isExpanded: $expandsAdvanced
      ) {
        if hasNonDefaultAdvancedValues(draft) {
          KindTag(L10n.tr("已配置"))
        }
      }
      .accessibilityIdentifier("文件高级配置折叠行")

      if expandsAdvanced {
        if showsFileSourceFields {
          LabeledContent(L10n.tr("代理 / 节点 / 策略 (proxy)")) {
            TextField(L10n.tr("可选"), text: $draft.proxy)
              .textFieldStyle(.roundedBorder)
              .autocorrectionDisabled()
              .frame(maxWidth: 400)
          }

          SubStoreMenuSelectRow(
            L10n.tr("合并来源 (mergeSources)"),
            selection: $draft.mergeSources,
            options: ["", "localFirst", "remoteFirst"],
            optionLabel: { value in
              switch value {
              case "localFirst": L10n.tr("本地优先 (localFirst)")
              case "remoteFirst": L10n.tr("远程优先 (remoteFirst)")
              default: L10n.tr("不合并")
              }
            }
          )
        }

        LabeledContent(L10n.tr("订阅信息 URL (subInfoUrl)")) {
          TextField(L10n.tr("可选"), text: $draft.subscriptionInfoURL)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: 400)
        }

        LabeledContent(L10n.tr("订阅信息 User-Agent")) {
          TextField(L10n.tr("可选"), text: $draft.subscriptionInfoUserAgent)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: 400)
        }

        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(L10n.tr("age 输出加密公钥 (age-public-key)"))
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
                Label(L10n.tr("后端生成新密钥对"), systemImage: "key.horizontal")
              }
            }
            .buttonStyle(.secondary(.small))
            .disabled(isGeneratingAgeKey)
          }
          TextField("age1...", text: $draft.agePublicKey, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .font(SubStoreTypography.code)
            .lineLimit(1...3)
            .autocorrectionDisabled()
        }
        .padding(.vertical, 2)

        SubStoreMenuSelectRow(
          L10n.tr("远程失败处理 (ignoreFailedRemoteFile)"),
          selection: $draft.failureMode,
          options: ["disabled", "enabled", "quiet"],
          optionLabel: { value in
            switch value {
            case "enabled": L10n.tr("忽略并继续")
            case "quiet": L10n.tr("静默忽略")
            default: L10n.tr("严格报错")
            }
          }
        )
      }
    } header: {
      Text(L10n.tr("高级选项"))
    }
  }

  // MARK: - 底部操作栏

  private var bottomActionBar: some View {
    FormBottomActionBar {
      Button(L10n.tr("取消")) {
        requestDismiss()
      }
      .buttonStyle(.secondary(.regular))
      .keyboardShortcut(.cancelAction)
      .disabled(store.writeState == .submitting)
      .accessibilityIdentifier("关闭文件编辑")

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
            Text(L10n.tr("取消预览"))
          }
        } else {
          Label(L10n.tr("即时预览"), systemImage: "eye")
        }
      }
      .buttonStyle(.secondary(.regular))
      .disabled(!draft.isValid && !isPreviewing)
      .accessibilityIdentifier("文件即时预览")

      Button {
        submitSave()
      } label: {
        if store.writeState == .submitting {
          ProgressView()
            .controlSize(.small)
        } else {
          Label(L10n.tr("保存文件"), systemImage: "checkmark")
        }
      }
      .buttonStyle(.primary(.regular))
      .disabled(store.writeState == .submitting)
      .keyboardShortcut("s", modifiers: .command)
      .accessibilityIdentifier("保存文件")
    }
  }

  // MARK: - 计算与状态逻辑

  private var contentStatsText: String {
    if draft.content.isEmpty { return L10n.tr("空内容") }
    let lineCount = draft.content.split(separator: "\n", omittingEmptySubsequences: false).count
    let byteCount = ByteCountFormatter.string(
      fromByteCount: Int64(draft.content.utf8.count),
      countStyle: .file
    )
    return L10n.tr("%lld 行 · %@", lineCount, byteCount)
  }

  private var sourceNames: [String] {
    switch draft.sourceType {
    case .subscription:
      store.subscriptions.map(\.name)
    case .collection:
      store.collections.map(\.name)
    default:
      []
    }
  }

  private func hasNonDefaultAdvancedValues(_ value: FileDraft) -> Bool {
    !value.proxy.isEmpty
      || !value.mergeSources.isEmpty
      || !value.subscriptionInfoURL.isEmpty
      || !value.subscriptionInfoUserAgent.isEmpty
      || !value.agePublicKey.isEmpty
      || value.failureMode != "disabled"
  }

  private func loadDraft() async {
    isLoading = true
    loadError = nil
    do {
      draft = try await store.draft(for: route)
      baselineDraft = draft
      previewExcludedProcessIDs.removeAll()
      expandsAdvanced = hasNonDefaultAdvancedValues(draft)
      isLoading = false
    } catch {
      loadError = error.localizedDescription
      isLoading = false
    }
  }

  private func requestDismiss() {
    if hasUnsavedChanges {
      showsDiscardConfirmation = true
    } else {
      onClose()
    }
  }

  private func validateDraft() -> Bool {
    guard let issue = store.validationIssue(for: draft) else { return true }
    selectedTab = .general
    validationMessage = issue
    return false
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
      preview = FilePreviewPresentation(result: result, draft: previewDraft)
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
      notifications.show(title: L10n.tr("尚未连接后端，无法生成密钥"), kind: .error, channel: "age.key")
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
        title: L10n.tr("已填入新 age 公钥，对应私钥已复制到剪贴板，请妥善保存"),
        kind: .success,
        duration: 5,
        channel: "age.key"
      )
    }
  }
}

private struct FilePreviewPresentation: Identifiable {
  let id = UUID()
  let result: FilePreviewResult
  let draft: FileDraft
}
