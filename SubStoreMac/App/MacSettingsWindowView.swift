import SwiftUI

/// macOS 独立 `Settings` 窗口（`Cmd+,`）：
/// 采用原生 4 分栏 `TabView`（常规与外观、后端管理、同步与备份、关于），
/// 支持深浅外观与三语切换即时生效（配合 `WindowCrossFade` 平滑过渡）。
struct MacSettingsWindowView: View {
  enum Tab: Hashable {
    case general
    case backends
    case syncBackup
    case about
  }

  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  @State private var selectedTab: Tab = .general

  var body: some View {
    ZStack(alignment: .bottom) {
      TabView(selection: $selectedTab) {
        GeneralAppearanceSettingsTab()
          .tabItem {
            Label("常规与外观", systemImage: "paintbrush")
          }
          .tag(Tab.general)

        BackendManagementView(presentedInSheet: false)
          .tabItem {
            Label("后端管理", systemImage: "server.rack")
          }
          .tag(Tab.backends)

        SyncBackupSettingsTab()
          .tabItem {
            Label("同步与备份", systemImage: "icloud.and.arrow.up")
          }
          .tag(Tab.syncBackup)

        AboutSettingsTab()
          .tabItem {
            Label("关于", systemImage: "info.circle")
          }
          .tag(Tab.about)
      }
      .frame(width: 660, height: 500)

      SubStoreToastHost(bottomPadding: 14)
    }
    .tint(SubStorePalette.control)
  }
}

// MARK: - 1. 常规与外观

private struct GeneralAppearanceSettingsTab: View {
  @Environment(AppPreferences.self) private var preferences
  @Environment(AppNotificationCenter.self) private var notifications

  var body: some View {
    @Bindable var bindablePreferences = preferences

    let appearanceBinding = Binding<AppPreferences.Appearance>(
      get: { preferences.appearance },
      set: { newValue in
        guard preferences.appearance != newValue else { return }
        WindowCrossFade.perform {
          preferences.appearance = newValue
        }
      }
    )

    let languageBinding = Binding<AppPreferences.Language>(
      get: { preferences.language },
      set: { newValue in
        guard preferences.language != newValue else { return }
        WindowCrossFade.perform {
          preferences.language = newValue
        }
      }
    )

    Form {
      Section {
        Picker("外观模式", selection: appearanceBinding) {
          ForEach(AppPreferences.Appearance.allCases) { item in
            Text(verbatim: item.title).tag(item)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("设置外观选择")

        Picker("应用语言", selection: languageBinding) {
          ForEach(AppPreferences.Language.allCases) { item in
            Text(verbatim: item.title).tag(item)
          }
        }
        .accessibilityIdentifier("设置语言选择")
      } header: {
        Text("外观与语言")
      } footer: {
        Text("外观模式与简体中文 / English / Русский 界面语言切换后即时生效，无需重启应用。")
      }

      Section {
        Picker("流量配额展示", selection: $bindablePreferences.quotaDisplayMode) {
          ForEach(AppPreferences.QuotaDisplayMode.allCases) { mode in
            Text(verbatim: mode.title).tag(mode)
          }
        }

        Toggle("显示订阅自定义图标", isOn: $bindablePreferences.showResourceIcons)
          .toggleStyle(.soft)

        Toggle("保留图标原始彩色", isOn: $bindablePreferences.defaultResourceIconColor)
          .toggleStyle(.soft)
          .disabled(!preferences.showResourceIcons)
      } header: {
        Text("订阅列表视觉")
      }

      Section {
        Toggle("导出默认关闭缓存 (noCache)", isOn: $bindablePreferences.exportNoCache)
          .toggleStyle(.soft)
        Toggle("导出默认包含不支持协议", isOn: $bindablePreferences.exportIncludeUnsupportedProxy)
          .toggleStyle(.soft)
        Toggle("导出默认格式化 YAML", isOn: $bindablePreferences.exportPrettyYaml)
          .toggleStyle(.soft)
        Toggle("导出默认隐藏流量信息", isOn: $bindablePreferences.exportNoFlow)
          .toggleStyle(.soft)
      } header: {
        Text("默认导出参数")
      }

      Section {
        HStack {
          Text("恢复外观与列表显示为默认值")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink2)
          Spacer()
          Button("恢复默认") {
            WindowCrossFade.perform {
              preferences.resetInterfacePreferences()
            }
            notifications.show(
              title: "已恢复默认界面偏好",
              kind: .success,
              channel: "settings.reset"
            )
          }
          .buttonStyle(.secondary(.small))
        }
      }
    }
    .deskForm(.compact, bottomMargin: 24)
  }
}

// MARK: - 3. 同步与备份（Phase 4 规划框架）

private struct SyncBackupSettingsTab: View {
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  var body: some View {
    Form {
      Section {
        HStack(spacing: 12) {
          SubStoreTile(systemImage: "icloud.and.arrow.up", tone: .blue, size: .regular)
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text("云端同步（GitHub Gist / WebDAV）")
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
              StatusPill("Phase 4 规划", tone: .blue)
            }
            Text("将在 Phase 4 接入远端同步凭据管理、一键上传/拉取配置与冲突校验。")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
        }
        .padding(.vertical, 4)

        HStack(spacing: 12) {
          SubStoreTile(systemImage: "externaldrive.badge.checkmark", tone: .violet, size: .regular)
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text("本地快照备份与恢复")
                .font(SubStoreTypography.rowTitle)
                .foregroundStyle(SubStorePalette.ink)
              StatusPill("Phase 4 规划", tone: .violet)
            }
            Text("支持导出完整 Sub-Store JSON 快照或从本地备份文件一键恢复。")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
        }
        .padding(.vertical, 4)
      } header: {
        Text("同步与备份能力")
      }

