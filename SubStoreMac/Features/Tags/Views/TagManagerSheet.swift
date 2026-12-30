import SwiftUI

/// macOS 原生全局标签管理弹窗：
/// - 展示全部标签的跨模块计数徽章（订阅 / 组合 / 分享 / 文件 / 同步）与 `subscriptionTags` 关联引用计数；
/// - 支持拖拽排序与上下微调并自动保存至全局 `tagOrder`（`POST /api/tags/order`，旧后端降级 `PATCH /api/settings`）；
/// - 支持新建、重命名、独立多选「合并标签」、删除与重置全局排序，完整接入 `/api/tags/preview` 影响预览与 `TAG_IMPACT_CHANGED` 乐观冲突刷新。
struct TagManagerSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores
  @Environment(ResourceSyncBus.self) private var syncBus

  var onMutated: ((TagMutationEvent) -> Void)?

  @State private var controller: TagManagerController?
  @State private var searchText = ""
  @State private var showsCreateBar = false
  @State private var newTagName = ""
  @State private var orderedSummaries: [TagSummaryItem] = []

  // 二级操作子弹窗
  @State private var renameSourceTag: String?
  @State private var renameTargetName = ""
  @State private var showsMergeSheet = false
  @State private var mergeSourceTags: [String] = []
  @State private var mergeTargetName = ""
  @State private var deleteTargetTag: String?
  @State private var showsResetOrderConfirm = false

  private var supportsTagsAPI: Bool {
    appState.environment?.supportsTags ?? false
  }

  private var includeShares: Bool {
    (appState.environment?.supportsShare ?? false) || !tabStores.shares.shares.isEmpty
  }

  private var summaries: [TagSummaryItem] {
    controller?.summaries
      ?? tabStores.buildGlobalTagSummaries(includeShares: includeShares)
  }

  private var filteredSummaries: [TagSummaryItem] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return orderedSummaries }
    return summaries.filter { $0.name.localizedCaseInsensitiveContains(query) }
  }

  private var isSubmitting: Bool {
    controller?.isSubmitting ?? false
  }

  private var hasCustomOrder: Bool {
    controller?.hasCustomOrder ?? !tabStores.settings.tagOrder.isEmpty
  }

  private var createValidationError: String? {
    ResourceTags.validateTagName(
      newTagName,
      existingTags: Set(summaries.map(\.name)),
      disallowDuplicate: true
    )
  }

  private var canSubmitCreate: Bool {
    !ResourceTags.normalizeName(newTagName).isEmpty && createValidationError == nil && !isSubmitting
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      VStack(alignment: .leading, spacing: 10) {
        if !supportsTagsAPI {
          SubStoreBanner(tone: .warn, systemImage: "info.circle.fill") {
            Text(
              L10n.tr(
                "当前后端版本较旧，已启用兼容模式：排序与新建通过设置接口保存，重命名、合并与删除将逐条更新资源。"
              )
            )
          }
        }

        toolbarRow

        if showsCreateBar {
          createTagBar
        }

        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !summaries.isEmpty {
          Text(L10n.tr("搜索筛选状态下暂不支持拖拽排序"))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        } else if summaries.count > 1 {
          Text(L10n.tr("拖拽左侧手柄或使用上下箭头调整全局标签显示顺序，调整后自动保存"))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        }

        contentList
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 14)
      .frame(maxWidth: .infinity, maxHeight: .infinity)

      FormBottomActionBar {
        Text(L10n.tr("共 %lld 个标签 · 全局顺序同步至订阅、文件、产物、分享与归档", summaries.count))
          .font(SubStoreTypography.tag)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Button(L10n.tr("完成")) {
          dismiss()
        }
        .buttonStyle(.primary(.regular))
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("关闭全局标签管理")
      }
    }
    .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 600)
    .background(SubStorePalette.desk)
    .tint(SubStorePalette.control)
    .environment(\.locale, preferences.effectiveLocale)
    .task {
      let instance = TagManagerController(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL,
        supportsTagsAPI: supportsTagsAPI,
        includeShares: includeShares,
        tabStores: tabStores,
        syncBus: syncBus
      )
      controller = instance
      orderedSummaries = instance.summaries
      await instance.loadInitialData()
      orderedSummaries = instance.summaries
    }
    .onChange(of: summaries) { _, next in
      orderedSummaries = next
    }
    .onChange(of: supportsTagsAPI) { _, nextSupportsTags in
      guard let controller else { return }
      Task {
        await controller.updateCapabilities(
          supportsTagsAPI: nextSupportsTags,
          includeShares: includeShares
        )
        orderedSummaries = controller.summaries
      }
    }
    .onChange(of: includeShares) { _, nextIncludeShares in
      guard let controller else { return }
      Task {
        await controller.updateCapabilities(
          supportsTagsAPI: supportsTagsAPI,
          includeShares: nextIncludeShares
        )
        orderedSummaries = controller.summaries
      }
    }
    .onChange(of: syncBus.tagMutationRevision) { _, _ in
      if let event = syncBus.lastTagMutationEvent {
        onMutated?(event)
      }
    }
    .sheet(
      isPresented: Binding(
        get: { renameSourceTag != nil },
        set: {
          if !$0 {
            renameSourceTag = nil
            controller?.resetPreview()
          }
        }
      )
    ) {
      if let source = renameSourceTag, let controller {
        renameDialog(source: source, controller: controller)
          .environment(\.locale, preferences.effectiveLocale)
      }
    }
    .sheet(
      isPresented: $showsMergeSheet,
      onDismiss: {
        controller?.resetPreview()
      }
    ) {
      if let controller {
        mergeDialog(controller: controller)
          .environment(\.locale, preferences.effectiveLocale)
      }
    }
    .sheet(
      isPresented: Binding(
        get: { deleteTargetTag != nil },
        set: {
          if !$0 {
            deleteTargetTag = nil
            controller?.resetPreview()
          }
        }
      )
    ) {
      if let target = deleteTargetTag, let controller {
        deleteDialog(target: target, controller: controller)
          .environment(\.locale, preferences.effectiveLocale)
      }
    }
    .sheet(isPresented: $showsResetOrderConfirm) {
      SubStoreConfirmSheet.attentionConfirm(
        title: L10n.tr("重置全局标签排序"),
        headingIcon: "arrow.counterclockwise",
        subject: SubStoreConfirmSheet.Subject(
          icon: "line.3.horizontal.decrease.circle",
          name: L10n.tr("自定义全局标签顺序"),
          meta: L10n.tr("共 %lld 个已排序标签", tabStores.settings.tagOrder.count)
        ),
        reason: L10n.tr("确认清除自定义的全局标签顺序并恢复默认排序吗？"),
        confirmTitle: L10n.tr("确认重置"),
        confirmIcon: "arrow.counterclockwise"
      ) {
        Task { await performResetOrder() }
      }
      .environment(\.locale, preferences.effectiveLocale)
    }
  }

  // MARK: - 顶栏与工具条

  private var headerBar: some View {
    HStack(spacing: 10) {
      SubStoreTile(systemImage: "tag", tone: .blue, size: .small)
      VStack(alignment: .leading, spacing: 2) {
        Text(L10n.tr("标签管理"))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(L10n.tr("全局排序、重命名、合并与删除标签"))
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
      }
      Spacer()
      StatusPill(
        supportsTagsAPI ? L10n.tr("原子接口") : L10n.tr("兼容模式"),
        tone: supportsTagsAPI ? .ok : .warn
      )
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  private var toolbarRow: some View {
    HStack(spacing: 8) {
      SubStoreSearchField(L10n.tr("搜索标签"), text: $searchText, desk: true)

      Button {
        withAnimation(.snappy(duration: 0.2)) {
          showsCreateBar.toggle()
          if showsCreateBar {
            newTagName = ""
          }
        }
      } label: {
        Label(L10n.tr("新建"), systemImage: "plus")
      }
      .buttonStyle(.primary(.regular))
      .disabled(isSubmitting)
      .accessibilityIdentifier("标签管理新建按钮")

      Button {
        openMergeSheet()
      } label: {
        Label(L10n.tr("合并标签"), systemImage: "arrow.triangle.merge")
      }
      .buttonStyle(.secondary(.regular))
      .disabled(summaries.count < 2 || isSubmitting)
      .accessibilityIdentifier("标签管理合并按钮")

      if hasCustomOrder {
        Button {
          showsResetOrderConfirm = true
        } label: {
          Label(L10n.tr("重置排序"), systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(.secondary(.regular))
        .disabled(isSubmitting)
        .accessibilityIdentifier("标签管理重置排序按钮")
      }
    }
  }

  private var createTagBar: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        TextField(L10n.tr("输入新标签名称，回车添加"), text: $newTagName)
          .textFieldStyle(.plain)
          .font(SubStoreTypography.body)
          .padding(.horizontal, 10)
          .frame(height: SubStoreMetrics.Size.searchFieldHeight)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(
              cornerRadius: SubStoreMetrics.Radius.searchField, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.searchField, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
          .onSubmit {
            Task { await performCreateTag() }
          }
          .accessibilityIdentifier("全局新建标签输入框")

        Button(L10n.tr("添加")) {
          Task { await performCreateTag() }
        }
        .buttonStyle(.primary(.regular))
        .disabled(!canSubmitCreate)
        .accessibilityIdentifier("全局确认新建标签按钮")
      }

      if let createValidationError {
        Text(verbatim: createValidationError)
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.dangerStrong)
      }
    }
  }

  // MARK: - 主列表

  @ViewBuilder
  private var contentList: some View {
    if controller?.isLoading == true && summaries.isEmpty {
      VStack(spacing: 10) {
        Spacer()
        ProgressView()
        Text(L10n.tr("正在加载全局标签…"))
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .subStoreCard(padding: 16)
    } else if summaries.isEmpty {
      EmptyStateCard(
        systemImage: "tag",
        title: L10n.tr("暂无标签"),
        message: L10n.tr("为订阅、分享、文件或同步配置添加标签后，可在此统一管理与排序。"),
        tone: .neutral
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if filteredSummaries.isEmpty {
      EmptyStateCard(
        systemImage: "magnifyingglass",
        title: L10n.tr("未找到匹配的标签"),
        message: L10n.tr("请尝试更换搜索词或清空筛选条件。"),
        tone: .neutral,
        actionTitle: L10n.tr("清除搜索"),
        actionSystemImage: "xmark.circle"
      ) {
        searchText = ""
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      List {
        ForEach(Array(orderedSummaries.enumerated()), id: \.element.id) { index, item in
          tagSummaryRow(item, index: index, canReorder: true)
            .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
            .listRowSeparator(.hidden)
        }
        .onMove { offsets, destination in
          moveTags(fromOffsets: offsets, toOffset: destination)
        }
      }
      .listStyle(.inset)
      .clipShape(RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    } else {
      ScrollView {
        LazyVStack(spacing: 6) {
          ForEach(Array(filteredSummaries.enumerated()), id: \.element.id) { index, item in
            tagSummaryRow(item, index: index, canReorder: false)
          }
        }
        .padding(8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .subStoreCard(padding: 0)
    }
  }

  private func tagSummaryRow(
    _ item: TagSummaryItem,
    index: Int,
    canReorder: Bool
  ) -> some View {
    let badges = item.scopeBadges(includeShares: includeShares)

    return HStack(spacing: 10) {
      if canReorder {
        Image(systemName: "line.3.horizontal")
          .font(SubStoreTypography.icon(12))
          .foregroundStyle(SubStorePalette.faint)
          .help(L10n.tr("拖拽排序"))
      }

      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          Text(verbatim: item.name)
            .font(SubStoreTypography.rowTitle)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          Text(L10n.tr("%lld 项", item.totalCount))
            .font(SubStoreTypography.tag)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.ink3)
        }

        HStack(spacing: 6) {
          if item.isUnused {
            StatusPill(L10n.tr("未使用"), tone: .neutral)
          } else {
            ForEach(badges) { badge in
              KindTag(verbatim: "\(badge.scope.badgeTitle) \(badge.count)")
            }
            if item.counts.subscriptionTags > 0 {
              StatusPill(
                L10n.tr("关联订阅 %lld", item.counts.subscriptionTags),
                tone: .blue
              )
            }
          }
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

      if canReorder && orderedSummaries.count > 1 {
        HStack(spacing: 2) {
          Button {
            moveTag(at: index, offset: -1)
          } label: {
            Image(systemName: "arrow.up")
              .font(SubStoreTypography.icon(11, .semibold))
              .frame(width: 22, height: 22)
          }
          .buttonStyle(.plain)
          .disabled(index == 0 || isSubmitting)
          .foregroundStyle(
            index == 0 || isSubmitting ? SubStorePalette.disabled : SubStorePalette.ink3
          )

          Button {
            moveTag(at: index, offset: 1)
          } label: {
            Image(systemName: "arrow.down")
              .font(SubStoreTypography.icon(11, .semibold))
              .frame(width: 22, height: 22)
          }
          .buttonStyle(.plain)
          .disabled(index == orderedSummaries.count - 1 || isSubmitting)
          .foregroundStyle(
            index == orderedSummaries.count - 1 || isSubmitting
              ? SubStorePalette.disabled
              : SubStorePalette.ink3
          )
        }
      }

      Button(L10n.tr("重命名")) {
        openRenameSheet(for: item.name)
      }
      .buttonStyle(.secondary(.small))
      .disabled(isSubmitting)
      .accessibilityIdentifier("重命名标签-\(item.name)")

      Button(L10n.tr("删除"), role: .destructive) {
        openDeleteSheet(for: item.name)
      }
      .buttonStyle(.danger(.small))
      .disabled(isSubmitting)
      .accessibilityIdentifier("删除标签-\(item.name)")
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 8)
    .background(
      SubStorePalette.card,
      in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
        .strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }

  // MARK: - 重命名子弹窗

  private func renameDialog(
    source: String,
    controller: TagManagerController
  ) -> some View {
    let normalizedTarget = ResourceTags.normalizeName(renameTargetName)
    let validationError = ResourceTags.validateTagName(renameTargetName)
    let willMerge =
      !normalizedTarget.isEmpty
      && normalizedTarget != source
      && summaries.contains { $0.name == normalizedTarget }
    let mutation: TagMutation? =
      validationError == nil && !normalizedTarget.isEmpty && normalizedTarget != source
      ? .rename(from: source, to: normalizedTarget)
      : nil

    return VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        Text(L10n.tr("重命名标签"))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)

        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("原标签"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)
          KindTag(verbatim: source)
        }

        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("新标签名称"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)
          TextField(L10n.tr("请输入新的标签名称"), text: $renameTargetName)
            .textFieldStyle(.roundedBorder)
            .onChange(of: renameTargetName) { _, _ in
              let nextTarget = ResourceTags.normalizeName(renameTargetName)
              let nextError = ResourceTags.validateTagName(renameTargetName)
              if nextError == nil, !nextTarget.isEmpty, nextTarget != source {
                controller.schedulePreview(for: .rename(from: source, to: nextTarget))
              } else {
                controller.schedulePreview(for: nil)
              }
            }
            .accessibilityIdentifier("重命名目标标签输入")

          if let validationError {
            Text(verbatim: validationError)
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.dangerStrong)
          } else if willMerge {
            Text(L10n.tr("目标标签已存在，保存后将自动合并并去重"))
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.warning)
          }
        }

        if let mutation {
          TagImpactPreviewView(
            state: controller.previewState,
            conflictNotice: controller.impactConflictNotice,
            isLegacyEstimate: !supportsTagsAPI
          ) {
            controller.retryPreview(for: mutation)
          }
        }
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) {
          renameSourceTag = nil
          controller.resetPreview()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(controller.isSubmitting)

        Button(L10n.tr("确认")) {
          guard let mutation else { return }
          Task { await performCommit(mutation, closeOnSuccess: { renameSourceTag = nil }) }
        }
        .buttonStyle(.primary(.regular))
        .disabled(mutation == nil || controller.currentImpact == nil || controller.isSubmitting)
        .accessibilityIdentifier("确认重命名标签按钮")
      }
    }
    .frame(minWidth: 460, idealWidth: 500)
    .background(SubStorePalette.desk)
  }

  // MARK: - 独立「合并标签」多选子弹窗

  private func mergeDialog(controller: TagManagerController) -> some View {
    let normalizedTarget = ResourceTags.normalizeName(mergeTargetName)
    let validationError = mergeValidationError(target: normalizedTarget)
    let distinctSources = mergeSourceTags.filter { $0 != normalizedTarget }
    let mutation: TagMutation? =
      validationError == nil && !normalizedTarget.isEmpty && !distinctSources.isEmpty
      ? .merge(sources: distinctSources, target: normalizedTarget)
      : nil

    return VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        Text(L10n.tr("合并标签"))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)

        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("选择要合并的标签"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)

          ScrollView {
            SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
              ForEach(summaries) { item in
                let selected = mergeSourceTags.contains(item.name)
                SubStoreFilterChip(
                  verbatim: item.name,
                  systemImage: selected ? "checkmark" : nil,
                  selected: selected
                ) {
                  toggleMergeSource(item.name, controller: controller)
                }
                .accessibilityIdentifier("合并源标签-\(item.name)")
              }
            }
            .padding(10)
          }
          .frame(maxHeight: 140)
          .subStoreCard(padding: 0)
        }

        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("合并后的目标标签"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)

          TextField(L10n.tr("输入或从上方点选目标标签名称"), text: $mergeTargetName)
            .textFieldStyle(.roundedBorder)
            .onChange(of: mergeTargetName) { _, _ in
              refreshMergePreview(controller: controller)
            }
            .accessibilityIdentifier("合并目标标签输入")

          if !mergeSourceTags.isEmpty {
            HStack(spacing: 6) {
              Text(L10n.tr("快捷选择："))
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.ink3)
              ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                  ForEach(mergeSourceTags, id: \.self) { tag in
                    SubStoreFilterChip(
                      verbatim: tag,
                      selected: normalizedTarget == tag
                    ) {
                      mergeTargetName = tag
                      refreshMergePreview(controller: controller)
                    }
                  }
                }
              }
            }
          }

          if let validationError {
            Text(verbatim: validationError)
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.dangerStrong)
          }
        }

        if let mutation {
          TagImpactPreviewView(
            state: controller.previewState,
            conflictNotice: controller.impactConflictNotice,
            isLegacyEstimate: !supportsTagsAPI
          ) {
            controller.retryPreview(for: mutation)
          }
        }
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) {
          showsMergeSheet = false
          controller.resetPreview()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(controller.isSubmitting)

        Button(L10n.tr("确认合并")) {
          guard let mutation else { return }
          Task { await performCommit(mutation, closeOnSuccess: { showsMergeSheet = false }) }
        }
        .buttonStyle(.primary(.regular))
        .disabled(mutation == nil || controller.currentImpact == nil || controller.isSubmitting)
        .accessibilityIdentifier("确认合并标签按钮")
      }
    }
    .frame(minWidth: 500, idealWidth: 560)
    .background(SubStorePalette.desk)
  }

  // MARK: - 删除子弹窗

  private func deleteDialog(
    target: String,
    controller: TagManagerController
  ) -> some View {
    let mutation = TagMutation.delete(tags: [target])

    return VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        Text(L10n.tr("删除标签"))
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)

        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("待删除标签"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)
          StatusPill(Text(verbatim: target), tone: .bad)
        }

        TagImpactPreviewView(
          state: controller.previewState,
          isDeleting: true,
          conflictNotice: controller.impactConflictNotice,
          isLegacyEstimate: !supportsTagsAPI
        ) {
          controller.retryPreview(for: mutation)
        }
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) {
          deleteTargetTag = nil
          controller.resetPreview()
        }
        .buttonStyle(.secondary(.regular))
        .disabled(controller.isSubmitting)

        Button(L10n.tr("确认删除"), role: .destructive) {
          Task { await performCommit(mutation, closeOnSuccess: { deleteTargetTag = nil }) }
        }
        .buttonStyle(.danger(.regular))
        .disabled(controller.currentImpact == nil || controller.isSubmitting)
        .accessibilityIdentifier("确认删除标签按钮")
      }
    }
    .frame(minWidth: 460, idealWidth: 500)
    .background(SubStorePalette.desk)
  }

  // MARK: - 动作编排

  private func openRenameSheet(for tag: String) {
    renameSourceTag = tag
    renameTargetName = tag
    controller?.resetPreview()
  }

  private func openMergeSheet() {
    mergeSourceTags = []
    mergeTargetName = ""
    controller?.resetPreview()
    showsMergeSheet = true
  }

  private func openDeleteSheet(for tag: String) {
    deleteTargetTag = tag
    controller?.schedulePreview(for: .delete(tags: [tag]))
  }

  private func toggleMergeSource(_ tag: String, controller: TagManagerController) {
    if let index = mergeSourceTags.firstIndex(of: tag) {
      mergeSourceTags.remove(at: index)
    } else {
      mergeSourceTags.append(tag)
      if mergeTargetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        mergeTargetName = tag
      }
    }
    refreshMergePreview(controller: controller)
  }

  private func mergeValidationError(target: String) -> String? {
    if let nameError = ResourceTags.validateTagName(mergeTargetName) {
      return nameError
    }
    if !target.isEmpty, !mergeSourceTags.isEmpty,
      mergeSourceTags.filter({ $0 != target }).isEmpty
    {
      return L10n.tr("请至少选择一个与目标标签不同的待合并标签")
    }
    return nil
  }

  private func refreshMergePreview(controller: TagManagerController) {
    let target = ResourceTags.normalizeName(mergeTargetName)
    let error = mergeValidationError(target: target)
    let distinctSources = mergeSourceTags.filter { $0 != target }
    if error == nil, !target.isEmpty, !distinctSources.isEmpty {
      controller.schedulePreview(for: .merge(sources: distinctSources, target: target))
    } else {
      controller.schedulePreview(for: nil)
    }
  }

  private func performCreateTag() async {
    guard let controller, canSubmitCreate else { return }
    let outcome = await controller.createTag(newTagName)
    switch outcome {
    case .created:
      newTagName = ""
      notifications.show(
        title: L10n.tr("标签创建成功"),
        kind: .success,
        channel: "tags.create"
      )
    case .failed(let message):
      notifications.show(
        title: message,
        kind: .error,
        channel: "tags.create"
      )
    }
  }

  private func moveTags(fromOffsets offsets: IndexSet, toOffset destination: Int) {
    let previous = orderedSummaries
    orderedSummaries.move(fromOffsets: offsets, toOffset: destination)
    let nextNames = orderedSummaries.map(\.name)
    guard nextNames != previous.map(\.name) else { return }
    Task {
      let ok = await controller?.saveTagOrder(nextNames) ?? false
      if ok {
        notifications.show(
          title: L10n.tr("标签顺序已保存"),
          kind: .success,
          channel: "tags.order"
        )
      } else {
        orderedSummaries = previous
        notifications.show(
          title: L10n.tr("保存标签顺序失败"),
          kind: .error,
          channel: "tags.order"
        )
      }
    }
  }

  private func moveTag(at index: Int, offset: Int) {
    let target = index + offset
    guard orderedSummaries.indices.contains(index), orderedSummaries.indices.contains(target) else {
      return
    }
    let previous = orderedSummaries
    orderedSummaries.swapAt(index, target)
    let nextNames = orderedSummaries.map(\.name)
    Task {
      let ok = await controller?.saveTagOrder(nextNames) ?? false
      if ok {
        notifications.show(
          title: L10n.tr("标签顺序已保存"),
          kind: .success,
          channel: "tags.order"
        )
      } else {
        orderedSummaries = previous
        notifications.show(
          title: L10n.tr("保存标签顺序失败"),
          kind: .error,
          channel: "tags.order"
        )
      }
    }
  }

  private func performResetOrder() async {
    let ok = await controller?.resetTagOrder() ?? false
    if ok {
      notifications.show(
        title: L10n.tr("标签顺序已保存"),
        kind: .success,
        channel: "tags.order"
      )
    } else {
      notifications.show(
        title: L10n.tr("保存标签顺序失败"),
        kind: .error,
        channel: "tags.order"
      )
    }
  }

  private func performCommit(
    _ mutation: TagMutation,
    closeOnSuccess: () -> Void
  ) async {
    guard let controller else { return }
    let outcome = await controller.commitMutation(mutation)
    switch outcome {
    case .succeeded(let totalUpdated, let refreshFailed):
      closeOnSuccess()
      controller.resetPreview()
      if refreshFailed {
        notifications.show(
          title: L10n.tr("操作已保存，但部分列表刷新失败。请刷新页面查看最新数据。"),
          kind: .error,
          channel: "tags.mutate"
        )
      } else {
        notifications.show(
          title: successToastMessage(for: mutation, totalUpdated: totalUpdated),
          kind: .success,
          channel: "tags.mutate"
        )
      }
    case .impactChanged(let notice):
      notifications.show(
        title: notice,
        kind: .error,
        channel: "tags.mutate"
      )
    case .failed(let message):
      notifications.show(
        title: message,
        kind: .error,
        channel: "tags.mutate"
      )
    }
  }

  private func successToastMessage(for mutation: TagMutation, totalUpdated: Int) -> String {
    switch mutation {
    case .rename:
      totalUpdated > 0
        ? L10n.tr("重命名成功，已更新 %lld 个条目", totalUpdated)
        : L10n.tr("重命名成功")
    case .merge:
      totalUpdated > 0
        ? L10n.tr("合并成功，已更新 %lld 个条目", totalUpdated)
        : L10n.tr("合并成功")
    case .delete:
      totalUpdated > 0
        ? L10n.tr("删除成功，已更新 %lld 个条目", totalUpdated)
        : L10n.tr("删除成功")
    }
  }
}
