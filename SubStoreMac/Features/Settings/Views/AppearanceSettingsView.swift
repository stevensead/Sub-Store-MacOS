import SwiftUI

/// macOS 常规与外观设置页：
/// - 支持外观模式与三语即时无闪烁切换（`WindowCrossFade.perform`）；
/// - 完整覆盖订阅流量配额展示、图标显示/原色/填充模式、默认导出参数与后端共享策略；
/// - 内置「Web 端同步偏好」独立弹层入口，以及本地偏好重置 / 清空后端全部数据二次确认。
struct AppearanceSettingsView: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let store: SettingsStore

  private enum ActiveSheet: Identifiable {
    case webPreferences
    case imageFitHelp
    case confirmLocalClear
    case confirmBackendClear

    var id: Self { self }
  }

  @State private var draft = SettingsDraft()
  @State private var activeSheet: ActiveSheet?

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  var body: some View {
    @Bindable var bindablePreferences = preferences

    let appearanceBinding = Binding<AppPreferences.Appearance>(
      get: { preferences.appearance },
      set: { next in
        guard next != preferences.appearance else { return }
        WindowCrossFade.perform {
          preferences.appearance = next
        }
      }
    )

    let languageBinding = Binding<AppPreferences.Language>(
      get: { preferences.language },
      set: { next in
        guard next != preferences.language else { return }
        WindowCrossFade.perform {
          preferences.language = next
        }
      }
    )

    ZStack {
      if store.loadState == .loading {
        ScrollView(.vertical) {
          MacSettingsSkeletonView(
            groupRowCounts: [2, 3, 2],
            showsFooter: false,
            accessibilityLabelText: "正在加载外观与通用配置"
          )
          .padding(20)
        }
        .scrollDisabled(true)
        .background(SubStorePalette.desk)
        .transition(.opacity)
      } else {
        Form {
          Section {
            Picker("外观模式", selection: appearanceBinding) {
              ForEach(AppPreferences.Appearance.allCases) { item in
                Text(verbatim: item.title).tag(item)
              }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("设置外观选择")

            if AppPreferences.isSimplifiedChineseTransitionLocked {
              SubStoreMenuSelectRow(
                "应用语言",
                selection: .constant(AppPreferences.Language.simplifiedChinese),
                options: [AppPreferences.Language.simplifiedChinese],
                optionLabel: \.title
              )
              .disabled(true)
              .help("当前仅支持简体中文，更多语言正在完善中")
              .accessibilityIdentifier("设置语言选择")
            } else {
              SubStoreMenuSelectRow(
                "应用语言",
                selection: languageBinding,
                options: AppPreferences.Language.allCases,
                optionLabel: \.title
              )
              .accessibilityIdentifier("设置语言选择")
            }
          } header: {
            Text("外观与语言")
          } footer: {
            Text(
              AppPreferences.isSimplifiedChineseTransitionLocked
                ? "外观模式切换后即时生效；当前仅支持简体中文，更多语言正在完善中。"
                : "外观模式与简体中文 / English / Русский 界面语言切换后即时生效，无需重启应用。"
            )
          }

          Section {
            SubStoreMenuSelectRow(
              "订阅流量配额展示",
              selection: $bindablePreferences.quotaDisplayMode,
              options: AppPreferences.QuotaDisplayMode.allCases,
              optionLabel: \.title
            )
            .accessibilityIdentifier("订阅流量配额显示")

            Toggle(
              "显示资源自定义图标",
              isOn: Binding(
                get: { preferences.showResourceIcons },
                set: { value in
                  preferences.showResourceIcons = value
                  draft.isShowIcon = value
                }
              )
            )
            .toggleStyle(.soft)

            Toggle(
              "自定义图标保留原色",
              isOn: Binding(
                get: { preferences.defaultResourceIconColor },
                set: { value in
                  preferences.defaultResourceIconColor = value
                  draft.isIconColor = value
                }
              )
            )
            .toggleStyle(.soft)
            .disabled(!preferences.showResourceIcons)

            SubStoreMenuSelectRow(
              "默认图标填充模式",
              selection: Binding(
                get: { preferences.defaultResourceIconFit },
                set: { value in
                  preferences.defaultResourceIconFit = value
                  draft.iconFit = value
                }
              ),
              options: ImageFitMode.allCases,
              optionLabel: \.title
            )
            .accessibilityIdentifier("图标填充模式选择")

            Button {
              activeSheet = .imageFitHelp
            } label: {
              FormChevronRow {
                Text("图标填充模式说明")
                  .foregroundStyle(SubStorePalette.ink)
              }
            }
            .buttonStyle(.plain)

            Toggle(
              "隐藏订阅官网快捷入口",
              isOn: Binding(
                get: { preferences.hideSubscriptionHomepageButton },
                set: { value in
                  preferences.hideSubscriptionHomepageButton = value
                  draft.hidePublicLinkActionButton = value
                }
              )
            )
            .toggleStyle(.soft)
          } header: {
            Text("本机显示与图标")
          }

          Section {
            Toggle("导出默认关闭缓存 (noCache)", isOn: $bindablePreferences.exportNoCache)
              .toggleStyle(.soft)
            Toggle(
              "导出默认包含不支持协议",
              isOn: $bindablePreferences.exportIncludeUnsupportedProxy
            )
            .toggleStyle(.soft)
            Toggle("导出默认格式化 YAML", isOn: $bindablePreferences.exportPrettyYaml)
              .toggleStyle(.soft)
            Toggle("导出默认隐藏流量信息", isOn: $bindablePreferences.exportNoFlow)
              .toggleStyle(.soft)
          } header: {
            Text("默认导出参数")
          }

          Section {
            Toggle("无效分享返回假节点", isOn: $draft.invalidShareFakeNode)
              .toggleStyle(.soft)

            Button {
              activeSheet = .webPreferences
            } label: {
              FormChevronRow {
                Label("Web 前端同步偏好…", systemImage: "globe")
              }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("Web端同步偏好入口")
          } header: {
            Text("后端共享策略与跨端偏好")
          } footer: {
            Text("当分享链接过期或次数耗尽时可返回占位假节点；点击底部按钮可将图标与分享策略同步到后端。")
          }

          Section("数据清理") {
            HStack {
              Text("恢复本机外观、语言与图标偏好为默认值")
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink2)
              Spacer()
              Button("恢复默认偏好") {
                activeSheet = .confirmLocalClear
              }
              .buttonStyle(.secondary(.small))
            }

            HStack {
              Text("清空当前后端全部订阅、文件、产物、分享与归档")
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.danger)
              Spacer()
              Button("清空后端数据…", role: .destructive) {
                activeSheet = .confirmBackendClear
              }
              .buttonStyle(.danger(.small))
            }
          }
        }
        .deskForm(.compact, bottomMargin: 28)
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text("本机外观切换即时生效，远端配置需点击同步保存")
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Button {
          Task {
            if await store.saveAppearance(draft) {
              preferences.applyRemoteAppearance(draft)
            }
          }
        } label: {
          if isSubmitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label("同步至后端设置", systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(isSubmitting)
        .accessibilityIdentifier("保存外观偏好")
      }
    }
    .sheet(item: $activeSheet) { sheet in
      Group {
        switch sheet {
        case .webPreferences:
          WebPreferencesSettingsView(store: store, draft: $draft)
            .environment(preferences)
        case .imageFitHelp:
          imageFitHelpSheet
        case .confirmLocalClear:
          SubStoreConfirmSheet.destructive(
            title: "清理本地界面偏好",
            headingIcon: "paintbrush.fill",
            subject: SubStoreConfirmSheet.Subject(
              icon: "paintbrush",
              name: "本地界面偏好",
              meta: "外观、语言与图标显示设置"
            ),
            reason: "将恢复系统外观、语言与图标显示设置，不会删除后端连接、资源或钥匙串数据。",
            confirmTitle: "恢复默认",
            confirmIcon: "arrow.counterclockwise"
          ) {
            WindowCrossFade.perform {
              preferences.resetInterfacePreferences()
            }
            notifications.show(
              title: "本地界面偏好已重置",
              kind: .success,
              channel: "settings.local.reset"
            )
          }
        case .confirmBackendClear:
          SubStoreConfirmSheet.destructive(
            title: "永久清空后端全部数据",
            headingIcon: "exclamationmark.triangle.fill",
            subject: SubStoreConfirmSheet.Subject(
              icon: "externaldrive.badge.xmark",
              name: "当前后端全部数据",
              meta: "订阅、文件、Artifact、分享、归档与设置"
            ),
            reason: "订阅、文件、Artifact、分享、归档和设置都将被清空且无法撤销。建议先在「同步与备份」导出完整本地备份。",
            confirmTitle: "清空全部数据"
          ) {
            Task {
              if await store.clearBackendData() {
                syncBus.notifyAllChanged()
              }
            }
          }
        }
      }
      .environment(\.locale, preferences.effectiveLocale)
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }

  private var imageFitHelpSheet: some View {
    let items: [(String, String)] = [
      ("完整显示（contain）", "保持原始宽高比完整展示，不裁切图标边缘"),
      ("裁切填满（cover）", "保持比例填满容器，可能裁切超出部分"),
      ("拉伸填满（fill）", "铺满容器区域，不强制保持原始宽高比"),
      ("原始尺寸（none）", "按原图像素居中展示，不做缩放"),
      ("仅缩小（scale-down）", "仅当原图超出容器尺寸时等比缩小"),
    ]

    return VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("图标填充模式说明")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("决定自定义资源图标在列表容器中的缩放策略")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button("完成") {
          activeSheet = nil
        }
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
    .frame(minWidth: 440, idealWidth: 480, minHeight: 400, idealHeight: 440)
  }
}
