import SwiftUI

/// macOS 分享编辑器：
/// - 支持来源与策略 / 外观与安全双分段切换；
/// - 支持永不过期 / 按时长 / 按日期时间（含后端版本 2.22.6 兼容性检测）/ 按次数失效模式；
/// - 实时 Token 冲突校验与二维码/链接预览，联动图标库、标签与 Age 密钥助手；
/// - 内置脏状态检测与关闭防误关确认，支持 `Cmd+S` 保存并自动复制分享链接。
struct ShareEditorView: View {
  enum WorkspaceTab: String, CaseIterable, Identifiable {
    case general
    case policy

    var id: Self { self }

    var title: String {
      switch self {
      case .general: L10n.tr("来源与策略")
      case .policy: L10n.tr("外观与安全")
      }
    }
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores: AppTabStores?
  @Environment(ResourceSyncBus.self) private var syncBus: ResourceSyncBus?

  let route: SharesRoute
  let store: SharesStore
  let onClose: () -> Void
  var onDidMutate: (() -> Void)?

  @State private var draft = ShareDraft()
  @State private var baselineDraft = ShareDraft()
  @State private var selectedTab = WorkspaceTab.general
  @State private var loadError: String?
  @State private var showsDiscardConfirmation = false
  @State private var validationMessage: String?
  @State private var showsTagPicker = false
  @State private var showsIconLibrary = false
  @State private var showsAgeKeyHelper = false
  @State private var showsSourcePicker = false
  @State private var showsExpirationDatePicker = false
  @State private var dateTimeCompatibilityError: String?

  private var isEditing: Bool {
    if case .edit = route { return true }
    return false
  }

  private var isDirty: Bool {
    loadError == nil && draft != baselineDraft
  }

  var body: some View {
    VStack(spacing: 0) {
      topHeaderBar

      Group {
        if let loadError {
          ScrollView {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: L10n.tr("加载失败"),
              message: "\(loadError)",
              tone: .bad,
              actionTitle: L10n.tr("重试"),
              actionSystemImage: "arrow.clockwise"
            ) {
              loadDraft()
            }
            .frame(maxWidth: 460)
            .padding(32)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(SubStorePalette.desk)
        } else {
          editorBody
        }
      }
    }
    .frame(minWidth: 660, idealWidth: 740, minHeight: 580, idealHeight: 680)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .interactiveDismissDisabled(isDirty || store.writeState == .submitting)
    .task { loadDraft() }
    .sheet(isPresented: $showsTagPicker) {
      ResourceTagPickerSheet(
        tagsText: $draft.tags,
        suggestions: store.tags(orderedBy: tabStores?.settings.tagOrder ?? []),
        currentModule: .share,
        showOtherModules: true
      )
    }
    .onChange(of: syncBus?.tagMutationRevision ?? 0) { _, _ in
      guard let event = syncBus?.lastTagMutationEvent, event.modules.contains(.share) else {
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
          itemID: draft.sourceName
        )
      ) { selection in
        draft.type = ShareResourceType(rawValue: selection.groupID)
        draft.sourceName = selection.itemID
      }
    }
    .sheet(isPresented: $showsExpirationDatePicker) {
      ShareExpirationDatePickerSheet(selection: draft.exactDate) {
        draft.exactDate = $0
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
        reason: L10n.tr("当前分享的修改尚未保存，放弃后无法恢复。"),
        confirmTitle: L10n.tr("放弃更改"),
        cancelTitle: L10n.tr("继续编辑")
      ) {
        draft = baselineDraft
        onClose()
      }
    }
    .alert(
      L10n.tr("无法使用按日期时间失效"),
      isPresented: Binding(
        get: { dateTimeCompatibilityError != nil },
        set: { if !$0 { dateTimeCompatibilityError = nil } }
      )
    ) {
      Button(L10n.tr("好"), role: .cancel) { dateTimeCompatibilityError = nil }
    } message: {
      Text(dateTimeCompatibilityError ?? "")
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
            Text(isEditing ? L10n.tr("编辑分享") : L10n.tr("新建分享"))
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
        .accessibilityIdentifier("关闭分享编辑")

        Button {
          Task { await submitSave() }
        } label: {
          if store.writeState == .submitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.small))
        .disabled(
          loadError != nil || store.writeState == .submitting || store.isTokenDuplicate(draft)
        )
        .keyboardShortcut("s", modifiers: .command)
        .accessibilityIdentifier("顶栏保存分享")
      }

