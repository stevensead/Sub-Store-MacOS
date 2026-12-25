import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. 通用设置页

struct MacGeneralSettingsPane: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications

  let searchResult: MacSettingsSearchResult

  @State private var showsResetConfirm = false

  var body: some View {
    @Bindable var bindablePreferences = preferences

    let languageBinding = Binding<AppPreferences.Language>(
      get: { preferences.language },
      set: { next in
        guard next != preferences.language else { return }
        WindowCrossFade.perform {
          preferences.language = next
        }
      }
    )

    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.general.title,
        subtitle: MacSettingsSection.general.subtitle
      )

      MacSettingsGroup(
        L10n.tr("基础偏好"),
        footnote: L10n.tr("界面语言切换后立即生效，无需重启应用。")
      ) {
        MacSettingsRow(
          id: "general.language",
          title: L10n.tr("应用语言"),
          description: L10n.tr("支持跟随系统、简体中文与 English"),
          highlighted: searchResult.matchesItem("general.language")
        ) {
          SubStoreMenuSelect(
            selection: languageBinding,
            options: AppPreferences.Language.allCases,
            minWidth: 150,
            label: \.title
          )
          .accessibilityIdentifier("设置语言选择")
        }

        MacSettingsRow(
          id: "general.defaultSection",
          title: L10n.tr("默认启动页面"),
          description: L10n.tr("打开主窗口后自动呈现的默认工作区"),
          highlighted: searchResult.matchesItem("general.defaultSection")
        ) {
          SubStoreMenuSelect(
            selection: $bindablePreferences.defaultLaunchSection,
            options: AppSection.sidebarSections,
            minWidth: 150,
            label: \.displayName
          )
          .accessibilityIdentifier("设置默认启动页面")
        }
      }

      MacSettingsGroup(
        L10n.tr("剪贴板与导出默认开关"),
        footnote: L10n.tr("控制复制订阅链接或导出客户端配置时默认附带的查询参数。")
      ) {
        MacSettingsRow(
          id: "general.exportNoCache",
          title: L10n.tr("导出默认关闭缓存 (noCache)"),
          description: L10n.tr("每次导出强制后端重新拉取上游订阅内容"),
          highlighted: searchResult.matchesItem("general.exportNoCache")
        ) {
          Toggle("", isOn: $bindablePreferences.exportNoCache)
            .labelsHidden()
            .toggleStyle(.soft)
        }

        MacSettingsRow(
          id: "general.exportUnsupported",
          title: L10n.tr("导出默认包含不支持协议"),
          description: L10n.tr("保留目标客户端暂不识别的协议节点（includeUnsupportedProxy）"),
          highlighted: searchResult.matchesItem("general.exportUnsupported")
        ) {
          Toggle("", isOn: $bindablePreferences.exportIncludeUnsupportedProxy)
            .labelsHidden()
            .toggleStyle(.soft)
        }

        MacSettingsRow(
          id: "general.exportPrettyYaml",
          title: L10n.tr("导出默认格式化 YAML"),
          description: L10n.tr("以更易读的缩进排版输出 YAML 配置"),
          highlighted: searchResult.matchesItem("general.exportPrettyYaml")
        ) {
          Toggle("", isOn: $bindablePreferences.exportPrettyYaml)
            .labelsHidden()
            .toggleStyle(.soft)
        }

        MacSettingsRow(
          id: "general.exportNoFlow",
          title: L10n.tr("导出默认隐藏流量信息"),
          description: L10n.tr("订阅下载响应中不附带剩余流量与到期时间头（noFlow）"),
          highlighted: searchResult.matchesItem("general.exportNoFlow")
        ) {
          Toggle("", isOn: $bindablePreferences.exportNoFlow)
            .labelsHidden()
            .toggleStyle(.soft)
        }
      }

      MacSettingsGroup(L10n.tr("偏好重置")) {
        MacSettingsRow(
          id: "general.resetLocal",
          title: L10n.tr("恢复本机默认偏好"),
          description: L10n.tr("重置外观、语言、默认启动页与图标显示设置，不影响已保存后端与钥匙串"),
          highlighted: searchResult.matchesItem("general.resetLocal")
        ) {
          Button(L10n.tr("恢复默认")) {
            showsResetConfirm = true
          }
          .buttonStyle(.secondary(.small))
        }
      }
    }
    .sheet(isPresented: $showsResetConfirm) {
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("恢复本机默认偏好"),
        headingIcon: "arrow.counterclockwise",
        subject: SubStoreConfirmSheet.Subject(
          icon: "gearshape",
          name: L10n.tr("本地界面偏好"),
          meta: L10n.tr("外观、语言、默认页与图标显示设置")
        ),
        reason: L10n.tr("将恢复系统默认偏好设置，不会删除已保存的后端连接、资源或钥匙串凭据。"),
        confirmTitle: L10n.tr("恢复默认"),
        confirmIcon: "arrow.counterclockwise"
      ) {
        WindowCrossFade.perform {
          preferences.resetInterfacePreferences()
        }
        notifications.show(
          title: L10n.tr("本地界面偏好已重置"),
          kind: .success,
          channel: "settings.local.reset"
        )
      }
      .environment(\.locale, preferences.effectiveLocale)
    }
  }
}

