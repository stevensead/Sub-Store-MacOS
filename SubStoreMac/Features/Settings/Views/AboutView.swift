import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// macOS 关于与合规页：应用版本、后端运行环境诊断、GPL-3.0 协议、非官方社区客户端声明与隐私说明。
struct AboutView: View {
  @Environment(\.openURL) private var openURL
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
  }

  private var build: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
  }

  var body: some View {
    Form {
      Section {
        HStack(spacing: 16) {
          if let brandImage = NSImage(named: NSImage.Name("BrandAppIcon")) {
            Image(nsImage: brandImage)
              .resizable()
              .scaledToFit()
              .frame(width: 64, height: 64)
              .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                  .strokeBorder(
                    SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
              }
          } else {
            SubStoreTile(systemImage: "rectangle.stack.fill", tone: .blue, size: .xlarge)
          }

          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
              Text("Sub-Store for macOS")
                .font(SubStoreTypography.navTitle)
                .foregroundStyle(SubStorePalette.ink)
              KindTag(verbatim: "v\(version) (\(build))")
              StatusPill("GPL-3.0", tone: .blue)
            }
            Text("由社区独立开发的 Sub-Store 非官方原生 macOS 桌面客户端（SwiftUI + AppKit，零第三方运行时依赖）。")
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
          }
        }
        .padding(.vertical, 6)
      }

      Section {
        LabeledContent("当前连接后端") {
          Text(verbatim: appState.backendDisplayTitle)
        }
        LabeledContent("运行环境与版本") {
          Text(verbatim: appState.backendEnvironmentSummary)
        }
        LabeledContent("归档回收站能力") {
          StatusPill(
            appState.environment?.supportsArchive == true ? "已支持" : "未探测",
            tone: appState.environment?.supportsArchive == true ? .ok : .neutral
          )
        }
        LabeledContent("公开分享能力") {
          StatusPill(
            appState.environment?.supportsShare == true ? "已支持" : "未探测",
            tone: appState.environment?.supportsShare == true ? .ok : .neutral
          )
        }

        HStack(spacing: 10) {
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
            Label("复制摘要", systemImage: "doc.on.doc")
          }
          .buttonStyle(.secondary(.small))

          Button {
            exportDiagnostics()
          } label: {
            Label("导出文件…", systemImage: "square.and.arrow.down")
          }
          .buttonStyle(.secondary(.small))
        }
      } header: {
        Text("后端运行环境与诊断")
      } footer: {
        Text("诊断摘要自动剔除后端地址、Magic Path、Token、私钥、节点正文及设备标识。")
      }

      Section {
        LabeledContent("客户端架构", value: "macOS 15.0+ · Swift 6.0 严格并发")
        LabeledContent("第三方运行时依赖", value: "无（纯 Apple 系统框架）")
        LabeledContent("行为追踪 / 分析 SDK", value: "无")
        LabeledContent("开源协议", value: "GNU General Public License v3.0 (GPL-3.0)")
        Text(
          "非官方声明：本项目为社区独立开发的第三方客户端，与 Sub-Store 上游官方项目无隶属或背书关系。"
            + "所有网络请求仅直接发往用户自建的后端实例，敏感连接与凭据仅加密保存在本机 macOS 钥匙串。"
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(SubStorePalette.ink3)
      } header: {
        Text("隐私安全与开源合规")
      }

      Section("上游项目与社区") {
        externalLinkRow("Sub-Store 后端源码", url: "https://github.com/sub-store-org/Sub-Store")
        externalLinkRow(
          "Sub-Store 前端源码",
          url: "https://github.com/sub-store-org/Sub-Store-Front-End"
        )
        externalLinkRow("项目 Wiki 文档", url: "https://github.com/sub-store-org/Sub-Store/wiki")
        externalLinkRow("Telegram 社区", url: "https://telegram.me/cool_scripts")
      }
    }
    .deskForm(.compact, bottomMargin: 24)
  }

  private func externalLinkRow(_ title: LocalizedStringKey, url: String) -> some View {
    Button {
      if let target = URL(string: url) {
        openURL(target)
      }
    } label: {
      HStack {
        Text(title)
          .foregroundStyle(SubStorePalette.ink)
        Spacer()
        Image(systemName: "arrow.up.right")
          .font(SubStoreTypography.icon(12, .semibold))
          .foregroundStyle(SubStorePalette.faint)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func exportDiagnostics() {
    let report = AppDiagnostics.report(appState: appState)
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.plainText]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "sub-store-mac-diagnostics.txt"
    panel.title = "导出脱敏诊断摘要"
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    do {
      try Data(report.utf8).write(to: destination, options: .atomic)
      notifications.show(
        title: "已导出诊断摘要至 \(destination.lastPathComponent)",
        kind: .success,
        channel: "settings.diagnostics"
      )
    } catch {
      notifications.show(
        title: "导出诊断失败：\(error.localizedDescription)",
        kind: .error,
        channel: "settings.diagnostics"
      )
    }
  }
}
