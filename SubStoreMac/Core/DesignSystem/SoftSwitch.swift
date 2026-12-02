import SwiftUI

/// 物理软方开关（42×26pt，`.controlSize(.small)` 下 36×22pt）。
/// 按下瞬间滑块拉宽膨胀，iOS 26 呈现液态玻璃透镜，支持跟手拖动与弹簧回弹，完整尊重无障碍与减弱动态效果。
struct SoftSwitch: View {
  @Binding var on: Bool
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.controlSize) private var controlSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  @State private var pressed = false
  @State private var dragX: CGFloat?
  @State private var flips = 0
  /// 当系统滚动接管触摸而不触发 `onEnded` 时自动归位。
  @GestureState private var touching = false

  private var small: Bool { controlSize == .small || controlSize == .mini }
  private var width: CGFloat { small ? 36 : 42 }
  private var height: CGFloat { small ? 22 : 26 }
  private let inset: CGFloat = 2
  private var heldWidth: CGFloat { small ? 25 : 29 }
  private var thumbWidth: CGFloat {
    let resting: CGFloat = small ? 18 : 22
    guard pressed, !reduceMotion else { return resting }
    return heldWidth
  }
  private var travel: CGFloat { width - inset * 2 - thumbWidth }
  private var offsetX: CGFloat {
    dragX.map { min(max($0, 0), travel) } ?? (on ? travel : 0)
  }
  private var progress: Double { travel > 0 ? offsetX / travel : (on ? 1 : 0) }

  var body: some View {
    let trackRadius: CGFloat = small ? 7.5 : SubStoreMetrics.Radius.switchTrack
    let knobRadius: CGFloat =
      (pressed && !reduceMotion)
      ? trackRadius
      : (small ? 5.5 : SubStoreMetrics.Radius.switchKnob)
    let track = RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
    let knob = RoundedRectangle(cornerRadius: knobRadius, style: .continuous)

    track
      .fill(SubStorePalette.track)
      .overlay {
        track.fill(SubStorePalette.switchOn).opacity(progress)
      }
      .frame(width: width, height: height)
      .overlay(alignment: .leading) {
        thumbView(knob: knob)
          .offset(x: inset + offsetX)
      }
      .opacity(isEnabled ? 1 : 0.45)
      // 外扩 10pt 点击热区，保障 >= 44×44pt 触控体验。
      .contentShape(Rectangle().inset(by: -10))
      .gesture(
        DragGesture(minimumDistance: 0)
          .updating($touching) { _, state, _ in state = true }
          .onChanged { value in
            guard isEnabled else { return }
            if !pressed {
              if reduceMotion {
                pressed = true
              } else {
                withAnimation(SubStoreMetrics.Motion.switchPress) { pressed = true }
              }
            }
            guard abs(value.translation.width) > 3 else { return }
            let start: CGFloat = on ? (width - inset * 2 - thumbWidth) : 0
            dragX = start + value.translation.width
          }
          .onEnded { _ in
            guard isEnabled else { return }
            release()
          }
      )
      .onChange(of: touching) {
        if !touching && pressed {
          settle(on)
        }
      }
      .sensoryFeedback(.selection, trigger: flips)
  }

  @ViewBuilder
  private func thumbView(knob: RoundedRectangle) -> some View {
    let expanding = pressed && !reduceMotion
    if !reduceTransparency, #available(macOS 26.0, *) {
      knob
        .fill(SubStorePalette.switchKnob.opacity(expanding ? 0.14 : 1))
        .frame(width: thumbWidth, height: expanding ? height + 4 : height - inset * 2)
        .glassEffect(expanding ? .clear : .identity, in: knob)
        .shadow(
          color: expanding ? SubStorePalette.switchPressedShadow : SubStorePalette.switchShadow,
          radius: expanding ? 5 : 1.5,
          y: expanding ? 2 : 1
        )
    } else {
      // macOS 15 或降低透明度下保持高对比实体白块并轻微拉宽，避免滑块消失。
      knob
        .fill(SubStorePalette.switchKnob)
        .frame(width: thumbWidth, height: expanding ? height + 2 : height - inset * 2)
        .shadow(
          color: expanding ? SubStorePalette.switchPressedShadow : SubStorePalette.switchShadow,
          radius: expanding ? 4 : 1.5,
          y: expanding ? 2 : 1
        )
    }
  }

  private func release() {
    let next = dragX == nil ? !on : progress > 0.5
    if next != on { flips += 1 }
    settle(next)
  }

  private func settle(_ next: Bool) {
    if reduceMotion {
      on = next
      pressed = false
      dragX = nil
    } else {
      withAnimation(SubStoreMetrics.Motion.switchSettle) {
        on = next
        pressed = false
        dragX = nil
      }
    }
  }
}

/// 将全应用 `Toggle` 统一替换为 `SoftSwitch`，并通过原生 `.switch` 代理完整 VoiceOver 语义。
struct SoftToggleStyle: ToggleStyle {
  @Environment(\.labelsVisibility) private var labelsVisibility

  func makeBody(configuration: Configuration) -> some View {
    Group {
      if labelsVisibility == .hidden {
        SoftSwitch(on: configuration.$isOn)
      } else {
        HStack(spacing: SubStoreMetrics.Spacing.rowIconGap) {
          configuration.label
          Spacer(minLength: 0)
          SoftSwitch(on: configuration.$isOn)
        }
      }
    }
    .accessibilityRepresentation {
      Toggle(isOn: configuration.$isOn) {
        configuration.label
      }
      .toggleStyle(.switch)
    }
  }
}

extension ToggleStyle where Self == SoftToggleStyle {
  static var soft: SoftToggleStyle { SoftToggleStyle() }
}