// MARK: - 2. 外观设置页

struct MacAppearanceSettingsPane: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences

  let store: SettingsStore
  let searchResult: MacSettingsSearchResult

  private enum ActiveSheet: Identifiable {
    case webPreferences
    case imageFitHelp

    var id: Self { self }
  }

  @State private var draft = SettingsDraft()
  @State private var activeSheet: ActiveSheet?

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  private var isLoadingRemoteSettings: Bool {
    appState.currentProfile != nil && (store.loadState == .idle || store.loadState == .loading)
  }

  var body: some View {
    @Bindable var bindablePreferences = preferences

    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.appearance.title,
        subtitle: MacSettingsSection.appearance.subtitle
      )

      MacThemePaletteSettingsCard(searchResult: searchResult)

      MacBackdropAndMaterialSettingsCard(searchResult: searchResult)

      MacAppIconSettingsSection(searchResult: searchResult)

      MacSettingsGroup(L10n.tr("订阅与流量展示")) {
        MacSettingsRow(
          id: "appearance.quotaDisplay",
          title: L10n.tr("订阅流量显示样式"),
          description: L10n.tr("决定订阅卡片上流量余量与到期信息的视觉呈现方式"),
          highlighted: searchResult.matchesItem("appearance.quotaDisplay")
        ) {
          SubStoreMenuSelect(
            selection: $bindablePreferences.quotaDisplayMode,
            options: AppPreferences.QuotaDisplayMode.allCases,
            minWidth: 168,
            label: \.title
          )
          .accessibilityIdentifier("订阅流量配额显示")
        }
      }

      MacSettingsGroup(L10n.tr("卡片与图标风格")) {
        MacSettingsRow(
          id: "appearance.showIcons",
          title: L10n.tr("显示资源自定义图标"),
          description: L10n.tr("在订阅、文件、产物与分享卡片左侧加载自定义图标"),
          highlighted: searchResult.matchesItem("appearance.showIcons")
        ) {
          Toggle(
            "",
            isOn: Binding(
              get: { preferences.showResourceIcons },
              set: { value in
                preferences.showResourceIcons = value
                draft.isShowIcon = value
              }
            )
          )
          .labelsHidden()
          .toggleStyle(.soft)
        }

        MacSettingsRow(
          id: "appearance.iconColor",
          title: L10n.tr("自定义图标保留原色"),
          description: L10n.tr("保留图标原始配色，关闭时按中性单色风格渲染"),
          highlighted: searchResult.matchesItem("appearance.iconColor")
        ) {
          Toggle(
            "",
            isOn: Binding(
              get: { preferences.defaultResourceIconColor },
              set: { value in
                preferences.defaultResourceIconColor = value
                draft.isIconColor = value
              }
            )
          )
          .labelsHidden()
          .toggleStyle(.soft)
          .disabled(!preferences.showResourceIcons)
        }

        MacSettingsRow(
          id: "appearance.iconFit",
          title: L10n.tr("默认图标填充模式"),
          description: L10n.tr("控制自定义图标在卡片图标框中的缩放与裁切策略"),
          highlighted: searchResult.matchesItem("appearance.iconFit")
        ) {
          HStack(spacing: 6) {
            SubStoreMenuSelect(
              selection: Binding(
                get: { preferences.defaultResourceIconFit },
                set: { value in
                  preferences.defaultResourceIconFit = value
                  draft.iconFit = value
                }
              ),
              options: ImageFitMode.allCases,
              minWidth: 140,
              label: \.title
            )
            .accessibilityIdentifier("图标填充模式选择")

            MacChromeIconButton(
              systemImage: "questionmark.circle",
              help: L10n.tr("查看填充模式说明"),
              accessibilityLabel: L10n.tr("图标填充模式说明")
            ) {
              activeSheet = .imageFitHelp
            }
          }
        }

        MacSettingsRow(
          id: "appearance.hideHomepage",
          title: L10n.tr("隐藏订阅官网快捷入口"),
          description: L10n.tr("隐藏订阅卡片上的外部主页直达操作"),
          highlighted: searchResult.matchesItem("appearance.hideHomepage")
        ) {
          Toggle(
            "",
            isOn: Binding(
              get: { preferences.hideSubscriptionHomepageButton },
              set: { value in
                preferences.hideSubscriptionHomepageButton = value
                draft.hidePublicLinkActionButton = value
              }
            )
          )
          .labelsHidden()
          .toggleStyle(.soft)
        }
      }

      ZStack(alignment: .topLeading) {
        if isLoadingRemoteSettings {
          MacSettingsSkeletonView(
            groupRowCounts: [2],
            showsFooter: true,
            accessibilityLabelText: L10n.tr("正在加载跨端共享偏好")
          )
          .transition(.opacity)
        } else {
          VStack(alignment: .leading, spacing: 20) {
            MacSettingsGroup(
              L10n.tr("跨端与共享偏好"),
              footnote: L10n.tr("本机外观切换即时生效；如需同步图标与分享策略至远端后端，请点击下方同步按钮。")
            ) {
              MacSettingsRow(
                id: "appearance.invalidShareFakeNode",
                title: L10n.tr("无效分享返回假节点"),
                description: L10n.tr("当分享链接过期或次数耗尽时返回占位提示节点"),
                highlighted: searchResult.matchesItem("appearance.invalidShareFakeNode")
              ) {
                Toggle("", isOn: $draft.invalidShareFakeNode)
                  .labelsHidden()
                  .toggleStyle(.soft)
              }

              MacSettingsRow(
                title: L10n.tr("Web 前端同步偏好"),
                description: L10n.tr("管理与 Sub-Store Web 端共享的排版与行为字段")
              ) {
                Button(L10n.tr("配置…")) {
                  activeSheet = .webPreferences
                }
                .buttonStyle(.secondary(.small))
                .accessibilityIdentifier("Web端同步偏好入口")
              }
            }

            MacSettingsActionFooter(
              statusText: L10n.tr("可将图标与分享策略同步写入当前后端设置"),
              buttonTitle: L10n.tr("同步至后端设置"),
              isSubmitting: isSubmitting,
              accessibilityIdentifier: "保存外观偏好"
            ) {
              Task {
                if await store.saveAppearance(draft) {
                  preferences.applyRemoteAppearance(draft)
                }
              }
            }
          }
          .transition(.opacity)
        }
      }
      .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    }
    .sheet(item: $activeSheet) { sheet in
      switch sheet {
      case .webPreferences:
        WebPreferencesSettingsView(store: store, draft: $draft)
          .environment(preferences)
          .environment(\.locale, preferences.effectiveLocale)
      case .imageFitHelp:
        MacImageFitHelpSheet {
          activeSheet = nil
        }
        .environment(\.locale, preferences.effectiveLocale)
      }
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }
}

