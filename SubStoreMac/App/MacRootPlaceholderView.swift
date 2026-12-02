import SwiftUI

/// Phase 1 最小可运行 macOS 双栏占位壳：
/// 完整挂载侧边栏 8 个业务分区、全局状态、设计系统自检摘要与嵌入式代码编辑器，供 Phase 2 逐模块替换为正式视图。
struct MacRootPlaceholderView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppPreferences.self) private var preferences
  @Environment(NavigationCoordinator.self) private var coordinator
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(\.openSettings) private var openSettings

  @State private var sampleSwitchOn = true
  @State private var sampleCodeLanguage = SubStoreCodeLanguage.yaml
  @State private var sampleCode = """
    # Sub-Store macOS Phase 1 自检样例
    proxies:
      - name: "香港 01"
        type: vless
        port: 443
        udp: true
    """

  var body: some View {
    @Bindable var bindableCoordinator = coordinator

    ZStack(alignment: .bottom) {
      NavigationSplitView {
        List(selection: $bindableCoordinator.selectedSection) {
          ForEach(AppSidebarGroup.allCases) { group in
            Section(group.title) {
              ForEach(group.sections) { section in
                Label(section.title, systemImage: section.systemImage)
                  .tag(section)
              }
            }
          }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 260)
        .safeAreaInset(edge: .bottom, spacing: 0) {
          sidebarStatusFooter
        }
      } detail: {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            sectionOverviewCard
            designSystemCheckCard
            codeEditorCheckCard
          }
          .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SubStorePalette.desk)
        .navigationTitle(coordinator.selectedSection.title)
        .toolbar {
          ToolbarItem(placement: .automatic) {
            Button {
              notifications.show(
                title: "已复制诊断摘要",
                kind: .success,
                channel: "phase1.diagnostics"
              )
              ClipboardService.copy(AppDiagnostics.report(appState: appState))
            } label: {
              Label("复制诊断", systemImage: "doc.on.doc")
            }
          }
          ToolbarItem(placement: .automatic) {
            Button {
              openSettings()
            } label: {
              Label("设置", systemImage: "gearshape")
            }
          }
        }
      }

      SubStoreToastHost()
    }
    .onChange(of: coordinator.settingsRequestCount) { _, _ in
      openSettings()
    }
  }

  private var sidebarStatusFooter: some View {
    HStack(spacing: 8) {
      Circle()
        .fill(appState.backendStatusColor)
        .frame(width: 8, height: 8)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: appState.backendDisplayTitle)
          .font(SubStoreTypography.facts.weight(.medium))
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: appState.backendEnvironmentSummary)
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }
      Spacer(minLength: 4)
      StatusPill("Phase 1", tone: .blue)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(SubStorePalette.card.opacity(0.65))
    .overlay(alignment: .top) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  private var sectionOverviewCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        SubStoreTile(
          systemImage: coordinator.selectedSection.systemImage,
          tone: .blue,
          size: .regular
        )
        VStack(alignment: .leading, spacing: 2) {
          Text(coordinator.selectedSection.title)
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("Phase 1 工程底座与设计系统已就绪，Phase 2 将接入完整业务视图。")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink2)
        }
        Spacer()
        LimitRing(percent: 62, size: 22, showsPercentage: true)
      }

      HStack(spacing: 8) {
        StatusPill("macOS 15+", tone: .ok)
        StatusPill("Swift 6.0 严格并发", tone: .blue)
        KindTag(verbatim: "零第三方依赖")
        KindTag(verbatim: "8 侧边栏分区")
      }
    }
    .subStoreCard()
  }

  private var designSystemCheckCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("设计系统与客户端图标自检")
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Toggle("软开关样例", isOn: $sampleSwitchOn)
          .toggleStyle(.soft)
          .labelsHidden()
      }

      HStack(spacing: 8) {
        Button("主要操作") {
          notifications.show(title: "主按钮响应正常", kind: .success, channel: "phase1.check")
        }
        .buttonStyle(.primary(.small))

        Button("次要操作") {
          notifications.show(title: "次按钮响应正常", kind: .information, channel: "phase1.check")
        }
        .buttonStyle(.secondary(.small))

        Button("静默操作") {}
          .buttonStyle(.quiet(.small))

        Button("高危操作") {}
          .buttonStyle(.danger(.small))
      }

      SubStoreFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
        ForEach(ExportTarget.allCases) { target in
          HStack(spacing: 6) {
            ExportTargetIconView(target: target, size: 24, padding: 3)
            Text(verbatim: target.displayName)
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallTile, style: .continuous)
          )
        }
      }
    }
    .subStoreCard()
  }

  private var codeEditorCheckCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("AppKit 代码编辑器自检（NSTextView + 语法高亮 + 查找栏）")
        .font(SubStoreTypography.section)
        .foregroundStyle(SubStorePalette.ink3)

      SubStoreCodeEditorView(
        title: "配置样例",
        text: $sampleCode,
        language: $sampleCodeLanguage,
        embedded: true
      )
      .frame(height: 220)
      .clipShape(
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
    .subStoreCard()
  }
}

/// macOS 原生独立 Settings 窗口（`Cmd+,`）Phase 1 占位实现。
struct MacSettingsPlaceholderView: View {
  @Environment(AppPreferences.self) private var preferences

  var body: some View {
    @Bindable var bindablePreferences = preferences

    Form {
      Picker("外观", selection: $bindablePreferences.appearance) {
        ForEach(AppPreferences.Appearance.allCases) { item in
          Text(verbatim: item.title).tag(item)
        }
      }

      Picker("语言", selection: $bindablePreferences.language) {
        ForEach(AppPreferences.Language.allCases) { item in
          Text(verbatim: item.title).tag(item)
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 420, height: 180)
  }
}
