import AppKit
import SwiftUI

// MARK: - 统一品牌图标展示组件（支持 12 款 iOS 同源图标 + 主题色随动 + 待机呼吸动画）

/// Sub-Store macOS 统一品牌标志视图：
/// - 在默认设置下（`selectedAppIcon == .original` 且未开启 `dockIconFollowsTheme`），100% 显示原版 `BrandAppIcon`；
/// - 开启「应用内品牌标志跟随所选图标」后，自动同步为所选的 12 款图标之一，或开启「程序坞图标随主题色」时的主题随动矢量图标。
struct SubStoreBrandIconView: View {
  var size: CGFloat = 52
  var cornerRadius: CGFloat = 12
  var respectsBrandFollowSetting: Bool = true
  var showsBorder: Bool = true
  var animated: Bool = false

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isBreathing = false

  private var usesThemedDynamicIcon: Bool {
    guard let preferences else { return false }
    guard !respectsBrandFollowSetting || preferences.brandFollowsIcon else { return false }
    return preferences.dockIconFollowsTheme && preferences.themePalette != .system
  }

  private var resolvedIcon: SubStoreAppIcon {
    guard let preferences else { return .original }
    guard !respectsBrandFollowSetting || preferences.brandFollowsIcon else { return .original }
    return preferences.selectedAppIcon
  }

  private var resolvedPalette: SubStoreThemePalette {
    preferences?.themePalette ?? .system
  }

  private var shouldAnimate: Bool {
    animated && !reduceMotion && (preferences?.brandAnimationsEnabled ?? true)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    Group {
      if usesThemedDynamicIcon {
        SubStoreThemeDynamicIconArtwork(
          palette: resolvedPalette,
          dark: colorScheme == .dark
        )
      } else if let nsImage = NSImage(named: NSImage.Name(resolvedIcon.previewAssetName)) {
        Image(nsImage: nsImage)
          .resizable()
          .scaledToFill()
      } else if let fallback = NSImage(named: NSImage.Name("BrandAppIcon")) {
        Image(nsImage: fallback)
          .resizable()
          .scaledToFill()
      } else {
        SubStoreTile(systemImage: "rectangle.stack.fill", tone: .blue, size: .large)
      }
    }
    .frame(width: size, height: size)
    .clipShape(shape)
    .overlay {
      if showsBorder {
        shape.strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .scaleEffect(shouldAnimate && isBreathing ? 1.04 : 1.0)
    .onAppear {
      updateBreathing()
    }
    .onChange(of: shouldAnimate) { _, _ in
      updateBreathing()
    }
  }

  private func updateBreathing() {
    if shouldAnimate {
      withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
        isBreathing = true
      }
    } else {
      isBreathing = false
    }
  }
}

/// 主窗口侧栏左上角品牌铭牌（参考 ClashSurf `BrandNameplate`）：
/// - 左侧展示实时跟随所选应用图标（或随主题色）的品牌图标；
/// - 右侧采用「Sub（粗体主墨）+ Store（轻量主题色）」双字重双色字标 + 紧凑版本号 / 新版本更新胶囊。
struct SubStoreBrandNameplate: View {
  let version: String
  var availableUpdateVersion: String? = nil
  var onIconTap: (() -> Void)? = nil
  var onVersionTap: (() -> Void)? = nil

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.colorScheme) private var colorScheme
  @State private var isHoveringVersion = false

  private var activePalette: SubStoreThemePalette {
    preferences?.themePalette ?? SubStoreThemeRuntime.snapshot.palette
  }

  private var accentColor: Color {
    SubStorePalette.controlColor(for: colorScheme, palette: activePalette)
  }

  private var secondaryWordmarkColor: Color {
    activePalette == .system ? SubStorePalette.ink3 : accentColor
  }

