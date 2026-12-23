import SwiftUI

/// macOS 请求与后端并发设置页：配置全局默认代理、User-Agent、流量 User-Agent、超时与并发限制。
struct RequestSettingsView: View {
  let store: SettingsStore

  @State private var draft = SettingsDraft()

  private var isSubmitting: Bool {
    if case .submitting = store.writeState { return true }
    return false
  }

  var body: some View {
    ZStack {
      if store.loadState == .loading {
        ScrollView(.vertical) {
          MacSettingsSkeletonView(
            groupRowCounts: [4, 2],
            showsFooter: false,
            accessibilityLabelText: L10n.tr("正在加载请求与并发配置")
          )
          .padding(20)
        }
        .scrollDisabled(true)
        .background(SubStorePalette.desk)
        .transition(.opacity)
      } else {
        Form {
          Section {
            LabeledContent(L10n.tr("默认代理 / 策略")) {
              TextField(L10n.tr("例如 DIRECT 或代理节点名（可选）"), text: $draft.defaultProxy)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent(L10n.tr("默认 User-Agent")) {
              TextField(L10n.tr("例如 clash.meta（可选）"), text: $draft.defaultUserAgent)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent(L10n.tr("默认流量 User-Agent")) {
              TextField(L10n.tr("查询流量响应头专用 UA（可选）"), text: $draft.defaultFlowUserAgent)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)
            }

            LabeledContent(L10n.tr("默认请求超时（毫秒）")) {
              TextField("15000", text: $draft.defaultTimeout)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 130)
            }
          } header: {
            Text(L10n.tr("默认网络参数"))
          }

          Section {
            LabeledContent(L10n.tr("后端最大并发数")) {
              TextField("6", text: $draft.backendRequestConcurrency)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 130)
            }

            LabeledContent(L10n.tr("并发等待时间（毫秒）")) {
              TextField("0", text: $draft.backendRequestConcurrencyWaitTime)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 130)
            }
          } header: {
            Text(L10n.tr("后端并发控制"))
          } footer: {
            Text(L10n.tr("并发数必须为正整数，等待时间可以为 0 毫秒。"))
          }
        }
        .deskForm(.compact, bottomMargin: 28)
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: store.loadState.skeletonVisualStage)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      FormBottomActionBar {
        Text(
          verbatim: draft.isRequestValid
            ? L10n.tr("网络与并发参数校验通过")
            : L10n.tr("请检查超时、并发数和等待时间数值")
        )
        .font(SubStoreTypography.facts)
        .foregroundStyle(draft.isRequestValid ? SubStorePalette.ink3 : SubStorePalette.warning)

        Spacer()

        Button {
          Task { _ = await store.saveRequest(draft) }
        } label: {
          if isSubmitting {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("保存请求配置"), systemImage: "checkmark")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(!draft.isRequestValid || isSubmitting)
        .accessibilityIdentifier("保存请求配置")
      }
    }
    .onChange(of: store.draft, initial: true) { _, updated in
      draft = updated
    }
  }
}
