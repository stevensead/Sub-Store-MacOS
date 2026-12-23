import SwiftUI

/// 主窗口壳侧边栏折叠状态与展开触发器上下文，经由 Environment 注入主内容浮卡顶栏。
struct MacShellChromeContext: Sendable {
  var isSidebarCollapsed: Bool = false
  var onToggleSidebar: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
  @Entry var macShellChrome = MacShellChromeContext()
}

/// 主浮卡内嵌页面顶栏：
/// - 替代系统割裂 toolbar，与边缘浮卡内容区融为一体；
/// - 侧边栏折叠隐藏时，左侧自动留出交通灯安全距并展示展开侧边栏按钮；
/// - 空白区域绑定 `MacWindowDragRegion`，支持顺滑拖拽窗口与双击缩放；
/// - 右侧支持内嵌紧凑搜索框与轻盈图标/文字操作按钮组，下方以 `0.5pt lineSubtle` 发丝线分隔。
struct MacPageHeaderBar<Actions: View>: View {
  let title: String
  let subtitle: String
  var searchText: Binding<String>?
  var searchPrompt: String = L10n.tr("搜索")
  @ViewBuilder var actions: Actions

  @Environment(\.macShellChrome) private var shellChrome

  init(
    _ title: String,
    subtitle: String,
    searchText: Binding<String>? = nil,
    searchPrompt: String = L10n.tr("搜索"),
    @ViewBuilder actions: () -> Actions
  ) {
    self.title = title
    self.subtitle = subtitle
    self.searchText = searchText
    self.searchPrompt = searchPrompt
    self.actions = actions()
  }

  var body: some View {
    ZStack {
      MacWindowDragRegion()
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      HStack(spacing: 10) {
        if shellChrome.isSidebarCollapsed {
          Color.clear
            .frame(width: SubStoreMetrics.Shell.trafficLightLeadingClearance, height: 1)

          MacChromeIconButton(
            systemImage: "sidebar.left",
            help: L10n.tr("展开侧边栏 (⌥⌘S)"),
            accessibilityLabel: L10n.tr("展开侧边栏")
          ) {
            shellChrome.onToggleSidebar()
          }
          .accessibilityIdentifier("展开侧边栏按钮")
        }

        VStack(alignment: .leading, spacing: 1) {
          Text(title)
            .font(SubStoreTypography.scaled(15, .semibold, relativeTo: .headline))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          if !subtitle.isEmpty {
            Text(verbatim: subtitle)
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .foregroundStyle(SubStorePalette.ink3)
              .monospacedDigit()
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        .layoutPriority(1)

        Spacer(minLength: 10)

        if let searchText {
          MacHeaderSearchField(text: searchText, prompt: searchPrompt)
        }

        HStack(spacing: 6) {
          actions
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 9)
    }
    .frame(height: SubStoreMetrics.Shell.pageHeaderHeight)
    .background(SubStorePalette.app)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.lineSubtle)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }
}

extension MacPageHeaderBar where Actions == EmptyView {
  init(
    _ title: String,
    subtitle: String,
    searchText: Binding<String>? = nil,
    searchPrompt: String = L10n.tr("搜索")
  ) {
    self.init(
      title,
      subtitle: subtitle,
      searchText: searchText,
      searchPrompt: searchPrompt
    ) {
      EmptyView()
    }
  }
}

/// 顶栏内嵌紧凑搜索框（28pt 高、8pt 圆角、发丝描边、一键清空）。
struct MacHeaderSearchField: View {
  @Binding var text: String
  let prompt: String

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @FocusState private var isFocused: Bool

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  var body: some View {
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.searchField,
      style: .continuous
    )

    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass")
        .font(SubStoreTypography.icon(12, .medium))
        .foregroundStyle(isFocused ? SubStorePalette.ink2 : SubStorePalette.faint)

      TextField(prompt, text: $text)
        .textFieldStyle(.plain)
        .font(SubStoreTypography.scaled(12.5, .regular, relativeTo: .subheadline))
        .foregroundStyle(SubStorePalette.ink)
        .focused($isFocused)

      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(SubStoreTypography.icon(12, .medium))
            .foregroundStyle(SubStorePalette.faint)
        }
        .buttonStyle(.plain)
        .help(L10n.tr("清除搜索"))
      }
    }
    .padding(.horizontal, 9)
    .frame(minWidth: 140, idealWidth: 196, maxWidth: 220)
    .frame(height: 28)
    .background {
      if isPureLiquidGlass {
        Color.clear.subStoreThemedSurface(
          in: shape,
          solidFill: SubStorePalette.solidCard,
          isMainSheet: false,
          allowsNativeGlass: true
        )
      } else {
        shape.fill(SubStorePalette.subtle)
      }
    }
    .overlay {
      if isFocused || !isPureLiquidGlass {
        shape.strokeBorder(
          isFocused ? SubStorePalette.control.opacity(0.60) : SubStorePalette.lineSubtle,
          lineWidth: isFocused ? 1 : SubStoreMetrics.Size.hairline
        )
      }
    }
  }
}

