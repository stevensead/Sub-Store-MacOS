import AppKit
import SwiftUI

// MARK: - 1. 主题配色区块（外观模式 + 默认外观通栏 + 2×7 ClashSurf 同源双色网格）

struct MacThemePaletteSettingsCard: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(\.colorScheme) private var colorScheme

  let searchResult: MacSettingsSearchResult

  private let columns = [
    GridItem(.flexible(), spacing: 8),
    GridItem(.flexible(), spacing: 8),
  ]

  var body: some View {
    let appearanceBinding = Binding<AppPreferences.Appearance>(
      get: { preferences.appearance },
      set: { next in
        guard next != preferences.appearance else { return }
        WindowCrossFade.perform {
          preferences.appearance = next
        }
      }
    )

    MacSettingsGroup(
      "主题与配色",
      footnote: "主题配色会联动全局强调色、选中态与丝绸流光色板，切换颜色时保持当前画布背景与卡片材质不变。"
    ) {
      MacSettingsRow(
        id: "appearance.theme",
        title: "外观模式",
        description: "跟随 macOS 系统外观，或固定为浅色 / 深色界面",
        highlighted: searchResult.matchesItem("appearance.theme")
      ) {
        SubStoreMenuSelect(
          selection: appearanceBinding,
          options: AppPreferences.Appearance.allCases,
          minWidth: 150,
          label: \.title
        )
        .accessibilityIdentifier("设置外观选择")
      }

      VStack(alignment: .leading, spacing: 10) {
        // 顶部通栏「默认外观」横卡
        paletteTile(.system)

        // 2×7 精选 14 套彩色双色卡片网格
        LazyVGrid(columns: columns, spacing: 8) {
          ForEach(SubStoreThemePalette.named) { palette in
            paletteTile(palette)
          }
        }
      }
      .padding(14)
      .background {
        if searchResult.matchesItem("appearance.themePalette") {
          SubStorePalette.controlTint
        }
      }
      .accessibilityIdentifier("主题配色选择网格")
    }
  }

  private func paletteTile(_ palette: SubStoreThemePalette) -> some View {
    let isSelected = preferences.themePalette == palette
    let accent = SubStorePalette.controlColor(for: colorScheme, palette: preferences.themePalette)
    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

    return Button {
      guard preferences.themePalette != palette else { return }
      WindowCrossFade.perform {
        preferences.selectThemePalette(palette)
      }
    } label: {
      HStack(spacing: 10) {
        MacPharosDualDots(
          primary: palette.primaryDotColor,
          secondary: palette.secondaryDotColor
        )

        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: palette.title)
            .font(SubStoreTypography.scaled(12.5, .semibold, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          Text(verbatim: palette.subtitle)
            .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption))
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }

        Spacer(minLength: 4)

        if isSelected {
          Image(systemName: "checkmark.circle.fill")
            .font(SubStoreTypography.icon(15, .semibold))
            .foregroundStyle(accent)
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 9)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        if isSelected {
          shape.fill(accent.opacity(colorScheme == .dark ? 0.16 : 0.10))
        } else {
          shape.fill(SubStorePalette.subtle)
        }
      }
      .overlay {
        shape.strokeBorder(
          isSelected ? accent.opacity(0.68) : SubStorePalette.lineSubtle,
          lineWidth: isSelected ? 1.2 : SubStoreMetrics.Size.hairline
        )
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("主题配色-\(palette.rawValue)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// Pharos / ClashSurf 风格交叠双色圆点（左圆为主色、右圆为邻近辅色）。
private struct MacPharosDualDots: View {
  let primary: Color
  let secondary: Color

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let ringColor = colorScheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.14)
    let primaryRing = colorScheme == .dark ? Color.white.opacity(0.42) : Color.white.opacity(0.82)

    ZStack(alignment: .leading) {
      Circle()
        .fill(secondary)
        .frame(width: 21, height: 21)
        .overlay(Circle().strokeBorder(ringColor, lineWidth: 1))
        .offset(x: 13)

      Circle()
        .fill(primary)
        .frame(width: 21, height: 21)
        .overlay(Circle().strokeBorder(primaryRing, lineWidth: 1.25))
    }
    .frame(width: 34, height: 21, alignment: .leading)
    .accessibilityHidden(true)
  }
}

