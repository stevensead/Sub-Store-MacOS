import SwiftUI

/// macOS 侧边栏常驻「图标库」桌面工作台（`Cmd+8`）：
/// - 内置 18 套社区图标集源，支持切换图标集、加载自定义 JSON 图标源、恢复默认仓库；
/// - 自适应网格浏览与实时关键词搜索，单击图标一键复制图标 URL，右键支持复制名称/URL；
/// - 接通 `Cmd+8` 与 `Cmd+R` 刷新。
struct IconLibraryWorkspaceView: View {
  @Environment(AppState.self) private var appState
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications

  @State private var store = IconLibraryStore()
  @State private var showsCustomCollectionBar = false

  private var isSectionActive: Bool {
    coordinator.isActive(section: .iconLibrary)
  }

  private var subtitleText: String {
    let collectionName = store.collection?.name ?? currentOptionName
    let count = store.filteredIcons.count
    if let total = store.collection?.icons.count, total > 0 {
      return "\(collectionName) · 显示 \(count) / 共 \(total) 个图标"
    }
    return "\(collectionName) · 共 \(store.options.count) 套图标集"
  }

  private var currentOptionName: String {
    store.options.first(where: { $0.url == store.selectedCollectionURL })?.name ?? "在线图标仓库"
  }

  var body: some View {
    @Bindable var bindableStore = store

    VStack(spacing: 0) {
      MacPageHeaderBar(
        "图标库",
        subtitle: subtitleText,
        searchText: $bindableStore.searchText,
        searchPrompt: "搜索图标名称"
      ) {
        MacChromeIconButton(
          systemImage: "link.badge.plus",
          help: "添加或切换自定义图标集 JSON URL",
          accessibilityLabel: "自定义图标集",
          isActive: showsCustomCollectionBar
        ) {
          withAnimation(.snappy(duration: 0.2)) {
            showsCustomCollectionBar.toggle()
          }
        }

        MacChromeIconButton(
          systemImage: "arrow.clockwise",
          help: "重新加载当前图标集（⌘R）",
          accessibilityLabel: "刷新",
          isLoading: store.loadState == .loading
        ) {
          Task { await store.selectCollection(store.selectedCollectionURL) }
        }

        MacChromeIconMenu(
          systemImage: "ellipsis.circle",
          help: "更多图标库操作",
          accessibilityLabel: "更多"
        ) {
          Button("复制当前图标集 URL", systemImage: "doc.on.doc") {
            ClipboardService.copy(store.selectedCollectionURL)
            notifications.show(
              title: "已复制当前图标集 URL",
              kind: .success,
              channel: "iconlibrary.copy"
            )
          }
          Divider()
          Button("恢复默认图标仓库列表", systemImage: "arrow.counterclockwise") {
            Task {
              await store.resetCollections()
              notifications.show(
                title: "已恢复默认图标仓库列表",
                kind: .success,
                channel: "iconlibrary.reset"
              )
            }
          }
        }
      }

      IconLibraryCollectionBar(
        store: store,
        showsCustomCollectionBar: $showsCustomCollectionBar
      )

      Rectangle()
        .fill(SubStorePalette.lineSubtle)
        .frame(height: SubStoreMetrics.Size.hairline)

      IconLibraryGridContent(store: store, isPickerMode: false) { item in
        ClipboardService.copy(item.url)
        notifications.show(
          title: "已复制「\(item.name)」图标 URL",
          kind: .success,
          channel: "iconlibrary.copy"
        )
      }
    }
    .background(SubStorePalette.app)
    .task(id: "\(appState.connectionContextID.uuidString)-\(isSectionActive)") {
      guard isSectionActive else { return }
      store.configure(
        client: appState.apiClient,
        baseURL: appState.currentProfile?.baseURL
      )
      if store.loadState == .idle {
        await store.loadInitial()
      }
    }
    .onChange(of: coordinator.command) { _, command in
      guard isSectionActive, let command else { return }
      if command.kind == .refresh {
        coordinator.consumeCommand(command.id)
        Task { await store.selectCollection(store.selectedCollectionURL) }
      }
    }
  }
}

/// 图标集选择、代理徽章与自定义 URL 栏（供常驻工作台与选择弹窗复用）。
struct IconLibraryCollectionBar: View {
  @Bindable var store: IconLibraryStore
  @Binding var showsCustomCollectionBar: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        SubStoreTile(systemImage: "photo.stack", tone: .blue, size: .small)

        SubStoreMenuSelect(
          selection: Binding(
            get: { store.selectedCollectionURL },
            set: { newURL in
              guard newURL != store.selectedCollectionURL else { return }
              Task { await store.selectCollection(newURL) }
            }
          ),
          options: store.options.map(\.url),
          placeholder: "选择图标集",
          minWidth: 180,
          maxWidth: 320,
          label: { url in
            store.options.first { $0.url == url }?.name ?? url
          }
        )
        .accessibilityIdentifier("切换图标仓库")

        if store.proxyIsActive {
          StatusPill("Proxy 已启用", tone: .ok)
        }