/// 轻量顶栏 / 侧栏图标按钮（28×28pt，8pt 圆角，悬停柔和淡灰，零视觉噪音）。
struct MacChromeIconButton: View {
  let systemImage: String
  var help: String = ""
  var accessibilityLabel: String?
  var isActive: Bool = false
  var isLoading: Bool = false
  var tint: Color = SubStorePalette.iconInk
  let action: () -> Void

  @State private var isHovered = false
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Button(action: action) {
      Group {
        if isLoading {
          ProgressView()
            .controlSize(.small)
            .scaleEffect(0.75)
        } else {
          Image(systemName: systemImage)
            .font(SubStoreTypography.icon(13.5, .medium))
            .foregroundStyle(
              !isEnabled
                ? SubStorePalette.disabled
                : (isActive ? SubStorePalette.control : (isHovered ? SubStorePalette.ink : tint))
            )
        }
      }
      .frame(width: 28, height: 28)
      .background {
        if isActive {
          shape.fill(SubStorePalette.controlTint)
        } else if isHovered && isEnabled {
          shape.fill(SubStorePalette.hover)
        }
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
    .help(help)
    .accessibilityLabel(Text(verbatim: accessibilityLabel ?? help))
  }
}

/// 顶栏轻盈图标菜单触发按钮（与 `MacChromeIconButton` 外观一致）。
struct MacChromeIconMenu<MenuContent: View>: View {
  let systemImage: String
  var help: String = ""
  var accessibilityLabel: String?
  var prominent: Bool = false
  @ViewBuilder var menuContent: () -> MenuContent

  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Menu {
      menuContent()
    } label: {
      Image(systemName: systemImage)
        .font(SubStoreTypography.icon(13.5, prominent ? .semibold : .medium))
        .foregroundStyle(
          prominent
            ? SubStorePalette.primaryInk
            : (isHovered ? SubStorePalette.ink : SubStorePalette.iconInk)
        )
        .frame(width: 28, height: 28)
        .background {
          if prominent {
            shape.fill(SubStorePalette.primaryBg)
          } else if isHovered {
            shape.fill(SubStorePalette.hover)
          }
        }
        .overlay {
          if prominent {
            shape.strokeBorder(
              SubStorePalette.primaryBorder, lineWidth: SubStoreMetrics.Size.hairline)
          }
        }
        .contentShape(shape)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .onHover { hovering in
      isHovered = hovering
    }
    .help(help)
    .accessibilityLabel(Text(verbatim: accessibilityLabel ?? help))
  }
}

// MARK: - 统一线性图标 + 文字顶栏操作按钮

/// 桌面端主页面顶栏统一「纯线性图标 + 中文文字」操作按钮：
/// - 固定高 `28pt`、圆角 `8pt .continuous`、纯线性 `12.5pt .medium` SF Symbol + 清晰中文标签（`.fixedSize()` 永不截断）；
/// - `.secondary`：白底 `card` + `0.5pt line` 描边，激活切换态用 `primaryBg` + `primaryInk`；
/// - `.primary`：轻盈淡蓝 `primaryBg` + `primaryInk`。
struct MacHeaderActionButton: View {
  enum Style: Sendable {
    case secondary
    case primary
  }