private struct MacImageFitHelpSheet: View {
  let onClose: () -> Void

  private var items: [(String, String)] {
    [
      (L10n.tr("完整显示（contain）"), L10n.tr("保持原始宽高比完整展示，不裁切图标边缘")),
      (L10n.tr("裁切填满（cover）"), L10n.tr("保持比例填满容器，可能裁切超出部分")),
      (L10n.tr("拉伸填满（fill）"), L10n.tr("铺满容器区域，不强制保持原始宽高比")),
      (L10n.tr("原始尺寸（none）"), L10n.tr("按原图像素居中展示，不做缩放")),
      (L10n.tr("仅缩小（scale-down）"), L10n.tr("仅当原图超出容器尺寸时等比缩小")),
    ]
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.tr("图标填充模式说明"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("决定自定义资源图标在列表容器中的缩放策略"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button(L10n.tr("完成"), action: onClose)
          .buttonStyle(.secondary(.small))
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      .background(SubStorePalette.card)
      .overlay(alignment: .bottom) {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
      }

      ScrollView {
        VStack(spacing: 10) {
          ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            VStack(alignment: .leading, spacing: 3) {
              Text(verbatim: item.0)
                .font(SubStoreTypography.body.weight(.medium))
                .foregroundStyle(SubStorePalette.ink)
              Text(verbatim: item.1)
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .subStoreCard(padding: 12, radius: SubStoreMetrics.Radius.option)
          }
        }
        .padding(20)
      }
      .background(SubStorePalette.desk)
    }
    .frame(minWidth: 440, idealWidth: 480, minHeight: 380, idealHeight: 420)
  }
}

// MARK: - 3. 后端管理设置页

struct MacBackendsSettingsPane: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let searchResult: MacSettingsSearchResult

