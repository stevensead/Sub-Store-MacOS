import SwiftUI

/// macOS 分享精确失效日期时间选择弹窗（图形日历 + 时分选择 + 毫秒时间戳校验）。
struct ShareExpirationDatePickerSheet: View {
  @Environment(\.dismiss) private var dismiss

  let onApply: (Date) -> Void

  @State private var selectedDate: Date

  init(
    selection: Date,
    onApply: @escaping (Date) -> Void
  ) {
    _selectedDate = State(initialValue: selection)
    self.onApply = onApply
  }

  private var isValidDate: Bool {
    ShareExpirationDateContract.milliseconds(for: selectedDate) != nil
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(L10n.tr("选择失效时间"))
            .font(SubStoreTypography.navTitle)
            .foregroundStyle(SubStorePalette.ink)
          Text(L10n.tr("后端按毫秒 Unix 时间戳保存，选择过去时间会使分享立即失效"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer()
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
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 8) {
            quickOffsetButton(L10n.tr("1 天后"), days: 1)
            quickOffsetButton(L10n.tr("7 天后"), days: 7)
            quickOffsetButton(L10n.tr("30 天后"), days: 30)
            quickOffsetButton(L10n.tr("90 天后"), days: 90)
          }

          DatePicker(
            L10n.tr("失效日期与时间"),
            selection: $selectedDate,
            displayedComponents: [.date, .hourAndMinute]
          )
          .datePickerStyle(.graphical)
          .labelsHidden()
          .frame(maxWidth: .infinity, alignment: .center)
          .padding(14)
          .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.card)
          .accessibilityIdentifier("分享 日期时间控件")

          HStack {
            Text(L10n.tr("当前选择（本地时间）"))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink2)
            Spacer()
            Text(verbatim: ShareExpirationDateContract.formatted(selectedDate))
              .font(SubStoreTypography.code)
              .monospacedDigit()
              .foregroundStyle(SubStorePalette.ink)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          .subStoreCard(padding: 0, radius: SubStoreMetrics.Radius.option)
        }
        .padding(20)
      }
      .background(SubStorePalette.desk)

      FormBottomActionBar {
        Spacer()
        Button(L10n.tr("取消")) {
          dismiss()
        }
        .buttonStyle(.secondary(.regular))
        .keyboardShortcut(.cancelAction)

        Button(L10n.tr("应用")) {
          onApply(selectedDate)
          dismiss()
        }
        .buttonStyle(.primary(.regular))
        .disabled(!isValidDate)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("应用失效时间")
      }
    }
    .frame(minWidth: 420, idealWidth: 460, minHeight: 480, idealHeight: 520)
    .tint(SubStorePalette.control)
  }

  private func quickOffsetButton(_ title: String, days: Int) -> some View {
    Button(title) {
      selectedDate = Date.now.addingTimeInterval(Double(days) * 86_400)
    }
    .buttonStyle(.secondary(.small))
  }
}