// MARK: - 2. 卡片材质（4 档）与流光渐变背景区块

struct MacBackdropAndMaterialSettingsCard: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  let searchResult: MacSettingsSearchResult

  var body: some View {
    @Bindable var bindablePreferences = preferences
    let accent = SubStorePalette.controlColor(for: colorScheme, palette: preferences.themePalette)
    let isDefaultSpeed = abs(preferences.flowSpeed - SubStoreThemeRuntime.defaultFlowSpeed) < 0.01

    MacSettingsGroup(
      "流光背景与卡片材质",
      footnote:
        "缓流渐变由 macOS 15+ 原生 GPU 4×4 MeshGradient 60fps 渲染，"
        + "窗口失焦、低电量或开启“减弱动态效果”时自动暂停；开启“降低透明度”时自动回退纯色。"
    ) {
      // 上半区：四档卡片材质
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text("卡片材质")
            .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink2)
          Spacer(minLength: 8)
          Text(reduceTransparency ? "系统已开启降低透明度，自动退回纯色" : "开启渐变画布时立即呈现对应表面质感")
            .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
            .foregroundStyle(SubStorePalette.ink3)
        }

        HStack(spacing: 8) {
          ForEach(SubStoreCardMaterial.allCases) { material in
            materialTile(material, accent: accent)
          }
        }
      }
      .padding(14)
      .background {
        if searchResult.matchesItem("appearance.cardMaterial") {
          SubStorePalette.controlTint
        }
      }

      // 下半区：三档画布背景 + 动态流速滑条
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("画布背景")
            .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink2)
          Spacer(minLength: 8)
          Text("丝绸双色曲面随当前主题配色实时联动")
            .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
            .foregroundStyle(SubStorePalette.ink3)
        }

        HStack(spacing: 8) {
          ForEach(SubStoreBackdropMode.allCases) { mode in
            backdropModeTile(mode, accent: accent)
          }
        }

        if preferences.backdropMode == .flowing {
          VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
              VStack(alignment: .leading, spacing: 2) {
                Text("流动速度")
                  .font(SubStoreTypography.scaled(12, .medium, relativeTo: .footnote))
                  .foregroundStyle(SubStorePalette.ink)
                Text("在 0.5×–2.0× 克制范围内微调曲面流转快慢")
                  .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
                  .foregroundStyle(SubStorePalette.ink3)
              }

              Spacer(minLength: 8)

              Button {
                preferences.flowSpeed = SubStoreThemeRuntime.defaultFlowSpeed
              } label: {
                Text(verbatim: String(format: "%.1f×", preferences.flowSpeed))
                  .font(SubStoreTypography.scaled(11, .semibold, relativeTo: .caption))
                  .monospacedDigit()
                  .foregroundStyle(isDefaultSpeed ? SubStorePalette.ink2 : accent)
                  .padding(.horizontal, 8)
                  .padding(.vertical, 3)
                  .background(
                    Capsule().fill(
                      isDefaultSpeed ? SubStorePalette.subtle : accent.opacity(0.14)
                    )
                  )
              }
              .buttonStyle(.plain)
              .disabled(isDefaultSpeed)
              .help("点击恢复默认速度 1.0×")
            }

            HStack(spacing: 8) {
              Text("慢")
                .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
                .foregroundStyle(SubStorePalette.ink3)

              Slider(
                value: $bindablePreferences.flowSpeed,
                in: SubStoreThemeRuntime.flowSpeedRange,
                step: 0.1
              )
              .controlSize(.small)
              .tint(accent)
              .accessibilityLabel("流光流动速度")

              Text("快")
                .font(SubStoreTypography.scaled(10.5, .regular, relativeTo: .caption2))
                .foregroundStyle(SubStorePalette.ink3)
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 10)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
          )
        }
      }
      .padding(14)
      .background {
        if searchResult.matchesItem("appearance.backdropMode") {
          SubStorePalette.controlTint
        }
      }
    }
  }

  private func materialTile(_ material: SubStoreCardMaterial, accent: Color) -> some View {
    let isSelected = preferences.cardMaterial == material
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    return Button {
      guard preferences.cardMaterial != material else { return }
      preferences.cardMaterial = material
    } label: {
      HStack(spacing: 8) {
        materialSample(material, accent: accent)

        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: material.title)
            .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)

          Text(verbatim: material.subtitle)
            .font(SubStoreTypography.scaled(10, .regular, relativeTo: .caption2))
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
        }

        Spacer(minLength: 0)
      }
      .padding(.horizontal, 9)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        shape.fill(
          isSelected
            ? accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
            : SubStorePalette.subtle
        )
      }
      .overlay {
        shape.strokeBorder(
          isSelected ? accent.opacity(0.68) : SubStorePalette.lineSubtle,
          lineWidth: isSelected ? 1.2 : SubStoreMetrics.Size.hairline
        )
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("卡片材质-\(material.rawValue)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func materialSample(_ material: SubStoreCardMaterial, accent: Color) -> some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    let isDark = colorScheme == .dark

    return ZStack {
      switch material {
      case .solid:
        shape
          .fill(isDark ? Color(hex: 0x2C2E33) : Color.white)
          .overlay(shape.strokeBorder(SubStorePalette.line, lineWidth: 0.8))
      case .gradient:
        shape
          .fill(
            LinearGradient(
              colors: [isDark ? Color(hex: 0x31343D) : Color.white, accent.opacity(0.28)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
          .overlay(shape.strokeBorder(accent.opacity(0.38), lineWidth: 0.8))
      case .acrylic:
        shape
          .fill((isDark ? Color(hex: 0x3A3D45) : Color(hex: 0xE5E7EB)).opacity(0.72))
          .overlay(shape.strokeBorder(SubStorePalette.line, lineWidth: 0.8))
      case .liquidGlass:
        shape
          .fill(
            LinearGradient(
              colors: [Color.white.opacity(isDark ? 0.25 : 0.92), accent.opacity(0.26)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
          .overlay(
            shape.strokeBorder(Color.white.opacity(isDark ? 0.42 : 0.95), lineWidth: 1)
          )
          .shadow(color: accent.opacity(0.22), radius: 3, y: 1)
      }
    }
    .frame(width: 26, height: 22)
    .accessibilityHidden(true)
  }

  private func backdropModeTile(_ mode: SubStoreBackdropMode, accent: Color) -> some View {
    let isSelected = preferences.backdropMode == mode
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    return Button {
      guard preferences.backdropMode != mode else { return }
      WindowCrossFade.perform {
        preferences.backdropMode = mode
      }
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        backdropThumbnail(mode)
          .frame(height: 46)

        HStack(spacing: 4) {
          Text(verbatim: mode.title)
            .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Spacer(minLength: 0)
          if isSelected {
            Image(systemName: "checkmark.circle.fill")
              .font(SubStoreTypography.icon(12, .semibold))
              .foregroundStyle(accent)
          }
        }

        Text(verbatim: mode.subtitle)
          .font(SubStoreTypography.scaled(10, .regular, relativeTo: .caption2))
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }
      .padding(8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        shape.fill(
          isSelected
            ? accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
            : SubStorePalette.subtle
        )
      }
      .overlay {
        shape.strokeBorder(
          isSelected ? accent.opacity(0.68) : SubStorePalette.lineSubtle,
          lineWidth: isSelected ? 1.2 : SubStoreMetrics.Size.hairline
        )
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("画布背景-\(mode.rawValue)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func backdropThumbnail(_ mode: SubStoreBackdropMode) -> some View {
    let thumbShape = RoundedRectangle(cornerRadius: 6, style: .continuous)

    return ZStack {
      switch mode {
      case .standard:
        SubStorePalette.solidDesk
      case .immersive, .flowing:
        SubStoreMeshBackdrop(
          palette: preferences.themePalette,
          flowing: false,
          fixedTime: mode == .flowing ? 7.0 : 2.2
        )
        .overlay(alignment: .bottomTrailing) {
          if mode.isAnimated {
            Image(systemName: "wind")
              .font(SubStoreTypography.icon(9.5, .semibold))
              .foregroundStyle(Color.white.opacity(0.92))
              .padding(.horizontal, 5)
              .padding(.vertical, 2.5)
              .background(Capsule().fill(Color.black.opacity(0.28)))
              .padding(4)
          }
        }
      }
    }
    .clipShape(thumbShape)
    .overlay {
      thumbShape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
    }
    .allowsHitTesting(false)
  }
}

// MARK: - 3. 应用图标切换区块（3D Coverflow 封面流 + 12 款快速宫格 + 联动开关，合并在外观页内）

struct MacAppIconSettingsSection: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let searchResult: MacSettingsSearchResult

  private let icons = SubStoreAppIcon.allCases
  @State private var focusIndex = 0
  @State private var didInitialize = false

  private var focusedIcon: SubStoreAppIcon {
    icons.indices.contains(focusIndex) ? icons[focusIndex] : .original
  }

  private var accentColor: Color {
    SubStorePalette.controlColor(for: colorScheme, palette: preferences.themePalette)
  }

  private var onAccentInk: Color {
    SubStorePalette.onControlInk(for: colorScheme, palette: preferences.themePalette)
  }

  var body: some View {
    @Bindable var bindablePreferences = preferences

    MacSettingsGroup(
      "应用图标",
      footnote:
        "图标会立即应用在程序坞与 ⌘Tab 切换器里。退出应用后程序坞固定项与 Finder "
        + "仍显示应用包内默认图标，Sub-Store 不会修改应用包以保持代码签名完整。"
    ) {
      // 3D Coverflow 封面流主舞台 + 详情 + 胶囊选择按钮
      VStack(spacing: 0) {
        coverflowCarousel
          .frame(height: 192)
          .padding(.top, 16)

        detailsBlock
          .padding(.top, 6)

        pageIndicatorDots
          .padding(.top, 12)

        chooseActionButton
          .padding(.top, 14)
          .padding(.bottom, 16)
      }
      .frame(maxWidth: .infinity)
      .background {
        if searchResult.matchesItem("appearance.appIcon") {
          SubStorePalette.controlTint
        }
      }

      // 12 款快速缩略宫格（6×2）
      quickIconGrid
        .padding(.horizontal, 14)
        .padding(.vertical, 12)

      // 联动开关行
      MacSettingsRow(
        id: "appearance.dockIconFollowsTheme",
        title: "程序坞图标随主题色",
        description: "开启后程序坞图标自动使用当前主题双色渐变样式；关闭后使用上方选定的应用图标",
        highlighted: searchResult.matchesItem("appearance.dockIconFollowsTheme")
      ) {
        Toggle("", isOn: $bindablePreferences.dockIconFollowsTheme)
          .labelsHidden()
          .toggleStyle(.soft)
          .accessibilityIdentifier("程序坞图标随主题色开关")
      }

      MacSettingsRow(
        id: "appearance.brandFollowsIcon",
        title: "应用内品牌标志跟随所选图标",
        description: "侧边栏顶栏、冷启动动画页、连接引导页与「关于」页中的标志同步切换为所选风格",
        highlighted: searchResult.matchesItem("appearance.brandFollowsIcon")
      ) {
        Toggle("", isOn: $bindablePreferences.brandFollowsIcon)
          .labelsHidden()
          .toggleStyle(.soft)
          .accessibilityIdentifier("品牌标志跟随图标开关")
      }

      MacSettingsRow(
        id: "appearance.brandAnimations",
        title: "标志待机微动画",
        description: "为侧边栏品牌徽章保留轻柔呼吸动效；系统开启“减弱动态效果”时自动暂停",
        highlighted: searchResult.matchesItem("appearance.brandAnimations")
      ) {
        Toggle("", isOn: $bindablePreferences.brandAnimationsEnabled)
          .labelsHidden()
          .toggleStyle(.soft)
      }
    }
    .onAppear {
      guard !didInitialize else { return }
      didInitialize = true
      focusIndex = icons.firstIndex(of: preferences.selectedAppIcon) ?? 0
    }
    .onChange(of: preferences.selectedAppIcon) { _, updated in
      if let idx = icons.firstIndex(of: updated), idx != focusIndex {
        focusIndex = idx
      }
    }
  }

  // MARK: - 3D 封面流

  private var coverflowCarousel: some View {
    GeometryReader { proxy in
      ZStack {
        ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
          let offset = MacCoverflowLayout.circularOffset(
            index: index,
            focus: focusIndex,
            count: icons.count
          )
          let layout = MacCoverflowLayout(offset: offset, width: proxy.size.width)

          SubStoreAppIconTile(icon: icon, size: 136, cornerRadius: 31)
            .shadow(
              color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.18),
              radius: offset == 0 ? 14 : 8,
              y: offset == 0 ? 8 : 4
            )
            .scaleEffect(layout.scale)
            .rotation3DEffect(
              .degrees(layout.angle),
              axis: (x: 0, y: 1, z: 0),
              perspective: 0.55
            )
            .offset(x: layout.x)
            .opacity(layout.opacity)
            .zIndex(layout.zIndex)
            .allowsHitTesting(abs(offset) <= 2)
            .onTapGesture {
              moveFocus(to: index)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(icon.title)
            .accessibilityAddTraits(offset == 0 ? [.isButton, .isSelected] : .isButton)
        }

        HStack {
          arrowButton(systemImage: "chevron.left", label: "上一个图标") {
            stepFocus(by: -1)
          }
          Spacer()
          arrowButton(systemImage: "chevron.right", label: "下一个图标") {
            stepFocus(by: 1)
          }
        }
        .padding(.horizontal, 14)
        .zIndex(20)
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 12)
          .onEnded { value in
            if value.translation.width < -36 {
              stepFocus(by: 1)
            } else if value.translation.width > 36 {
              stepFocus(by: -1)
            }
          }
      )
    }
  }

  private func arrowButton(
    systemImage: String,
    label: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(SubStoreTypography.icon(12, .semibold))
        .foregroundStyle(SubStorePalette.ink2)
        .frame(width: 30, height: 30)
        .background(Circle().fill(SubStorePalette.subtle))
        .overlay(
          Circle().strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
        )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }

  private func stepFocus(by delta: Int) {
    moveFocus(to: (focusIndex + delta + icons.count) % icons.count)
  }

  private func moveFocus(to index: Int) {
    guard icons.indices.contains(index), index != focusIndex else { return }
    if reduceMotion {
      focusIndex = index
    } else {
      withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
        focusIndex = index
      }
    }
  }

  // MARK: - 文案、指示点与选择按钮

  private var detailsBlock: some View {
    let isCurrent = focusedIcon == preferences.selectedAppIcon && !preferences.dockIconFollowsTheme

    return VStack(spacing: 4) {
      HStack(spacing: 6) {
        Text(verbatim: focusedIcon.title)
          .font(SubStoreTypography.scaled(16, .semibold, relativeTo: .headline))
          .foregroundStyle(SubStorePalette.ink)

        if isCurrent {
          Text("当前图标")
            .font(SubStoreTypography.scaled(10, .bold, relativeTo: .caption2))
            .foregroundStyle(accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(accentColor.opacity(0.14)))
        } else if preferences.dockIconFollowsTheme && preferences.themePalette != .system {
          Text("当前随主题色")
            .font(SubStoreTypography.scaled(10, .bold, relativeTo: .caption2))
            .foregroundStyle(accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(accentColor.opacity(0.14)))
        }
      }

      Text(verbatim: focusedIcon.subtitle)
        .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
        .foregroundStyle(SubStorePalette.ink3)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
    }
  }

  private var pageIndicatorDots: some View {
    HStack(spacing: 5.5) {
      ForEach(icons.indices, id: \.self) { index in
        let isFocused = index == focusIndex
        Capsule()
          .fill(isFocused ? accentColor : SubStorePalette.faint.opacity(0.45))
          .frame(width: isFocused ? 15 : 5.5, height: 5.5)
          .onTapGesture { moveFocus(to: index) }
          .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: focusIndex)
      }
    }
  }

  private var chooseActionButton: some View {
    let isCurrent = focusedIcon == preferences.selectedAppIcon && !preferences.dockIconFollowsTheme

    return Button {
      applyIcon(focusedIcon)
    } label: {
      HStack(spacing: 5) {
        if isCurrent {
          Image(systemName: "checkmark")
            .font(SubStoreTypography.icon(11, .bold))
        }
        Text(verbatim: isCurrent ? "正在使用" : "使用此图标")
          .font(SubStoreTypography.scaled(13, .semibold, relativeTo: .subheadline))
      }
      .foregroundStyle(isCurrent ? SubStorePalette.ink2 : onAccentInk)
      .frame(width: 148, height: 32)
      .background(Capsule().fill(isCurrent ? SubStorePalette.subtle : accentColor))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .disabled(isCurrent)
    .accessibilityIdentifier("应用当前选中图标")
  }

  private var quickIconGrid: some View {
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

    return LazyVGrid(columns: columns, spacing: 10) {
      ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
        let isFocused = index == focusIndex
        let isSelected = icon == preferences.selectedAppIcon && !preferences.dockIconFollowsTheme

        Button {
          moveFocus(to: index)
          applyIcon(icon)
        } label: {
          VStack(spacing: 5) {
            SubStoreAppIconTile(icon: icon, size: 46, cornerRadius: 11)
              .overlay {
                if isSelected || isFocused {
                  RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                      isSelected ? accentColor : SubStorePalette.lineStrong,
                      lineWidth: isSelected ? 2 : 1
                    )
                }
              }

            Text(verbatim: icon.title.components(separatedBy: " · ").last ?? icon.title)
              .font(
                SubStoreTypography.scaled(
                  10.5,
                  isSelected ? .semibold : .regular,
                  relativeTo: .caption2
                )
              )
              .foregroundStyle(isSelected ? accentColor : SubStorePalette.ink2)
              .lineLimit(1)
              .minimumScaleFactor(0.85)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("图标快捷项-\(icon.rawValue)")
      }
    }
  }

  private func applyIcon(_ target: SubStoreAppIcon) {
    if preferences.dockIconFollowsTheme {
      preferences.dockIconFollowsTheme = false
    }
    preferences.selectedAppIcon = target
    notifications.show(
      title: "已切换为「\(target.title)」图标",
      kind: .success,
      channel: "settings.app-icon"
    )
  }
}

/// 封面流相对焦点的几何透视布局参数（对齐 ClashSurf `CoverflowLayout`）。
nonisolated struct MacCoverflowLayout: Equatable, Sendable {
  let x: CGFloat
  let angle: Double
  let scale: CGFloat
  let opacity: Double
  let zIndex: Double

  init(offset d: Int, width: CGFloat) {
    let distance = abs(d)
    let side: CGFloat = d < 0 ? -1 : 1
    let first = min(148, max(108, width * 0.26))
    let step: CGFloat = 54
    x = d == 0 ? 0 : side * (first + CGFloat(distance - 1) * step)
    angle = d == 0 ? 0 : Double(-side) * 42
    scale = d == 0 ? 1 : max(0.5, 0.74 - CGFloat(distance - 1) * 0.08)
    opacity = d == 0 ? 1 : (distance >= 3 ? 0 : 0.94 - Double(distance - 1) * 0.30)
    zIndex = Double(10 - distance)
  }

  static func circularOffset(index: Int, focus: Int, count: Int) -> Int {
    guard count > 0 else { return 0 }
    let half = count / 2
    return ((index - focus) % count + count + half) % count - half
  }
}