  @State private var editingProfile: BackendProfile?
  @State private var pendingDeletion: BackendProfile?
  @State private var showsAddBackendSheet = false
  @State private var probingProfileIDs = Set<UUID>()
  @State private var probeReports: [UUID: BackendProbeReport] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.backends.title,
        subtitle: MacSettingsSection.backends.subtitle
      )

      MacSettingsGroup(
        L10n.tr("已保存的后端实例"),
        trailingHeader: L10n.tr("%lld 个实例", appState.profiles.count),
        footnote: L10n.tr("后端地址、Magic Path 与独立分享域名均加密存储在 macOS 系统钥匙串中；切换后端时自动隔离各业务模块缓存。")
      ) {
        if appState.profiles.isEmpty {
          MacSettingsRow(
            id: "backends.list",
            title: L10n.tr("暂无已保存后端"),
            description: L10n.tr("添加官方或自建 Sub-Store 后端以开始管理订阅、文件与云端同步"),
            highlighted: searchResult.matchesItem("backends.list")
          ) {
            Button(L10n.tr("添加后端")) {
              showsAddBackendSheet = true
            }
            .buttonStyle(.primary(.small))
          }
        } else {
          ForEach(appState.profiles) { profile in
            backendRow(profile)
          }
        }
      }

      MacSettingsGroup(L10n.tr("连接操作")) {
        MacSettingsRow(
          id: "backends.add",
          title: L10n.tr("新增后端连接"),
          description: L10n.tr("支持完整 API URL 与 Magic Path 自动识别，并可配置独立分享域名"),
          highlighted: searchResult.matchesItem("backends.add")
        ) {
          HStack(spacing: 8) {
            Button {
              refreshCurrentBackendCache()
            } label: {
              Label(L10n.tr("刷新缓存"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.secondary(.small))
            .disabled(appState.currentProfile == nil)

            Button {
              showsAddBackendSheet = true
            } label: {
              Label(L10n.tr("添加后端"), systemImage: "plus")
            }
            .buttonStyle(.primary(.small))
          }
        }
      }
    }
    .sheet(item: $editingProfile) { profile in
      BackendProfileEditorSheet(profile: profile)
        .environment(appState)
        .environment(notifications)
        .environment(\.locale, preferences.effectiveLocale)
    }
    .sheet(item: $pendingDeletion) { profile in
      SubStoreConfirmSheet.destructive(
        title: L10n.tr("删除后端"),
        subject: SubStoreConfirmSheet.Subject(
          icon: profile.usesInsecureHTTP ? "network" : "server.rack",
          name: profile.name,
          meta: AppState.redactedHostSummary(for: profile.baseURL)
        ),
        reason: L10n.tr("仅删除本机保存的连接与钥匙串凭据，不影响远端服务器数据。"),
        confirmTitle: L10n.tr("确认删除")
      ) {
        appState.removeBackend(profile, notifications: notifications)
      }
      .environment(\.locale, preferences.effectiveLocale)
    }
    .sheet(isPresented: $showsAddBackendSheet) {
      ConnectionSetupView(mode: .addBackend)
        .environment(preferences)
        .environment(\.locale, preferences.effectiveLocale)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 520, idealHeight: 560)
    }
  }

  private func backendRow(_ profile: BackendProfile) -> some View {
    let isCurrent = appState.currentProfile?.id == profile.id
    let isSwitchingTarget = appState.switchingProfileID == profile.id
    let isProbing = probingProfileIDs.contains(profile.id)
    let report = probeReports[profile.id]
    let redactedAddress = AppState.redactedHostSummary(for: profile.baseURL)
    let isHighlighted = searchResult.matchesItem("backends.list")

    return HStack(spacing: 12) {
      Button {
        if !isCurrent {
          appState.switchBackend(to: profile, notifications: notifications)
        }
      } label: {
        HStack(spacing: 10) {
          SubStoreTile(
            systemImage: profile.usesInsecureHTTP ? "network" : "server.rack",
            tone: isCurrent ? .blue : .neutral,
            size: .small
          )

          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
              Text(verbatim: profile.name)
                .font(SubStoreTypography.scaled(13.5, .medium, relativeTo: .body))
                .foregroundStyle(SubStorePalette.ink)
                .lineLimit(1)

              if isSwitchingTarget {
                StatusPill(L10n.tr("切换中"), tone: .warn)
              } else if isCurrent {
                StatusPill(L10n.tr("当前"), tone: .ok)
              }

              KindTag(verbatim: profile.usesInsecureHTTP ? "HTTP" : "HTTPS")

              if let report {
                probeBadge(for: report)
              }
            }

            Text(verbatim: redactedAddress)
              .font(SubStoreTypography.scaled(12, .regular, relativeTo: .footnote))
              .foregroundStyle(SubStorePalette.ink3)
              .lineLimit(1)
              .truncationMode(.middle)
          }

          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      HStack(spacing: 4) {
        MacChromeIconButton(
          systemImage: "bolt.horizontal.circle",
          help: L10n.tr("测试连通性"),
          accessibilityLabel: L10n.tr("测试 %@ 连通性", profile.name),
          isLoading: isProbing
        ) {
          runProbe(for: profile)
        }
        .disabled(isProbing)

        MacChromeIconButton(
          systemImage: "doc.on.doc",
          help: L10n.tr("复制脱敏地址"),
          accessibilityLabel: L10n.tr("复制 %@ 脱敏地址", profile.name)
        ) {
          ClipboardService.copy(redactedAddress)
          notifications.show(
            title: L10n.tr("已复制脱敏地址（%@）", redactedAddress),
            kind: .success,
            channel: "backend.copy"
          )
        }

        MacChromeIconButton(
          systemImage: "slider.horizontal.3",
          help: L10n.tr("编辑后端与 Magic Path"),
          accessibilityLabel: L10n.tr("编辑 %@", profile.name)
        ) {
          editingProfile = profile
        }

        MacChromeIconButton(
          systemImage: "trash",
          help: L10n.tr("删除后端"),
          accessibilityLabel: L10n.tr("删除 %@", profile.name),
          tint: SubStorePalette.danger
        ) {
          pendingDeletion = profile
        }
      }
      .fixedSize()
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(isHighlighted ? SubStorePalette.controlTint : Color.clear)
    .overlay(alignment: .leading) {
      if isHighlighted {
        Rectangle()
          .fill(SubStorePalette.control)
          .frame(width: 2.5)
      }
    }
  }

  @ViewBuilder
  private func probeBadge(for report: BackendProbeReport) -> some View {
    switch report.result {
    case .succeeded(let env):
      let version = env.version.map { " v\($0)" } ?? ""
      StatusPill(
        Text(verbatim: "\(env.backend)\(version) · \(report.latencyMilliseconds)ms"),
        tone: report.latencyMilliseconds < 300 ? .ok : .warn
      )
    case .failed:
      StatusPill(L10n.tr("不可达"), tone: .bad)
    }
  }

  private func runProbe(for profile: BackendProfile) {
    guard !probingProfileIDs.contains(profile.id) else { return }
    probingProfileIDs.insert(profile.id)
    Task { @MainActor in
      let report = await appState.testBackendDetailed(profile)
      probingProfileIDs.remove(profile.id)
      probeReports[profile.id] = report
      switch report.result {
      case .succeeded(let env):
        let version = env.version.map { " v\($0)" } ?? ""
        notifications.show(
          title: L10n.tr(
            "%@ 连接正常（%@%@，%lld ms）",
            profile.name,
            env.backend,
            version,
            report.latencyMilliseconds
          ),
          kind: .success,
          channel: "backend.probe"
        )
      case .failed(let message):
        notifications.show(
          title: L10n.tr("%@ 连接失败：%@", profile.name, message),
          kind: .error,
          channel: "backend.probe"
        )
      }
    }
  }

  private func refreshCurrentBackendCache() {
    notifications.show(
      title: L10n.tr("正在刷新后端缓存…"),
      kind: .progress,
      channel: "backend.cache"
    )
    Task { @MainActor in
      do {
        try await appState.refreshBackendCache()
        syncBus.notifyAllChanged()
        notifications.show(
          title: L10n.tr("后端缓存已刷新"),
          kind: .success,
          channel: "backend.cache"
        )
      } catch {
        notifications.show(
          title: L10n.tr("刷新缓存失败：%@", error.localizedDescription),
          kind: .error,
          channel: "backend.cache"
        )
      }
    }
  }
}