        if let description = store.collection?.description, !description.isEmpty {
          Text(verbatim: description)
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }

        Spacer(minLength: 4)
      }

      if showsCustomCollectionBar {
        HStack(spacing: 8) {
          TextField("粘贴自定义图标集 JSON URL（https://...）", text: $store.customCollectionURL)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .font(SubStoreTypography.code)
            .onSubmit {
              Task { await store.loadCustomCollection() }
            }
            .accessibilityIdentifier("自定义图标仓库 URL")

          Button {
            Task { await store.loadCustomCollection() }
          } label: {
            Label("加载并保存", systemImage: "arrow.down.circle")
          }
          .buttonStyle(.primary(.small))
          .accessibilityIdentifier("加载自定义图标仓库")
        }
      }
    }
    .padding(.horizontal, SubStoreMetrics.Spacing.flatListHorizontal)
    .padding(.vertical, 10)
    .background(SubStorePalette.card.opacity(0.65))
  }
}

/// 共享图标网格内容视图。
struct IconLibraryGridContent: View {
  let store: IconLibraryStore
  let isPickerMode: Bool
  let onSelect: (IconLibraryItem) -> Void

  var body: some View {
    ZStack {
      switch store.loadState {
      case .idle, .loading:
        MacIconGridSkeleton(itemCount: 18, accessibilityLabelText: "正在加载图标仓库")
          .transition(.opacity)

      case .failed(let message):
        ScrollView {
          EmptyStateCard(
            systemImage: "exclamationmark.triangle",
            title: "图标仓库加载失败",
            message: "\(message)",
            tone: .bad,
            actionTitle: "重试",
            actionSystemImage: "arrow.clockwise"
          ) {
            Task { await store.selectCollection(store.selectedCollectionURL) }
          }
          .frame(maxWidth: 480)
          .padding(32)
          .frame(maxWidth: .infinity)
        }
        .transition(.opacity)

      case .empty:
        ScrollView {
          EmptyStateCard(
            systemImage: "photo.on.rectangle.angled",
            title: "当前仓库暂无图标",
            message: "请切换其他内置图标仓库或输入自定义图标集 JSON URL。",
            tone: .neutral
          )
          .frame(maxWidth: 480)
          .padding(32)
          .frame(maxWidth: .infinity)
        }
        .transition(.opacity)

      case .loaded:
        ScrollView {
          if store.filteredIcons.isEmpty {
            EmptyStateCard(
              systemImage: "magnifyingglass",
              title: "没有匹配的图标",
              message: "请尝试其他关键词或切换其他图标仓库。",
              tone: .neutral,
              actionTitle: "清除搜索",
              actionSystemImage: "xmark.circle"
            ) {
              store.searchText = ""
            }
            .frame(maxWidth: 480)
            .padding(32)
            .frame(maxWidth: .infinity)
          } else {
            LazyVGrid(
              columns: [GridItem(.adaptive(minimum: 94), spacing: 10)],
              spacing: 10
            ) {
              ForEach(store.filteredIcons) { item in
                IconGridTile(
                  item: item,
                  displayURL: item.systemImage == nil
                    ? (store.displayURL(for: item)?.absoluteString ?? item.url)
                    : nil,
                  isPickerMode: isPickerMode,
                  onSelect: { onSelect(item) }
                )
              }
            }
            .padding(SubStoreMetrics.Spacing.flatListHorizontal)
          }
        }
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
  }
}

private struct IconGridTile: View {
  let item: IconLibraryItem
  let displayURL: String?
  let isPickerMode: Bool
  let onSelect: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: onSelect) {
      VStack(spacing: 7) {
        ResourceIconView(
          urlString: displayURL,
          name: item.name,
          isIconColor: true,
          iconFit: .contain,
          fallbackSystemImage: item.systemImage ?? "photo",
          size: 42,
          cornerRadius: 10
        )

        Text(verbatim: item.name)
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.ink2)
          .lineLimit(2)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity)
      }
      .frame(minHeight: 92)
      .padding(8)
      .background(
        isHovered ? SubStorePalette.hover : SubStorePalette.card,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          .strokeBorder(
            isHovered ? SubStorePalette.control.opacity(0.6) : SubStorePalette.lineSubtle,
            lineWidth: isHovered ? 1 : SubStoreMetrics.Size.hairline
          )
      }
    }
    .buttonStyle(.plain)
    .help(isPickerMode ? "点击选用「\(item.name)」图标" : "点击复制「\(item.name)」图标 URL")
    .accessibilityIdentifier("选择图标-\(item.name)")
    .onHover { hovering in
      isHovered = hovering
    }
    .contextMenu {
      Button(
        isPickerMode ? "选用此图标" : "复制图标 URL",
        systemImage: isPickerMode ? "checkmark" : "doc.on.doc"
      ) {
        onSelect()
      }
      if isPickerMode {
        Button("仅复制图标 URL", systemImage: "doc.on.doc") {
          ClipboardService.copy(item.url)
        }
      }
      Button("复制图标名称", systemImage: "textformat") {
        ClipboardService.copy(item.name)
      }
    }
  }
}