  var body: some View {
    HStack(alignment: .center, spacing: 9) {
      let iconView = SubStoreBrandIconView(
        size: 38,
        cornerRadius: 9.5,
        respectsBrandFollowSetting: true,
        showsBorder: true,
        animated: true
      )
      .shadow(
        color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.14),
        radius: 5,
        y: 2
      )

      if let onIconTap {
        Button(action: onIconTap) {
          iconView
        }
        .buttonStyle(.plain)
        .help("点击自定义外观主题与图标")
        .accessibilityLabel("Sub-Store 外观与图标")
      } else {
        iconView
      }

      VStack(alignment: .leading, spacing: 2.5) {
        HStack(spacing: 0) {
          Text(verbatim: "Sub")
            .font(.system(size: 19.5, weight: .bold, design: .rounded))
            .foregroundStyle(SubStorePalette.ink)
          Text(verbatim: "Store")
            .font(.system(size: 19.5, weight: .regular, design: .rounded))
            .foregroundStyle(secondaryWordmarkColor)
        }
        .tracking(-0.35)
        .lineLimit(1)
        .fixedSize()

        versionPill
      }

      Spacer(minLength: 0)
    }
    .accessibilityIdentifier("侧边栏品牌铭牌")
  }

  @ViewBuilder
  private var versionPill: some View {
    if let updateVer = availableUpdateVersion, !updateVer.isEmpty {
      let displayVer =
        updateVer.hasPrefix("v") || updateVer.hasPrefix("V") ? updateVer : "v\(updateVer)"
      Button {
        onVersionTap?()
      } label: {
        HStack(spacing: 3) {
          Image(systemName: "arrow.up")
            .font(SubStoreTypography.icon(8.5, .bold))
          Text(verbatim: displayVer)
            .font(SubStoreTypography.scaled(10, .bold, relativeTo: .caption2))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        }
        .foregroundStyle(accentColor)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(accentColor.opacity(0.16)))
        .overlay(Capsule().strokeBorder(accentColor.opacity(0.42), lineWidth: 0.75))
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .help("发现新版本 \(displayVer)，点击查看更新详情")
      .accessibilityLabel("发现新版本 \(displayVer)")
    } else {
      let displayVer = version.hasPrefix("v") || version.hasPrefix("V") ? version : "v\(version)"
      let pill = Text(verbatim: displayVer)
        .font(SubStoreTypography.scaled(10, .semibold, relativeTo: .caption2))
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink2)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 6.5)
        .padding(.vertical, 1.5)
        .background(
          Capsule().fill(
            SubStorePalette.ink2.opacity(isHoveringVersion ? 0.19 : 0.11)
          )
        )
        .contentShape(Capsule())

      if let onVersionTap {
        Button(action: onVersionTap) {
          pill
        }
        .buttonStyle(.plain)
        .onHover { isHoveringVersion = $0 }
        .help("当前版本 \(displayVer)，点击查看更新详情")
        .accessibilityLabel("当前版本 \(displayVer)")
      } else {
        pill
      }
    }
  }
}

/// 指定图标款式的预览 Tile（供外观设置页 3D 封面流与 12 款宫格复用）。
struct SubStoreAppIconTile: View {
  let icon: SubStoreAppIcon
  let size: CGFloat
  let cornerRadius: CGFloat
  var themedPalette: SubStoreThemePalette? = nil

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    Group {
      if let themedPalette, themedPalette != .system {
        SubStoreThemeDynamicIconArtwork(palette: themedPalette, dark: colorScheme == .dark)
      } else if let nsImage = NSImage(named: NSImage.Name(icon.previewAssetName)) {
        Image(nsImage: nsImage)
          .resizable()
          .scaledToFill()
      } else if let fallback = NSImage(named: NSImage.Name("BrandAppIcon")) {
        Image(nsImage: fallback)
          .resizable()
          .scaledToFill()
      } else {
        Color(hex: 0x141416)
      }
    }
    .frame(width: size, height: size)
    .clipShape(shape)
    .overlay {
      shape.strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
    }
  }
}

// MARK: - 主题色随动矢量图标（开启「程序坞图标随主题色」时实时渲染）

/// 与原版四叶交叉 + `< >` 同源的主题色随动图标：
/// - 浅色精致柔雾白底 + 当前主题双色渐变四叶结 + 主题主色 `< >`；
/// - 切换 15 套配色时即时响应。
struct SubStoreThemeDynamicIconArtwork: View {
  let palette: SubStoreThemePalette
  var dark: Bool = false