// MARK: - 7. 关于设置页

struct MacAboutSettingsPane: View {
  @Environment(\.openURL) private var openURL
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(AppTabStores.self) private var tabStores
  @Environment(AppUpdateService.self) private var updateService

  let searchResult: MacSettingsSearchResult
  var onSelectSection: ((MacSettingsSection) -> Void)?

  @State private var showsGitHubTokenSheet = false

  private var versionLineText: String {
    L10n.tr("版本 %@ · %@", updateService.currentVersion, AppUpdateService.systemPlatformSummary)
  }

  var body: some View {
    @Bindable var bindableUpdate = updateService

    VStack(alignment: .leading, spacing: 20) {
      MacSettingsPageHeader(
        title: MacSettingsSection.about.title,
        subtitle: MacSettingsSection.about.subtitle
      )

      // 1. 顶部品牌卡（对标 Kettu 关于页）
      MacSettingsGroup {
        HStack(spacing: 14) {
          SubStoreBrandIconView(
            size: 52,
            cornerRadius: 12,
            respectsBrandFollowSetting: true,
            showsBorder: true
          )

          VStack(alignment: .leading, spacing: 3) {
            Text("Sub-Store")
              .font(SubStoreTypography.scaled(16, .semibold, relativeTo: .headline))
              .foregroundStyle(SubStorePalette.ink)

            Text(L10n.tr("原生 macOS 订阅管理与节点分流桌面客户端"))
              .font(SubStoreTypography.scaled(12.5, .regular, relativeTo: .footnote))
              .foregroundStyle(SubStorePalette.ink2)

            Text(verbatim: versionLineText)
              .font(SubStoreTypography.scaled(11.5, .regular, relativeTo: .caption))
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.ink3)
          }

          Spacer(minLength: 8)

          HStack(spacing: 8) {
            Button {
              openExternal(AppUpdateService.repositoryURL.absoluteString)
            } label: {
              Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .buttonStyle(.secondary(.small))

            Button {
              openExternal("https://github.com/sub-store-org/Sub-Store/wiki")
            } label: {
              Label(L10n.tr("部署指南"), systemImage: "book")
            }
            .buttonStyle(.secondary(.small))
          }
          .fixedSize(horizontal: true, vertical: false)
          .layoutPriority(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
          searchResult.matchesItem("about.version") ? SubStorePalette.controlTint : Color.clear
        )
        .overlay(alignment: .leading) {
          if searchResult.matchesItem("about.version") {
            Rectangle()
              .fill(SubStorePalette.control)
              .frame(width: 2.5)
          }
        }
      }

      // 2. 独立「更新」分组卡
      MacSettingsGroup(L10n.tr("更新")) {
        MacSettingsRow(
          id: "about.update",
          title: updateService.statusHeadline,
          description: updateService.statusSubtitle(),
          highlighted: searchResult.matchesItem("about.update")
        ) {
          HStack(spacing: 8) {
            Button(L10n.tr("更新内容")) {
              updateService.presentUpdateSheet()
            }
            .buttonStyle(.secondary(.small))
            .accessibilityIdentifier("查看更新内容按钮")

            if updateService.hasAvailableUpdate {
              Button {
                updateService.presentUpdateSheet()
              } label: {
                Label(L10n.tr("立即更新"), systemImage: "arrow.down.circle")
              }
              .buttonStyle(.primary(.small))
              .accessibilityIdentifier("立即更新按钮")

              MacChromeIconButton(
                systemImage: "arrow.clockwise",
                help: L10n.tr("重新检查更新"),
                accessibilityLabel: L10n.tr("重新检查更新"),
                isLoading: updateService.isChecking
              ) {
                triggerManualUpdateCheck()
              }
            } else {
              Button {
                triggerManualUpdateCheck()
              } label: {
                if updateService.isChecking {
                  HStack(spacing: 5) {
                    ProgressView()
                      .controlSize(.small)
                      .scaleEffect(0.75)
                    Text(L10n.tr("检查中…"))
                  }
                } else {
                  Text(L10n.tr("检查更新"))
                }
              }
              .buttonStyle(.secondary(.small))
              .disabled(updateService.isChecking)
              .accessibilityIdentifier("检查更新按钮")
            }
          }
        }

        MacSettingsRow(
          id: "about.autoUpdate",
          title: L10n.tr("自动更新"),
          description: L10n.tr("新版本何时检查并提示"),
          highlighted: searchResult.matchesItem("about.autoUpdate")
        ) {
          SubStoreMenuSelect(
            selection: $bindableUpdate.autoUpdateMode,
            options: AppAutoUpdateMode.allCases,
            minWidth: 152,
            label: \.title
          )
          .accessibilityIdentifier("自动更新模式选择")
        }

        MacSettingsRow(
          id: "about.githubToken",
          title: L10n.tr("GitHub API 令牌"),
          description: updateService.tokenStatusSummary,
          highlighted: searchResult.matchesItem("about.githubToken")
        ) {
          Button(L10n.tr("配置…")) {
            showsGitHubTokenSheet = true
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("配置GitHub令牌按钮")
        }

        MacSettingsRow(
          title: L10n.tr("更新来源"),
          description: L10n.tr("从 GitHub Releases (%@) 获取正式版本", AppUpdateService.repositorySlug)
        ) {
          Button {
            openExternal(AppUpdateService.releasesPageURL.absoluteString)
          } label: {
            Label("Releases", systemImage: "arrow.up.right")
          }
          .buttonStyle(.secondary(.small))
        }
      }

      MacSettingsGroup(
        L10n.tr("后端环境与诊断"),
        footnote: L10n.tr("诊断摘要自动剔除后端地址、Magic Path、Token、私钥、节点正文与设备标识。")
      ) {
        MacSettingsRow(
          id: "about.diagnostics",
          title: L10n.tr("当前连接后端"),
          description: appState.backendSummarySubtitle,
          highlighted: searchResult.matchesItem("about.diagnostics")
        ) {
          Text(verbatim: appState.backendDisplayTitle)
            .font(SubStoreTypography.scaled(13, .medium, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink2)
        }

        MacSettingsRow(
          title: L10n.tr("运行环境与版本"),
          description: L10n.tr("后端运行时及探测到的服务端版本号")
        ) {
          Text(verbatim: appState.backendEnvironmentSummary)
            .font(SubStoreTypography.scaled(13, .regular, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.ink2)
        }

        MacSettingsRow(
          title: L10n.tr("后端特性探测"),
          description: L10n.tr("归档回收站、公开分享与标签集中管理接口能力状态")
        ) {
          HStack(spacing: 6) {
            StatusPill(
              appState.environment?.supportsArchive == true ? L10n.tr("归档已支持") : L10n.tr("归档未探测"),
              tone: appState.environment?.supportsArchive == true ? .ok : .neutral
            )
            StatusPill(
              appState.environment?.supportsShare == true ? L10n.tr("分享已支持") : L10n.tr("分享未探测"),
              tone: appState.environment?.supportsShare == true ? .ok : .neutral
            )
            StatusPill(
              appState.environment?.supportsTags == true ? L10n.tr("标签已支持") : L10n.tr("标签兼容"),
              tone: appState.environment?.supportsTags == true ? .ok : .neutral
            )
          }
        }

        MacSettingsRow(
          title: L10n.tr("脱敏诊断报告"),
          description: L10n.tr("排查问题时可一键复制或导出安全脱敏后的环境摘要")
        ) {
          HStack(spacing: 6) {
            Button {
              ClipboardService.copy(AppDiagnostics.report(appState: appState))
              notifications.show(
                title: L10n.tr("已复制脱敏诊断摘要"),
                kind: .success,
                channel: "settings.diagnostics"
              )
            } label: {
              Label(L10n.tr("复制摘要"), systemImage: "doc.on.doc")
            }
            .buttonStyle(.secondary(.small))

            Button {
              exportDiagnostics()
            } label: {
              Label(L10n.tr("导出文件…"), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.secondary(.small))
          }
        }
      }

      MacSettingsGroup(
        L10n.tr("项目与合规"),
        footnote: L10n.tr(
          "非官方社区客户端声明：所有网络请求仅直接发往用户自建的后端实例，敏感连接与凭据仅加密保存在本机 macOS 钥匙串，不含任何行为追踪或第三方分析 SDK。"
        )
      ) {
        MacSettingsRow(
          id: "about.compliance",
          title: L10n.tr("开源协议"),
          description: "GNU General Public License v3.0 (GPL-3.0)",
          highlighted: searchResult.matchesItem("about.compliance")
        ) {
          StatusPill("GPL-3.0", tone: .blue)
        }

        MacSettingsRow(
          title: L10n.tr("客户端架构与隐私"),
          description: L10n.tr("macOS 15.0+ · Swift 6.0 严格并发 · 纯 Apple 系统框架")
        ) {
          Text(L10n.tr("零追踪"))
            .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
            .foregroundStyle(SubStorePalette.success)
        }

        aboutLinkRow(
          title: L10n.tr("Sub-Store 前端源码"),
          description: "sub-store-org/Sub-Store-Front-End",
          url: "https://github.com/sub-store-org/Sub-Store-Front-End"
        )

        aboutLinkRow(
          title: L10n.tr("Telegram 社区"),
          description: L10n.tr("加入上游社区获取最新使用技巧与版本动态"),
          url: "https://telegram.me/cool_scripts"
        )
      }
    }
    .sheet(isPresented: $showsGitHubTokenSheet) {
      AppGitHubTokenSettingsSheet(
        onOpenSyncSettings: {
          if let onSelectSection {
            onSelectSection(.syncBackup)
          } else {
            coordinator.openSettings(sectionID: MacSettingsSection.syncBackup.rawValue)
          }
        }
      )
      .environment(appState)
      .environment(preferences)
      .environment(coordinator)
      .environment(notifications)
      .environment(tabStores)
      .environment(updateService)
      .environment(\.locale, preferences.effectiveLocale)
    }
  }

  private func triggerManualUpdateCheck() {
    Task { @MainActor in
      let state = await updateService.checkForUpdates(manual: true)
      if case .failed = state,
        updateService.lastFailureDetail?.isActionableAuthOrRateLimit == true
      {
        updateService.presentUpdateSheet()
      }
    }
  }

  private func aboutLinkRow(title: String, description: String, url: String) -> some View {
    MacSettingsRow(title: title, description: description) {
      Button {
        openExternal(url)
      } label: {
        Label(L10n.tr("打开"), systemImage: "arrow.up.right")
      }
      .buttonStyle(.secondary(.small))
    }
  }

  private func openExternal(_ urlString: String) {
    if let target = URL(string: urlString) {
      openURL(target)
    }
  }

  private func exportDiagnostics() {
    let report = AppDiagnostics.report(appState: appState)
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.plainText]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "sub-store-mac-diagnostics.txt"
    panel.title = L10n.tr("导出脱敏诊断摘要")
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try Data(report.utf8).write(to: destination, options: .atomic)
      notifications.show(
        title: L10n.tr("已导出诊断摘要至 %@", destination.lastPathComponent),
        kind: .success,
        channel: "settings.diagnostics"
      )
    } catch {
      notifications.show(
        title: L10n.tr("导出诊断失败：%@", error.localizedDescription),
        kind: .error,
        channel: "settings.diagnostics"
      )
    }
  }
}
