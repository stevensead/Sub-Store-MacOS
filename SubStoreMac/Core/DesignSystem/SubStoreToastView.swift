import SwiftUI

/// 底部 Toast 消息负载（支持可选 Undo / 快捷操作与自动消失时长）。
@MainActor
struct SubStoreToast: Identifiable {
  let id: UUID
  let message: String
  var systemImage: String?
  var iconTint: Color
  var actionTitle: String?
  var duration: TimeInterval
  var action: (@MainActor () -> Void)?

  init(
    id: UUID = UUID(),
    message: String,
    systemImage: String? = nil,
    iconTint: Color = SubStorePalette.toastInk,
    actionTitle: String? = nil,
    duration: TimeInterval = 3.2,
    action: (@MainActor () -> Void)? = nil
  ) {
    self.id = id
    self.message = message
    self.systemImage = systemImage
    self.iconTint = iconTint
    self.actionTitle = actionTitle
    self.duration = duration
    self.action = action
  }
}

/// 底部悬浮深色胶囊视觉本体（支持可选前置图标与右侧 44pt 热区操作按钮）。
struct SubStoreToastPill: View {
  var systemImage: String?
  var iconTint: Color = SubStorePalette.toastInk
  var showsProgress = false
  let text: Text
  var actionTitle: Text?
  var action: (() -> Void)?

  var body: some View {
    HStack(spacing: 9) {
      if showsProgress {
        ProgressView()
          .controlSize(.small)
          .tint(SubStorePalette.toastInk)
      } else if let systemImage {
        Image(systemName: systemImage)
          .font(SubStoreTypography.icon(16, .medium))
          .foregroundStyle(iconTint)
      }

      text
        .font(SubStoreTypography.scaled(14.5, relativeTo: .subheadline))
        .foregroundStyle(SubStorePalette.toastInk)
        .lineLimit(2)
        .truncationMode(.middle)

      if let actionTitle, let action {
        Button(action: action) {
          actionTitle
            .font(SubStoreTypography.scaled(14.5, .semibold, relativeTo: .subheadline))
            .foregroundStyle(SubStorePalette.onAccent)
        }
        .buttonStyle(.plain)
        .frame(minHeight: SubStoreMetrics.Size.minHitTarget)
        .padding(.leading, 6)
      }
    }
    .padding(.horizontal, 16)
    .frame(minHeight: SubStoreMetrics.Size.minHitTarget)
    .background(SubStorePalette.toast, in: Capsule())
    .shadow(color: SubStorePalette.toastShadow, radius: 15, y: 12)
    .padding(.horizontal, 24)
  }
}

/// 底部统一 Toast 视图：自动消失、支持 Undo/自定义动作、自动播报 VoiceOver。
struct SubStoreToastView: View {
  let toast: SubStoreToast
  var showsProgress = false
  var autoDismiss = true
  let dismiss: @MainActor () -> Void

  private var resolvedActionTitle: Text? {
    if let title = toast.actionTitle {
      return Text(verbatim: title)
    }
    return toast.action != nil ? Text(L10n.tr("撤销")) : nil
  }

  var body: some View {
    SubStoreToastPill(
      systemImage: toast.systemImage,
      iconTint: toast.iconTint,
      showsProgress: showsProgress,
      text: Text(verbatim: toast.message),
      actionTitle: resolvedActionTitle,
      action: toast.action.map { perform in
        {
          perform()
          dismiss()
        }
      }
    )
    .accessibilityElement(children: .contain)
    .modifier(
      ToastAccessibilityActionModifier(title: resolvedActionTitle) {
        toast.action?()
        dismiss()
      }
    )
    .task(id: toast.id) {
      AccessibilityNotification.Announcement(toast.message).post()
      guard autoDismiss else { return }
      let delay = max(0.5, toast.duration)
      do {
        try await Task.sleep(for: .seconds(delay))
        dismiss()
      } catch {
        // 已被取消或替换新 Toast，不再重复关闭。
      }
    }
  }
}

/// 挂载于窗口或模态弹窗底部的全局 Toast 宿主，直接消费 `AppNotificationCenter`。
struct SubStoreToastHost: View {
  @Environment(AppNotificationCenter.self) private var notifications
  var bottomPadding: CGFloat? = nil

  var body: some View {
    Group {
      if let notification = notifications.current {
        let message =
          if let content = notification.content, !content.isEmpty {
            "\(notification.title)：\(content)"
          } else {
            notification.title
          }
        let toast = SubStoreToast(
          id: notification.id,
          message: message,
          systemImage: icon(for: notification.kind),
          iconTint: tint(for: notification.kind),
          actionTitle: notification.actionTitle,
          duration: notification.duration ?? 3.2,
          action: notification.action
        )

        SubStoreToastView(
          toast: toast,
          showsProgress: notification.kind == .progress,
          autoDismiss: false
        ) {
          notifications.dismissCurrent()
        }
        .accessibilityIdentifier("全局通知")
        .onTapGesture {
          if notification.action == nil {
            notifications.dismissCurrent()
          }
        }
        .gesture(
          DragGesture(minimumDistance: 16)
            .onEnded { value in
              if value.translation.height > 18 {
                notifications.dismissCurrent()
              }
            }
        )
        .padding(.bottom, bottomPadding ?? 24)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .id(notification.id)
      }
    }
    .animation(.snappy, value: notifications.current?.id)
  }

  private func icon(for kind: AppNotification.Kind) -> String? {
    switch kind {
    case .information: "info.circle.fill"
    case .success: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .error: "xmark.octagon.fill"
    case .progress: nil
    }
  }

  private func tint(for kind: AppNotification.Kind) -> Color {
    switch kind {
    case .information, .progress: SubStorePalette.toastInk
    case .success: SubStorePalette.ok
    case .warning: SubStorePalette.attentionDot
    case .error: SubStorePalette.dangerStrong
    }
  }
}

private struct ToastAccessibilityActionModifier: ViewModifier {
  let title: Text?
  let perform: () -> Void

  @ViewBuilder
  func body(content: Content) -> some View {
    if let title {
      content.accessibilityAction(named: title, perform)
    } else {
      content
    }
  }
}