  var body: some View {
    GeometryReader { proxy in
      let side = min(proxy.size.width, proxy.size.height)
      let primary = Color(hex: palette.stopHexes.primary)
      let secondary = Color(hex: palette.stopHexes.secondary)
      let plateColors: [Color] =
        palette == .system
        ? [Color(hex: 0x1B1D22), Color(hex: 0x0F1115)]
        : [Color(hex: 0xFFFFFF), Color(hex: 0xEEF1F6)]
      let strokeGradient = LinearGradient(
        colors: palette == .system
          ? [Color(hex: 0x7EE8FF), Color(hex: 0x96F5B8)]
          : [secondary, primary],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      let bracketColor: Color =
        palette == .system
        ? Color(hex: 0xF5F7FA)
        : primary

      ZStack {
        LinearGradient(
          colors: plateColors,
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )

        if palette != .system {
          Circle()
            .fill(secondary.opacity(0.16))
            .frame(width: side * 0.72, height: side * 0.72)
            .blur(radius: side * 0.08)
        }

        ZStack {
          ForEach(0..<4, id: \.self) { index in
            SubStoreLogoPetalShape(index: index)
              .stroke(
                strokeGradient,
                style: StrokeStyle(
                  lineWidth: side * 0.082,
                  lineCap: .round,
                  lineJoin: .round
                )
              )
          }

          SubStoreLogoBracketsShape()
            .fill(bracketColor)
        }
        .frame(width: side * 0.74, height: side * 0.74)
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .aspectRatio(1, contentMode: .fit)
  }
}

// MARK: - macOS 程序坞图标运行时应用器（不修改 .app 包与代码签名）

@MainActor
enum SubStoreDockIconManager {
  /// 按 Apple macOS 图标规范（1024 画布内 `(100, 100, 824, 824)` 连续圆角 `186` + 轻柔底部投影）
  /// 更新当前运行期的 `NSApplication.shared.applicationIconImage`。
  /// 当回到默认图标且未开启主题联动时置为 `nil`，完全恢复原生 `.app` 默认图标。
  static func apply(
    icon: SubStoreAppIcon,
    followsTheme: Bool,
    palette: SubStoreThemePalette
  ) {
    // 单元测试宿主进程跳过 UI 图标绘制，保持零副作用。
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
      return
    }

    if followsTheme, palette != .system {
      if let rendered = renderDockIconImage(themedPalette: palette, icon: nil) {
        NSApplication.shared.applicationIconImage = rendered
      }
      return
    }

    guard icon != .original else {
      NSApplication.shared.applicationIconImage = nil
      return
    }

    if let rendered = renderDockIconImage(themedPalette: nil, icon: icon) {
      NSApplication.shared.applicationIconImage = rendered
    } else {
      NSApplication.shared.applicationIconImage = nil
    }
  }

  /// 将方形图标按 macOS Big Sur–Tahoe 标准圆角网格与柔和阴影渲染为高清 `NSImage`。
  static func renderDockIconImage(
    themedPalette: SubStoreThemePalette?,
    icon: SubStoreAppIcon?
  ) -> NSImage? {
    let canvasSize: CGFloat = 512
    let plateInset = canvasSize * (100.0 / 1024.0)
    let plateSize = canvasSize - plateInset * 2
    let cornerRadius = canvasSize * (186.0 / 1024.0)
    let plateShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    let content = ZStack {
      Group {
        if let themedPalette {
          SubStoreThemeDynamicIconArtwork(palette: themedPalette)
        } else if let icon,
          let source = NSImage(named: NSImage.Name(icon.previewAssetName))
        {
          Image(nsImage: source)
            .resizable()
            .scaledToFill()
        } else {
          EmptyView()
        }
      }
      .frame(width: plateSize, height: plateSize)
      .clipShape(plateShape)
      .overlay {
        plateShape.strokeBorder(Color.black.opacity(0.09), lineWidth: 1.0)
      }
      .shadow(color: Color.black.opacity(0.24), radius: 9, x: 0, y: 6)
    }
    .frame(width: canvasSize, height: canvasSize)

    let renderer = ImageRenderer(content: content)
    renderer.scale = 1
    renderer.proposedSize = ProposedViewSize(width: canvasSize, height: canvasSize)
    guard let cgImage = renderer.cgImage else { return nil }
    let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize))
    image.isTemplate = false
    image.addRepresentation(NSBitmapImageRep(cgImage: cgImage))
    return image
  }
}
