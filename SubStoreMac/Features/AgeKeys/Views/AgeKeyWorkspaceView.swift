import SwiftUI

/// macOS 侧边栏常驻「Age 密钥」运维工作台（`Cmd+7`）：
/// - 支持一键生成 X25519 / 后量子 ML-KEM-768 + X25519 密钥对；
/// - 支持输入已有私钥推导对应公钥；
/// - 提供敏感私钥安全复制提醒与隐藏/明文切换。
struct AgeKeyWorkspaceView: View {
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  @State private var store = AgeKeyHelperStore()
  @State private var activeTab = AgeKeyActionTab.generate
  @State private var revealsSecretKey = true

  var body: some View {
    VStack(spacing: 0) {
      MacPageHeaderBar(
        "Age 密钥",
        subtitle: "X25519 与后量子 ML-KEM-768 密钥生成与公钥推导"
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          AgeKeyToolBody(
            store: store,
            activeTab: $activeTab,
            revealsSecretKey: $revealsSecretKey,
            mode: .publicKey,
            showsBackfillHint: false
          ) { label, value in
            copyKey(label: label, value: value)
          }
        }
        .padding(24)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
    }
    .background(SubStorePalette.app)
    .task(id: appState.connectionContextID) {
      store = AgeKeyHelperStore(service: AgeService(client: appState.apiClient))
      store.configure(
        baseURL: appState.currentProfile?.baseURL,
        initialValue: "",
        mode: .publicKey
      )
    }
  }

  private func copyKey(label: String, value: String) {
    ClipboardService.copy(value)
    let isSecret = label.contains("私钥")
    notifications.show(
      title: isSecret ? "已复制 age 私钥（请注意剪贴板敏感信息安全）" : "已复制 \(label)",
      kind: isSecret ? .warning : .success,
      channel: "age.copy"
    )
  }
}

/// 表单编辑器弹层版 Age 密钥助手（供 `ArtifactEditorView`、`ShareEditorView`、`GitHubSettingsView` 回填公钥或私钥）。
struct AgeKeyHelperSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppState.self) private var appState
  @Environment(AppNotificationCenter.self) private var notifications

  private let valueBinding: Binding<String>?
  let mode: AgeKeyApplyMode

  @State private var store = AgeKeyHelperStore()
  @State private var activeTab = AgeKeyActionTab.generate
  @State private var revealsSecretKey = true

  init(value: Binding<String>, mode: AgeKeyApplyMode) {
    self.valueBinding = value
    self.mode = mode
  }

  init(standaloneMode: AgeKeyApplyMode = .publicKey) {
    self.valueBinding = nil
    self.mode = standaloneMode
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("age 密钥助手")
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text("支持原生 X25519 与后量子 ML-KEM-768 + X25519")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        Button("取消") {
          dismiss()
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
        AgeKeyToolBody(
          store: store,
          activeTab: $activeTab,
          revealsSecretKey: $revealsSecretKey,
          mode: mode,
          showsBackfillHint: valueBinding != nil
        ) { label, value in
          ClipboardService.copy(value)
          let isSecret = label.contains("私钥")
          notifications.show(
            title: isSecret ? "已复制 age 私钥（请妥善清理剪贴板）" : "已复制 \(label)",
            kind: isSecret ? .warning : .success,
            channel: "age.copy"
          )
        }
        .padding(20)
      }
      .background(SubStorePalette.desk)

      if let valueBinding {
        FormBottomActionBar {
          Spacer()
          Button("取消") {
            dismiss()
          }
          .buttonStyle(.secondary(.regular))

          Button {
            valueBinding.wrappedValue = store.appliedValue(for: mode)
            dismiss()
          } label: {
            Label(
              mode == .secretKey ? "回填私钥到表单" : "回填公钥到表单",
              systemImage: "checkmark"
            )
          }
          .buttonStyle(.primary(.regular))
          .disabled(store.appliedValue(for: mode).isEmpty || store.isBusy)
          .accessibilityIdentifier("应用 age 密钥")
        }
      }
    }
    .frame(minWidth: 580, idealWidth: 640, minHeight: 520, idealHeight: 600)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: valueBinding == nil ? 16 : 58)
    }
    .task(id: appState.connectionContextID) {
      store = AgeKeyHelperStore(service: AgeService(client: appState.apiClient))
      store.configure(
        baseURL: appState.currentProfile?.baseURL,
        initialValue: valueBinding?.wrappedValue ?? "",
        mode: mode
      )
    }
  }
}

enum AgeKeyActionTab: String, CaseIterable, Identifiable {
  case generate
  case derive

  var id: Self { self }

  var title: String {
    self == .generate ? "生成新密钥对" : "由私钥推导公钥"
  }
}

