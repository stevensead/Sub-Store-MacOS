import SwiftUI

/// macOS 桌面通用资源来源选择器（复用 `ResourceSourceSelection` / `ResourceSourceGroup` 模型）。
struct ResourceSourcePickerSheet: View {
  @Environment(\.dismiss) private var dismiss

  let title: String
  let groups: [ResourceSourceGroup]
  let onApply: (ResourceSourceSelection) -> Void

  @State private var selectedGroupID: String
  @State private var selectedItemID: String
  @State private var searchText = ""

  init(
    title: String = L10n.tr("选择来源"),
    groups: [ResourceSourceGroup],
    selection: ResourceSourceSelection,
    onApply: @escaping (ResourceSourceSelection) -> Void
  ) {
    self.title = title
    self.groups = groups
    self.onApply = onApply
    _selectedGroupID = State(
      initialValue: groups.contains { $0.id == selection.groupID }
        ? selection.groupID
        : groups.first?.id ?? ""
    )
    _selectedItemID = State(
      initialValue: groups.contains(selection) ? selection.itemID : ""
    )
  }

  private var selectedGroup: ResourceSourceGroup? {
    groups.first { $0.id == selectedGroupID }
  }

  private var selection: ResourceSourceSelection {
    ResourceSourceSelection(groupID: selectedGroupID, itemID: selectedItemID)
  }

  private var filteredItems: [ResourceSourceItem] {
    let items = selectedGroup?.items ?? []
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return items }
    return items.filter {
      $0.title.localizedCaseInsensitiveContains(query)
        || $0.id.localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        SubStoreTile(
          systemImage: selectedGroup?.systemImage ?? "tray.full",
          tone: .blue,
          size: .small
        )
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("按来源分组快速检索并应用关联资源"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(SubStorePalette.card)

      Divider()
        .overlay(SubStorePalette.line)

      if groups.isEmpty {
        VStack {
          Spacer()
          EmptyStateCard(
            systemImage: "tray",
            title: L10n.tr("没有可用来源"),
            message: L10n.tr("请先创建订阅、组合订阅或文件。")
          )
          .frame(maxWidth: 380)
          Spacer()
        }
        .padding(24)
      } else {
        VStack(alignment: .leading, spacing: 12) {
          if groups.count > 1 {
            ScrollView(.horizontal) {
              HStack(spacing: 8) {
                ForEach(groups) { group in
                  SubStoreFilterChip(
                    verbatim: group.title,
                    systemImage: group.systemImage,
                    selected: selectedGroupID == group.id,
                    desk: true
                  ) {
                    guard selectedGroupID != group.id else { return }
                    selectedGroupID = group.id
                    selectedItemID = ""
                  }
                  .accessibilityIdentifier("来源选择类型-\(group.id)")
                }
              }
            }
            .scrollIndicators(.hidden)
          }

          SubStoreSearchField(L10n.tr("搜索来源名称"), text: $searchText, desk: true)

          if filteredItems.isEmpty {
            VStack {
              Spacer()
              EmptyStateCard(
                systemImage: selectedGroup?.systemImage ?? "tray",
                title: searchText.isEmpty ? L10n.tr("该类型暂无来源") : L10n.tr("没有匹配的来源"),
                message: searchText.isEmpty
                  ? L10n.tr("请先创建对应资源，或切换其他来源类型。")
                  : L10n.tr("尝试更改搜索词或清空筛选。")
              )
              .frame(maxWidth: 380)
              Spacer()
            }
          } else {
            ScrollView {
              VStack(spacing: 0) {
                ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                  let isFirst = index == 0
                  let isLast = index == filteredItems.count - 1
                  let isSelected = selectedItemID == item.id
                  Button {
                    selectedItemID = item.id
                  } label: {
                    HStack(spacing: 10) {
                      Image(
                        systemName: item.isAvailable
                          ? (isSelected ? "checkmark.circle.fill" : "circle")
                          : "exclamationmark.triangle"
                      )
                      .font(SubStoreTypography.icon(16, .medium))
                      .foregroundStyle(
                        item.isAvailable
                          ? (isSelected ? SubStorePalette.control : SubStorePalette.faint)
                          : SubStorePalette.warning
                      )
                      VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: item.title)
                          .font(SubStoreTypography.body.weight(isSelected ? .medium : .regular))
                          .foregroundStyle(
                            item.isAvailable ? SubStorePalette.ink : SubStorePalette.ink3)
                        if item.id != item.title {
                          Text(verbatim: item.id)
                            .font(SubStoreTypography.tag)
                            .foregroundStyle(SubStorePalette.ink3)
                        }
                      }
                      Spacer()
                      if !item.isAvailable {
                        StatusPill(L10n.tr("已失效"), tone: .warn)
                      }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                  }
                  .buttonStyle(.plain)
                  .disabled(!item.isAvailable)
                  .background(
                    FormCardSlice(
                      first: isFirst,
                      last: isLast,
                      fill: isSelected ? SubStorePalette.controlTint.opacity(0.6) : nil
                    )
                  )
                  .overlay(alignment: .bottom) {
                    if !isLast {
                      Rectangle()
                        .fill(SubStorePalette.line)
                        .frame(height: SubStoreMetrics.Size.hairline)
                        .padding(.leading, 40)
                    }
                  }
                  .accessibilityIdentifier("来源选择项目-\(item.id)")
                }
              }
            }
          }
        }
        .padding(18)
      }

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) { dismiss() }
          .buttonStyle(.secondary(.regular))
          .keyboardShortcut(.cancelAction)
        Button(L10n.tr("应用")) {
          onApply(selection)
          dismiss()
        }
        .buttonStyle(.primary(.regular))
        .disabled(!groups.contains(selection))
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("应用来源选择")
      }
    }
    .frame(minWidth: 500, idealWidth: 540, minHeight: 420, idealHeight: 480)
    .background(SubStorePalette.desk)
    .tint(SubStorePalette.control)
  }
}