  let title: String
  let systemImage: String
  var style: Style = .secondary
  var isActive: Bool = false
  var isLoading: Bool = false
  var help: String = ""
  var accessibilityIdentifierValue: String?
  let action: () -> Void

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var isHovered = false

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  private var usesPrimaryTint: Bool {
    style == .primary || isActive
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Button(action: action) {
      HStack(spacing: 5) {
        if isLoading {
          ProgressView()
            .controlSize(.mini)
            .frame(width: 12, height: 12)
        } else {
          Image(systemName: systemImage)
            .font(SubStoreTypography.icon(12.5, .medium))
            .foregroundStyle(iconColor)
        }

        Text(verbatim: title)
          .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .caption))
          .foregroundStyle(labelColor)
          .lineLimit(1)
      }
      .padding(.horizontal, 9)
      .frame(height: 28)
      .background {
        if usesPrimaryTint {
          shape.fill(SubStorePalette.primaryBg)
        } else if isPureLiquidGlass {
          Color.clear.subStoreThemedSurface(
            in: shape,
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true,
            interactive: true
          )
        } else {
          ZStack {
            shape.fill(SubStorePalette.card)
            if isHovered && isEnabled {
              shape.fill(SubStorePalette.hover)
            }
          }
        }
      }
      .overlay {
        if usesPrimaryTint {
          shape.strokeBorder(
            style == .primary
              ? SubStorePalette.primaryBorder : SubStorePalette.control.opacity(0.32),
            lineWidth: SubStoreMetrics.Size.hairline
          )
        } else if !isPureLiquidGlass {
          shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
        }
      }
      .contentShape(shape)
      .opacity(isEnabled ? 1 : 0.45)
    }
    .buttonStyle(.plain)
    .fixedSize()
    .onHover { hovering in
      isHovered = hovering
    }
    .help(help.isEmpty ? title : help)
    .accessibilityLabel(Text(verbatim: title))
    .accessibilityIdentifier(accessibilityIdentifierValue ?? "")
  }

  private var iconColor: Color {
    if !isEnabled { return SubStorePalette.disabled }
    if usesPrimaryTint { return SubStorePalette.primaryInk }
    return isHovered ? SubStorePalette.ink : SubStorePalette.iconInk
  }

  private var labelColor: Color {
    if !isEnabled { return SubStorePalette.disabled }
    if usesPrimaryTint { return SubStorePalette.primaryInk }
    return SubStorePalette.ink
  }
}

/// 桌面端主页面顶栏统一「纯线性图标 + 中文文字」下拉菜单按钮（与 `MacHeaderActionButton` 外观严格一致）。
struct MacHeaderActionMenu<MenuContent: View>: View {
  let title: String
  let systemImage: String
  var style: MacHeaderActionButton.Style = .primary
  var help: String = ""
  var accessibilityIdentifierValue: String?
  @ViewBuilder var menuContent: () -> MenuContent

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var isHovered = false

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)

    Menu {
      menuContent()
    } label: {
      HStack(spacing: 5) {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(12.5, .medium))
          .foregroundStyle(
            style == .primary
              ? SubStorePalette.primaryInk
              : (isHovered ? SubStorePalette.ink : SubStorePalette.iconInk)
          )

        Text(verbatim: title)
          .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .caption))
          .foregroundStyle(style == .primary ? SubStorePalette.primaryInk : SubStorePalette.ink)
          .lineLimit(1)

        Image(systemName: "chevron.down")
          .font(SubStoreTypography.icon(9.5, .medium))
          .foregroundStyle(
            style == .primary ? SubStorePalette.primaryInk.opacity(0.75) : SubStorePalette.faint
          )
      }
      .padding(.horizontal, 9)
      .frame(height: 28)
      .background {
        if style == .primary {
          shape.fill(SubStorePalette.primaryBg)
        } else if isPureLiquidGlass {
          Color.clear.subStoreThemedSurface(
            in: shape,
            solidFill: SubStorePalette.solidCard,
            isMainSheet: false,
            allowsNativeGlass: true,
            interactive: true
          )
        } else {
          ZStack {
            shape.fill(SubStorePalette.card)
            if isHovered && isEnabled {
              shape.fill(SubStorePalette.hover)
            }
          }
        }
      }
      .overlay {
        if style == .primary {
          shape.strokeBorder(
            SubStorePalette.primaryBorder,
            lineWidth: SubStoreMetrics.Size.hairline
          )
        } else if !isPureLiquidGlass {
          shape.strokeBorder(
            SubStorePalette.line,
            lineWidth: SubStoreMetrics.Size.hairline
          )
        }
      }
      .contentShape(shape)
      .opacity(isEnabled ? 1 : 0.45)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { hovering in
      isHovered = hovering
    }
    .help(help.isEmpty ? title : help)
    .accessibilityLabel(Text(verbatim: title))
    .accessibilityIdentifier(accessibilityIdentifierValue ?? "")
  }
}
