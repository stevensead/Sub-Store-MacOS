import SwiftUI

/// 独立单 Key 观察的流量副文子视图：仅在目标 `key` 的 `FlowState` 变化时局部重绘。
struct SubscriptionFlowCaption: View {
  let key: String?
  let flowStates: ObservedByKey<String, FlowState>
  let fallbackText: String
  var showsFailureNotice = false

  var body: some View {
    let state = key.flatMap { flowStates[$0] }
    Text(verbatim: caption(for: state))
      .font(SubStoreTypography.cardMeta)
      .monospacedDigit()
      .foregroundStyle(SubStorePalette.ink2)
      .lineLimit(1)
      .truncationMode(.tail)
  }

  private func caption(for state: FlowState?) -> String {
    switch state {
    case .available(let flow):
      return Self.formatFlowSummary(flow)
    case .loading:
      return L10n.tr("正在获取流量…")
    case .failed:
      return showsFailureNotice ? L10n.tr("流量信息获取失败") : fallbackText
    case .unavailable, nil:
      return fallbackText
    }
  }

  static func formatFlowSummary(_ flow: SubscriptionFlow) -> String {
    let used = SubStoreByteFormatter.string(fromByteCount: flow.usage.upload + flow.usage.download)
    let total = SubStoreByteFormatter.string(fromByteCount: flow.total)
    var parts = ["\(used) / \(total)"]
    if let days = flow.remainingDays {
      parts.append(L10n.tr("剩 %lld 天", days))
    } else if let date = flow.expiresDate {
      parts.append(
        date.formatted(
          Date.FormatStyle(date: .numeric, time: .omitted)
            .locale(AppLocalization.currentLocale)
        )
      )
    }
    if let planName = flow.planName?.trimmingCharacters(in: .whitespacesAndNewlines),
      !planName.isEmpty
    {
      parts.append(planName)
    }
    return parts.joined(separator: " · ")
  }
}