/// 共享的 Age 密钥生成与推导主体内容。
private struct AgeKeyToolBody: View {
  @Bindable var store: AgeKeyHelperStore
  @Binding var activeTab: AgeKeyActionTab
  @Binding var revealsSecretKey: Bool
  let mode: AgeKeyApplyMode
  let showsBackfillHint: Bool
  let onCopy: (String, String) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SubStoreSegmented(
        selection: $activeTab,
        options: AgeKeyActionTab.allCases
      ) { tab in
        Text(verbatim: tab.title)
      }
      .accessibilityIdentifier("age密钥助手分段")

      if activeTab == .generate {
        generateCard
      } else {
        deriveCard
      }

      if let errorMessage = store.errorMessage {
        SubStoreBanner(tone: .bad, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: errorMessage)
        }
      }

      SubStoreBanner(tone: .warn, systemImage: "lock.shield.fill") {
        Text(
          showsBackfillHint
            ? (mode == .secretKey
              ? "私钥仅在此页面展示，回填后需保存 GitHub / Gist 配置，请务必立即妥善离线备份私钥。"
              : "请妥善离线保管生成的 age 私钥；回填资源定义时仅写入公钥，不会泄露私钥。")
            : "age 私钥属于高敏感凭据，请离线妥善保管并避免粘贴至不可信渠道；加密分享/产物时仅向他人提供公钥。"
        )
      }
    }
  }

  private var generateCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("密钥算法")
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink2)
          Text("通过当前连接的 Sub-Store 后端实时生成标准 age 密钥对")
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
        SubStoreMenuSelect(
          selection: $store.keyType,
          options: AgeKeyType.allCases,
          minWidth: 180,
          maxWidth: 240,
          fillsWidth: true,
          label: \.title
        )
      }

      Button {
        Task { await store.generate() }
      } label: {
        if store.isBusy {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("一键生成新密钥对", systemImage: "key.horizontal")
        }
      }
      .buttonStyle(.primary(.regular))
      .disabled(store.isBusy)
      .accessibilityIdentifier("生成age密钥对")

      Divider()

      keyField(
        title: "age 解密私钥（敏感）",
        placeholder: "AGE-SECRET-KEY-1…",
        text: $store.secretKey,
        identifier: "age 解密私钥",
        copyLabel: "私钥",
        isSecret: true
      )

      Divider()

      keyField(
        title: "age 加密公钥",
        placeholder: "age1…",
        text: $store.publicKey,
        identifier: "age 加密公钥",
        copyLabel: "公钥",
        isSecret: false
      )
    }
    .subStoreCard(padding: 18)
  }

  private var deriveCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      keyField(
        title: "输入 age 解密私钥",
        placeholder: "粘贴 AGE-SECRET-KEY-1…",
        text: $store.secretKey,
        identifier: "age 解密私钥",
        copyLabel: "私钥",
        isSecret: true
      )

      Button {
        Task { await store.derive() }
      } label: {
        if store.isBusy {
          ProgressView()
            .controlSize(.small)
        } else {
          Label("从私钥推导对应公钥", systemImage: "arrow.triangle.branch")
        }
      }
      .buttonStyle(.primary(.regular))
      .disabled(
        store.isBusy || store.secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      )
      .accessibilityIdentifier("推导age公钥")

      Divider()

      keyField(
        title: "推导得到的加密公钥",
        placeholder: "age1…",
        text: $store.publicKey,
        identifier: "age 加密公钥",
        copyLabel: "公钥",
        isSecret: false
      )
    }
    .subStoreCard(padding: 18)
  }

  private func keyField(
    title: String,
    placeholder: String,
    text: Binding<String>,
    identifier: String,
    copyLabel: String,
    isSecret: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(verbatim: title)
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink2)

        Spacer()

        if isSecret {
          Button {
            revealsSecretKey.toggle()
          } label: {
            Label(
              revealsSecretKey ? "隐藏" : "显示",
              systemImage: revealsSecretKey ? "eye.slash" : "eye"
            )
          }
          .buttonStyle(.quiet(.small))
        }

        Button {
          onCopy(copyLabel, text.wrappedValue)
        } label: {
          Label("复制\(copyLabel)", systemImage: "doc.on.doc")
        }
        .buttonStyle(.secondary(.small))
        .disabled(text.wrappedValue.isEmpty)
      }

      if isSecret && !revealsSecretKey {
        SecureField(placeholder, text: text)
          .textFieldStyle(.roundedBorder)
          .font(SubStoreTypography.code)
          .accessibilityIdentifier(identifier)
      } else {
        TextField(placeholder, text: text, axis: .vertical)
          .lineLimit(2...4)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink)
          .textFieldStyle(.plain)
          .autocorrectionDisabled()
          .padding(10)
          .background(
            SubStorePalette.codeBlock,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
          }
          .accessibilityIdentifier(identifier)
      }
    }
  }
}
