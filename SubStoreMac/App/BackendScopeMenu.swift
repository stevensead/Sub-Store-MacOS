import SwiftUI

/// 侧边栏顶部多后端连接胶囊选择器：
/// 展示当前后端名称、在线状态点与运行环境版本；点击弹出 macOS 原生 Popover，
/// 支持一键切换多后端、刷新后端缓存、打开「后端管理」或快速「新增后端」。
struct BackendScopeMenu: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  @State private var isHovered = false

  var body: some View {
    @Bindable var menu = appState.backendMenu
    let capsuleTitle = appState.switchingProfile?.name ?? appState.backendDisplayTitle

    Button {
      menu.isOpen.toggle()
    } label: {
      HStack(spacing: 8) {
        statusIndicator

        Text(verbatim: capsuleTitle)
          .font(SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline))
          .foregroundStyle(
            appState.isSwitchingBackend ? SubStorePalette.ink2 : SubStorePalette.ink
          )
          .lineLimit(1)
          .truncationMode(.tail)
          .contentTransition(.numericText())

        if appState.hasAvailableUpdate && !appState.isSwitchingBackend {
          Circle()
            .fill(SubStorePalette.attentionDot)
            .frame(width: 6, height: 6)
        }

        Spacer(minLength: 4)

        Image(systemName: "chevron.up.chevron.down")
          .font(SubStoreTypography.icon(10, .medium))
          .foregroundStyle(SubStorePalette.ink3)
      }
      .padding(.horizontal, 10)
      .frame(height: 32)
      .frame(maxWidth: .infinity, alignment: .leading)
      .subStoreThemedSurface(
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous),
        solidFill: SubStorePalette.solidCard,
        isMainSheet: false,
        allowsNativeGlass: true,
        interactive: true
      )
      .overlay {
        if isHovered || menu.isOpen {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
            .fill(SubStorePalette.hover)
            .allowsHitTesting(false)
        }
      }
      .contentShape(
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous))
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovered = hovering
    }
    .popover(isPresented: $menu.isOpen, arrowEdge: .bottom) {
      BackendScopePopoverContent(
        onDismiss: { menu.close() }
      )
      .environment(appState)
      .environment(preferences)
      .environment(notifications)
      .environment(syncBus)
      .environment(\.locale, preferences.effectiveLocale)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.tr("切换后端"))
    .accessibilityValue(
      appState.isSwitchingBackend ? L10n.tr("正在切换至 %@", capsuleTitle) : capsuleTitle
    )
    .accessibilityIdentifier("多后端切换胶囊")
    .accessibilityAddTraits(.isButton)
  }

  @ViewBuilder
  private var statusIndicator: some View {
    if appState.isSwitchingBackend {
      ProgressView()
        .controlSize(.mini)
        .tint(SubStorePalette.attentionDot)
        .frame(width: 12, height: 12)
    } else {
      Circle()
        .fill(appState.backendStatusColor)
        .frame(width: 8, height: 8)
        .shadow(color: appState.backendStatusColor.opacity(0.35), radius: 3)
    }
  }
}

private struct BackendScopePopoverContent: View {
  let onDismiss: () -> Void

  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      popoverHeader

      Divider()
        .overlay(SubStorePalette.line)
        .padding(.horizontal, 10)

      ScrollView {
        VStack(alignment: .leading, spacing: 3) {
          if appState.profiles.isEmpty {
            emptyProfilesRow
          } else {
            ForEach(appState.profiles) { profile in
              profileRow(profile)
            }
          }
        }
        .padding(8)
      }
      .frame(maxHeight: 260)

      Divider()
        .overlay(SubStorePalette.line)
        .padding(.horizontal, 10)

      popoverFooter
    }
    .frame(width: 300)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidCard, cornerRadius: 12)
    .accessibilityIdentifier("多后端切换弹窗")
  }

  private var popoverHeader: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        Circle()
          .fill(appState.backendStatusColor)
          .frame(width: 7, height: 7)
        Text(verbatim: appState.backendEnvironmentSummary)
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.ink2)
          .lineLimit(1)
        Spacer(minLength: 4)
        if let profile = appState.currentProfile {
          StatusPill(
            profile.usesInsecureHTTP ? "HTTP" : "HTTPS",
            tone: profile.usesInsecureHTTP ? .warn : .ok
          )
        }
      }
      Text(verbatim: appState.backendSummarySubtitle)
        .font(SubStoreTypography.facts)
        .foregroundStyle(SubStorePalette.ink3)
        .lineLimit(1)
        .truncationMode(.middle)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
  }

  private var emptyProfilesRow: some View {
    HStack(spacing: 10) {
      SubStoreTile(systemImage: "server.rack", tone: .neutral, size: .small)
      VStack(alignment: .leading, spacing: 2) {
        Text(L10n.tr("尚未配置后端"))
          .font(SubStoreTypography.facts.weight(.medium))
          .foregroundStyle(SubStorePalette.ink)
        Text(L10n.tr("点击下方“新增后端”完成连接"))
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
      }
      Spacer(minLength: 4)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 8)
  }

  private func profileRow(_ profile: BackendProfile) -> some View {
    let isCurrent = appState.currentProfile?.id == profile.id
    let isSwitchingTarget = appState.switchingProfileID == profile.id

    return Button {
      appState.backendMenu.pick(
        .profile(profile.id),
        appState: appState,
        notifications: notifications,
        syncBus: syncBus
      )
    } label: {
      HStack(spacing: 10) {
        SubStoreTile(
          systemImage: profile.usesInsecureHTTP ? "network" : "server.rack",
          tone: isCurrent ? .blue : .neutral,
          size: .small
        )

        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: profile.name)
            .font(SubStoreTypography.facts.weight(isCurrent ? .semibold : .regular))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(verbatim: AppState.redactedHostSummary(for: profile.baseURL))
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
            .lineLimit(1)
            .truncationMode(.middle)
        }

        Spacer(minLength: 4)

        if isSwitchingTarget {
          ProgressView()
            .controlSize(.small)
            .tint(SubStorePalette.attentionDot)
        } else if isCurrent {
          Image(systemName: "checkmark")
            .font(SubStoreTypography.icon(12, .semibold))
            .foregroundStyle(SubStorePalette.control)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 7)
      .background(
        isCurrent ? SubStorePalette.hover : Color.clear,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(MenuCardRowStyle())
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
  }

  private var popoverFooter: some View {
    VStack(spacing: 6) {
      HStack(spacing: 6) {
        Button {
          appState.backendMenu.pick(
            .refreshCache,
            appState: appState,
            notifications: notifications,
            syncBus: syncBus
          )
        } label: {
          Label(L10n.tr("刷新缓存"), systemImage: "arrow.clockwise")
        }
        .buttonStyle(.quiet(.small, fill: true))
        .disabled(appState.currentProfile == nil)

        Button {
          onDismiss()
          appState.backendMenu.showsAddBackend = true
        } label: {
          Label(L10n.tr("新增后端"), systemImage: "plus")
        }
        .buttonStyle(.primary(.small, fill: true))
      }

      Button {
        appState.backendMenu.pick(
          .manageBackends,
          appState: appState,
          notifications: notifications,
          syncBus: syncBus
        )
      } label: {
        HStack {
          Label(L10n.tr("管理全部后端…"), systemImage: "server.rack")
          Spacer()
          Text(verbatim: "⇧⌘B")
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        }
      }
      .buttonStyle(.secondary(.small, fill: true))
    }
    .padding(10)
  }
}
