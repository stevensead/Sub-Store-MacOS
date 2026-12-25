import SwiftUI

/// macOS 桌面资源标签多选与排序弹窗（零 UIKit 依赖）：
/// - 支持已选标签拖拽排序、上下微调、搜索与新建标签；
/// - 遵循全局 `tagOrder` 显示可用标签，并支持展示「其他模块已有标签」与来源模块角标，一键点击复用；
/// - 组合订阅选择关联订阅标签（`subscriptionTags`）时通过 `showOtherModules: false` 自动关闭跨模块建议；
/// - 顶部内置「管理」入口直达 `TagManagerSheet`，全局重命名/合并/删除后自动同步当前已选标签。
struct ResourceTagPickerSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState: AppState?
  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(AppNotificationCenter.self) private var notifications: AppNotificationCenter?
  @Environment(AppTabStores.self) private var tabStores: AppTabStores?
  @Environment(ResourceSyncBus.self) private var syncBus: ResourceSyncBus?

  @Binding private var tagsText: String
  private let suggestions: [String]
  private let title: String
  private let currentModule: TagModuleKey?
  private let showOtherModules: Bool
  private let explicitOtherModuleTags: [CrossModuleTagOption]

  @State private var selectedTags: [String]
  @State private var searchText = ""
  @State private var newTag = ""
  @State private var showsTagManager = false

  init(
    tagsText: Binding<String>,
    suggestions: [String],
    title: String = L10n.tr("选择标签"),
    currentModule: TagModuleKey? = nil,
    showOtherModules: Bool = true,
    otherModuleTags: [CrossModuleTagOption] = []
  ) {
    _tagsText = tagsText
    self.suggestions = suggestions
    self.title = title
    self.currentModule = currentModule
    self.showOtherModules = showOtherModules
    self.explicitOtherModuleTags = otherModuleTags
    _selectedTags = State(initialValue: ResourceTags.parse(tagsText.wrappedValue))
  }

  private var includeShares: Bool {
    guard let tabStores else { return true }
    return (appState?.environment?.supportsShare ?? false) || !tabStores.shares.shares.isEmpty
  }

  private var crossModuleCollection: CrossModuleTagCollection? {
    guard let currentModule, let tabStores else { return nil }
    return tabStores.collectCrossModuleTags(
      for: currentModule,
      includeShares: includeShares,
      includeOtherModules: showOtherModules
    )
  }

  private var canOpenTagManager: Bool {
    appState != nil && preferences != nil && notifications != nil && tabStores != nil
      && syncBus != nil
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      VStack(spacing: 12) {
        HStack(spacing: 10) {
          SubStoreSearchField(L10n.tr("搜索已有标签"), text: $searchText, desk: true)

          HStack(spacing: 6) {
            TextField(L10n.tr("新建标签（回车添加）"), text: $newTag)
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
                RoundedRectangle(
                  cornerRadius: SubStoreMetrics.Radius.searchField, style: .continuous
                )
                .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
              }
              .onSubmit(addNewTag)
              .accessibilityIdentifier("新建标签")

            Button(L10n.tr("添加"), action: addNewTag)
              .buttonStyle(.secondary(.regular))
              .disabled(normalizedNewTag == nil)
              .accessibilityIdentifier("添加新建标签")
          }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)

        HStack(alignment: .top, spacing: 14) {
          selectedColumn
          availableColumn
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
      }

      FormBottomActionBar {
        Text(L10n.tr("标签最多 30 个字符，不能包含逗号；已选标签支持拖拽调整顺序。"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Button(L10n.tr("取消")) { dismiss() }
          .buttonStyle(.secondary(.regular))
          .keyboardShortcut(.cancelAction)
        Button {
          applySelection()
        } label: {
          Label(L10n.tr("应用 %lld 个标签", selectedTags.count), systemImage: "checkmark")
        }
        .buttonStyle(.primary(.regular))
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("应用标签")
      }
    }
    .frame(minWidth: 620, idealWidth: 680, minHeight: 440, idealHeight: 500)
    .background(SubStorePalette.desk)
    .tint(SubStorePalette.control)
    .task {
      if showOtherModules, let tabStores {
        await tabStores.ensureLoadedForTagManagement(includeShares: includeShares)
      }
    }
    .onChange(of: syncBus?.tagMutationRevision ?? 0) { _, _ in
      guard let event = syncBus?.lastTagMutationEvent else { return }
      if let currentModule, !event.modules.contains(currentModule) {
        return
      }
      selectedTags = ResourceTags.transform(selectedTags, mutation: event.mutation)
    }
    .sheet(isPresented: $showsTagManager) {
      if let appState, let preferences, let notifications, let tabStores, let syncBus {
        TagManagerSheet()
          .environment(appState)
          .environment(preferences)
          .environment(notifications)
          .environment(tabStores)
          .environment(syncBus)
      }
    }
  }

  private var headerBar: some View {
    HStack(spacing: 10) {
      SubStoreTile(systemImage: "tag", tone: .blue, size: .small)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: title)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
        Text(
          L10n.tr("已选 %lld 个 · 可选 %lld 个", selectedTags.count, totalAvailableCount)
        )
        .font(SubStoreTypography.facts)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
      }
      Spacer()
      if canOpenTagManager {
        Button {
          showsTagManager = true
        } label: {
          Label(L10n.tr("管理"), systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.secondary(.small))
        .accessibilityIdentifier("标签选择器管理入口")
      }
      if !selectedTags.isEmpty {
        Button(L10n.tr("清空已选")) {
          withAnimation(.snappy(duration: 0.2)) {
            selectedTags.removeAll()
          }
        }
        .buttonStyle(.quiet(.small))
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  private var selectedColumn: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(L10n.tr("已选择（支持拖拽排序）"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Text(verbatim: "\(selectedTags.count)")
          .font(SubStoreTypography.tag)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.faint)
      }

      if selectedTags.isEmpty {
        VStack(spacing: 6) {
          Spacer()
          Image(systemName: "tag.slash")
            .font(.title3)
            .foregroundStyle(SubStorePalette.faint)
          Text(L10n.tr("尚未选择标签"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
          Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .subStoreCard(padding: 12)
      } else {
        List {
          ForEach(Array(selectedTags.enumerated()), id: \.element) { index, tag in
            HStack(spacing: 8) {
              Image(systemName: "line.3.horizontal")
                .font(SubStoreTypography.icon(11))
                .foregroundStyle(SubStorePalette.faint)
              Text(verbatim: tag)
                .font(SubStoreTypography.body)
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)
              Spacer(minLength: 4)
              if selectedTags.count > 1 {
                Button {
                  moveSelected(at: index, offset: -1)
                } label: {
                  Image(systemName: "arrow.up")
                    .font(SubStoreTypography.icon(11, .semibold))
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)

                Button {
                  moveSelected(at: index, offset: 1)
                } label: {
                  Image(systemName: "arrow.down")
                    .font(SubStoreTypography.icon(11, .semibold))
                }
                .buttonStyle(.plain)
                .disabled(index == selectedTags.count - 1)
                .foregroundStyle(
                  index == selectedTags.count - 1 ? SubStorePalette.disabled : SubStorePalette.ink3
                )
              }
              Button {
                selectedTags.removeAll { $0 == tag }
              } label: {
                Image(systemName: "xmark.circle.fill")
                  .font(SubStoreTypography.icon(14))
                  .foregroundStyle(SubStorePalette.ink3)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(L10n.tr("移除 %@", tag))
            }
            .padding(.vertical, 3)
          }
          .onMove { offsets, destination in
            selectedTags.move(fromOffsets: offsets, toOffset: destination)
          }
        }
        .listStyle(.inset)
        .clipShape(RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous)
            .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var availableColumn: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(L10n.tr("可用标签（点击添加）"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Text(verbatim: "\(totalAvailableCount)")
          .font(SubStoreTypography.tag)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.faint)
      }

      if filteredCurrentTags.isEmpty && filteredOtherModuleTags.isEmpty {
        VStack(spacing: 6) {
          Spacer()
          Image(systemName: "sparkles")
            .font(.title3)
            .foregroundStyle(SubStorePalette.faint)
          Text(searchText.isEmpty ? L10n.tr("没有其他可用标签") : L10n.tr("没有匹配的标签"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
          Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .subStoreCard(padding: 12)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            if !filteredCurrentTags.isEmpty {
              SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 8) {
                ForEach(filteredCurrentTags, id: \.self) { tag in
                  SubStoreFilterChip(
                    verbatim: tag,
                    systemImage: "plus",
                    selected: false
                  ) {
                    withAnimation(.snappy(duration: 0.18)) {
                      selectedTags.append(tag)
                    }
                  }
                  .accessibilityIdentifier("添加标签-\(tag)")
                }
              }
            }

            if showOtherModules && !filteredOtherModuleTags.isEmpty {
              VStack(alignment: .leading, spacing: 8) {
                if !filteredCurrentTags.isEmpty {
                  Divider()
                    .overlay(SubStorePalette.lineSubtle)
                }

                HStack(spacing: 6) {
                  Text(L10n.tr("其他模块已有标签"))
                    .font(SubStoreTypography.scaled(11.5, .medium, relativeTo: .caption))
                    .foregroundStyle(SubStorePalette.ink3)
                  Spacer()
                  Text(L10n.tr("点击即可复用"))
                    .font(SubStoreTypography.tag)
                    .foregroundStyle(SubStorePalette.faint)
                }

                SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 8) {
                  ForEach(filteredOtherModuleTags) { option in
                    otherModuleTagChip(option)
                  }
                }
              }
            }
          }
          .padding(12)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .subStoreCard(padding: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func otherModuleTagChip(_ option: CrossModuleTagOption) -> some View {
    let shape = Capsule()
    return Button {
      withAnimation(.snappy(duration: 0.18)) {
        if !selectedTags.contains(option.name) {
          selectedTags.append(option.name)
        }
      }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "plus")
          .font(SubStoreTypography.icon(10, .semibold))
          .foregroundStyle(SubStorePalette.ink3)
        Text(verbatim: option.name)
          .font(SubStoreTypography.scaled(12, .medium, relativeTo: .footnote))
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: option.formattedModules)
          .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
          .foregroundStyle(SubStorePalette.ink3)
          .padding(.horizontal, 5)
          .padding(.vertical, 1)
          .background(SubStorePalette.subtle, in: Capsule())
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(SubStorePalette.card, in: shape)
      .overlay {
        shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("跨模块复用标签-\(option.name)")
  }

  private var filteredCurrentTags: [String] {
    let baseOrder = tabStores?.settings.tagOrder ?? []
    let sourceTags: [String]
    if let crossModuleCollection {
      sourceTags = sortTagsByGlobalOrder(
        ResourceTags.normalizeList(crossModuleCollection.currentTags + suggestions),
        tagOrder: baseOrder
      )
    } else {
      sourceTags = sortTagsByGlobalOrder(
        ResourceTags.normalizeList(suggestions),
        tagOrder: baseOrder
      )
    }
    return
      sourceTags
      .filter { !selectedTags.contains($0) }
      .filter {
        searchText.isEmpty || $0.localizedCaseInsensitiveContains(searchText)
      }
  }

  private var filteredOtherModuleTags: [CrossModuleTagOption] {
    guard showOtherModules else { return [] }
    let source = crossModuleCollection?.otherTags ?? explicitOtherModuleTags
    let currentSet = Set(filteredCurrentTags)
    return
      source
      .filter { !selectedTags.contains($0.name) && !currentSet.contains($0.name) }
      .filter {
        searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText)
      }
  }

  private var totalAvailableCount: Int {
    filteredCurrentTags.count + filteredOtherModuleTags.count
  }

  private var normalizedNewTag: String? {
    let value = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      !value.isEmpty,
      value.count <= ResourceTags.maxTagLength,
      !value.contains(","),
      !selectedTags.contains(value)
    else {
      return nil
    }
    return value
  }

  private func moveSelected(at index: Int, offset: Int) {
    let target = index + offset
    guard selectedTags.indices.contains(index), selectedTags.indices.contains(target) else {
      return
    }
    selectedTags.swapAt(index, target)
  }

  private func addNewTag() {
    guard let value = normalizedNewTag else { return }
    withAnimation(.snappy(duration: 0.18)) {
      selectedTags.append(value)
      newTag = ""
    }
  }

  private func applySelection() {
    tagsText = ResourceTags.format(selectedTags)
    dismiss()
  }
}