      SubStoreSegmented(
        selection: $selectedTab,
        options: WorkspaceTab.allCases
      ) { tab in
        Text(verbatim: tab.title)
      }
      .accessibilityIdentifier("分享编辑分段")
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
        sourceSection
        expirationSection
        tokenAndPreviewSection
      case .policy:
        appearanceSection
        identitySection
        encryptionSection
      }
    }
    .deskForm(.compact, bottomMargin: 28)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text(
          verbatim: store.isTokenDuplicate(draft)
            ? L10n.tr("自定义 Token 已被占用")
            : (draft.isValid ? L10n.tr("保存后将自动复制公开分享链接") : L10n.tr("请检查来源资源与失效策略参数"))
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(
          store.isTokenDuplicate(draft)
            ? SubStorePalette.danger
            : (draft.isValid ? SubStorePalette.ink3 : SubStorePalette.warning)
        )

        Spacer()

        Button(L10n.tr("取消")) {
          requestDismiss()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(store.writeState == .submitting)

        Button {
          Task { await submitSave() }
        } label: {
          if store.writeState == .submitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存并复制链接"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(store.writeState == .submitting || store.isTokenDuplicate(draft))
        .accessibilityIdentifier("保存分享")
      }
    }
  }

  // MARK: - 来源选择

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
      .disabled(isEditing)
      .accessibilityIdentifier("分享 来源选择")
      .accessibilityValue(sourceSummary)
    } header: {
      Text(L10n.tr("被分享的资源"))
    } footer: {
      if isEditing {
        Text(L10n.tr("编辑已有分享时来源资源不可变更；如需更换来源请新建分享。"))
      }
    }
  }

  // MARK: - 失效策略

  private var expirationSection: some View {
    Section {
      SubStoreMenuSelectRow(
        L10n.tr("失效方式"),
        selection: $draft.expirationMode,
        options: ShareExpirationMode.editorCases,
        optionLabel: \.title
      )
      .accessibilityIdentifier("分享 失效方式")

      switch draft.expirationMode {
      case .forever:
        LabeledContent(L10n.tr("有效期")) {
          Text(L10n.tr("永不过期"))
        }
      case .duration:
        LabeledContent(L10n.tr("有效时长")) {
          HStack(spacing: 8) {
            TextField(L10n.tr("例如 30"), text: $draft.expiresValue)
              .textFieldStyle(.roundedBorder)
              .multilineTextAlignment(.trailing)
              .monospacedDigit()
              .frame(width: 110)
              .accessibilityIdentifier("分享有效时长")

            SubStoreMenuSelect(
              selection: $draft.expiresUnit,
              options: ShareExpirationUnit.allCases,
              minWidth: 80,
              label: \.title
            )
          }
        }
      case .dateTime:
        Button {
          showsExpirationDatePicker = true
        } label: {
          FormChevronRow {
            HStack {
              Text(L10n.tr("失效时间"))
                .foregroundStyle(SubStorePalette.ink)
              Spacer()
              Text(verbatim: ShareExpirationDateContract.formatted(draft.exactDate))
                .font(SubStoreTypography.formValue)
                .monospacedDigit()
                .foregroundStyle(SubStorePalette.ink2)
            }
          }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("分享 失效时间选择")
        .accessibilityValue(ShareExpirationDateContract.formatted(draft.exactDate))
      case .count:
        LabeledContent(L10n.tr("可使用总次数")) {
          TextField(L10n.tr("例如 10"), text: $draft.count)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 120)
            .accessibilityIdentifier("分享可用次数")
        }
        LabeledContent(L10n.tr("已使用次数")) {
          Text(verbatim: draft.usedCount.isEmpty ? "0" : draft.usedCount)
            .font(SubStoreTypography.formValue)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
        }
      case .unknown:
        Text(L10n.tr("当前版本无法编辑此失效方式"))
          .foregroundStyle(SubStorePalette.ink3)
      }
    } header: {
      Text(L10n.tr("失效策略"))
    }
  }

  // MARK: - 自定义 Token 与实时预览

  private var tokenAndPreviewSection: some View {
    let duplicateToken = store.isTokenDuplicate(draft)
    return Section {
      VStack(alignment: .leading, spacing: 8) {
        LabeledContent(L10n.tr("自定义 Token")) {
          TextField(L10n.tr("留空自动生成随机 Token"), text: $draft.token)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .font(SubStoreTypography.code)
            .frame(maxWidth: 340)
            .accessibilityIdentifier("分享 Token")
        }

        if duplicateToken {
          SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
            Text(L10n.tr("该 Token 已被其他分享使用，请更换唯一值。"))
          }
        }
      }

      if let previewURL = store.previewPublicURL(for: draft) {
        HStack(alignment: .center, spacing: 16) {
          QRCodeImage(
            value: previewURL.absoluteString,
            maximumDimension: 136,
            accessibilityLabel: L10n.tr("实时分享二维码")
          )

          VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("实时分享预览"))
              .font(SubStoreTypography.section)
              .foregroundStyle(SubStorePalette.ink2)

            Text(verbatim: previewURL.absoluteString)
              .font(SubStoreTypography.code)
              .foregroundStyle(SubStorePalette.ink3)
              .textSelection(.enabled)
              .lineLimit(4)

            HStack(spacing: 8) {
              Button {
                ClipboardService.copy(previewURL.absoluteString)
                notifications.show(
                  title: L10n.tr("预览链接已复制"),
                  kind: .success,
                  channel: "shares.editor.preview"
                )
              } label: {
                Label(L10n.tr("复制链接"), systemImage: "doc.on.doc")
              }
              .buttonStyle(.secondary(.small))

              Button {
                if let saved = ShareQRCodeExporter.savePNGWithPanel(
                  for: previewURL.absoluteString,
                  suggestedName: previewDisplayTitle
                ) {
                  notifications.show(
                    title: L10n.tr("已保存二维码至 %@", saved.lastPathComponent),
                    kind: .success,
                    channel: "shares.editor.preview"
                  )
                }
              } label: {
                Label(L10n.tr("保存 PNG…"), systemImage: "square.and.arrow.down")
              }
              .buttonStyle(.quiet(.small))
            }
          }
          Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
      } else {
        Text(L10n.tr("输入自定义 Token 或保存后将实时生成公开分享链接与二维码。"))
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
      }
    } header: {
      Text(L10n.tr("Token 与实时预览"))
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
          Text(L10n.tr("点击图标或按钮打开在线图标仓库，也可直接输入自定义图标地址"))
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

  // MARK: - 名称与标签

  private var identitySection: some View {
    Section {
      LabeledContent(L10n.tr("显示名称")) {
        TextField(L10n.tr("可选，用于列表友好展示"), text: $draft.displayName)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 360)
          .accessibilityIdentifier("分享显示名称")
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
    }
  }

  // MARK: - Age 加密

  private var encryptionSection: some View {
    Section {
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
      Text(L10n.tr("加密保护"))
    }
  }

  // MARK: - 辅助计算与提交

  private var previewDisplayTitle: String {
    let display = draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !display.isEmpty { return display }
    if !draft.normalizedSourceName.isEmpty { return draft.normalizedSourceName }
    return L10n.tr("未命名分享")
  }

  private var tagSummary: String {
    let tags = draft.normalizedTags
    return tags.isEmpty ? L10n.tr("未选择") : tags.joined(separator: L10n.tr("、"))
  }

  private var sourceGroups: [ResourceSourceGroup] {
    var groups: [ResourceSourceGroup] =
      ShareResourceType.knownCases.map { type in
        var items = store.sourceNames(for: type).map {
          ResourceSourceItem(
            id: $0,
            title: store.sourceDisplayName(for: type, name: $0)
          )
        }
        if type == draft.type,
          !draft.sourceName.isEmpty,
          !items.contains(where: { $0.id == draft.sourceName })
        {
          items.insert(
            ResourceSourceItem(
              id: draft.sourceName,
              title: draft.sourceName,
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

    if !ShareResourceType.knownCases.contains(draft.type) {
      groups.insert(
        ResourceSourceGroup(
          id: draft.type.rawValue,
          title: draft.type.title,
          systemImage: draft.type.systemImage,
          items: draft.sourceName.isEmpty
            ? []
            : [
              ResourceSourceItem(
                id: draft.sourceName,
                title: draft.sourceName,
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
      draft.sourceName.isEmpty
      ? L10n.tr("未选择来源")
      : store.sourceDisplayName(for: draft.type, name: draft.sourceName)
    return "\(draft.type.title) · \(name)"
  }

  private func loadDraft() {
    do {
      draft = try store.draft(for: route)
      baselineDraft = draft
      loadError = nil
    } catch {
      loadError = error.localizedDescription
    }
  }

  private func requestDismiss() {
    if isDirty {
      showsDiscardConfirmation = true
    } else {
      onClose()
    }
  }

  private func submitSave() async {
    guard draft.isValid, !store.isTokenDuplicate(draft) else {
      selectedTab = .general
      validationMessage =
        store.isTokenDuplicate(draft)
        ? L10n.tr("自定义 Token 已被占用，请更换")
        : L10n.tr("请检查来源资源与失效策略参数是否完整有效")
      return
    }

    if draft.expirationMode == .dateTime {
      do {
        let environment = try await appState.refreshEnvironment()
        guard ShareExpirationDateContract.supportsBackendVersion(environment.version) else {
          dateTimeCompatibilityError = L10n.tr(
            "当前后端版本为 %@，按日期时间失效需要 %@ 或更高版本。",
            environment.version ?? L10n.tr("未知"),
            ShareExpirationDateContract.minimumBackendVersion
          )
          return
        }
      } catch is CancellationError {
        return
      } catch {
        dateTimeCompatibilityError = L10n.tr("无法刷新后端版本，请检查连接后重试。")
        return
      }
    }

    if let url = await store.save(draft) {
      ClipboardService.copy(url.absoluteString)
      notifications.show(
        title: L10n.tr("分享已保存并复制链接"),
        kind: .success,
        channel: "shares.save"
      )
      onDidMutate?()
      onClose()
    } else if case .failed(let message) = store.writeState {
      validationMessage = message
    }
  }
}