      Section {
        LabeledContent("当前连接后端") {
          Text(verbatim: appState.backendDisplayTitle)
        }
        LabeledContent("运行环境") {
          Text(verbatim: appState.backendEnvironmentSummary)
        }
        LabeledContent("归档回收站能力") {
          StatusPill(
            appState.environment?.supportsArchive == true ? "已启用" : "未探测",
            tone: appState.environment?.supportsArchive == true ? .ok : .neutral
          )
        }
        LabeledContent("公开分享能力") {
          StatusPill(
            appState.environment?.supportsShare == true ? "已启用" : "未探测",
            tone: appState.environment?.supportsShare == true ? .ok : .neutral
          )
        }
      } header: {
        Text("当前后端状态摘要")
      } footer: {
        Text("完整备份与云端同步交互将在 Phase 4 补齐，当前可直接在订阅工作台导入/导出 JSON 定义。")
      }
    }
    .deskForm(.compact, bottomMargin: 24)
  }
}

// MARK: - 4. 关于

private struct AboutSettingsTab: View {
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  private var appVersionText: String {
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    return "v\(version) (\(build))"
  }

  var body: some View {
    Form {
      Section {
        HStack(spacing: 14) {
          if let brandImage = NSImage(named: NSImage.Name("BrandAppIcon")) {
            Image(nsImage: brandImage)
              .resizable()
              .scaledToFit()
              .frame(width: 56, height: 56)
              .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                  .strokeBorder(
                    SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
              }
          } else {
            SubStoreTile(systemImage: "rectangle.stack.fill", tone: .blue, size: .large)
          }

          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
              Text("Sub-Store for macOS")
                .font(SubStoreTypography.navTitle)
                .foregroundStyle(SubStorePalette.ink)
              KindTag(verbatim: appVersionText)
            }
            Text("原生 SwiftUI + AppKit 桌面管理客户端，零第三方依赖，严格保护后端凭据与隐私安全。")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
        }
        .padding(.vertical, 6)
      }

      Section {
        LabeledContent("系统平台") {
          Text("macOS 15+ · Swift 6.0")
        }
        LabeledContent("当前后端") {
          Text(verbatim: "\(appState.backendDisplayTitle) (\(appState.backendEnvironmentSummary))")
        }
        HStack {
          Text("脱敏诊断报告")
            .foregroundStyle(SubStorePalette.ink)
          Spacer()
          Button {
            ClipboardService.copy(AppDiagnostics.report(appState: appState))
            notifications.show(
              title: "已复制脱敏诊断摘要",
              kind: .success,
              channel: "settings.diagnostics"
            )
          } label: {
            Label("复制诊断摘要", systemImage: "doc.on.doc")
          }
          .buttonStyle(.secondary(.small))
        }
      } header: {
        Text("诊断与合规")
      } footer: {
        Text("诊断摘要自动剔除后端地址、Magic Path、Token、私钥及节点内容。所有敏感连接均加密存储于 macOS 钥匙串。")
      }

      Section("项目与文档") {
        if let repoURL = URL(string: "https://github.com/sub-store-org/Sub-Store") {
          Link(destination: repoURL) {
            HStack {
              Label("Sub-Store 官方仓库", systemImage: "safari")
              Spacer()
              Image(systemName: "arrow.up.right")
                .font(SubStoreTypography.icon(12, .semibold))
                .foregroundStyle(SubStorePalette.faint)
            }
          }
        }
      }
    }
    .deskForm(.compact, bottomMargin: 24)
  }
}
