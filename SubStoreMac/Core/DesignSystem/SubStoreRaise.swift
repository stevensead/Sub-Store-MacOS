import SwiftUI

/// 三级发丝描边与形状层微投影：卡片、控件与浮层。
/// 阴影与 0.5pt 发丝环严格绘制在底层 `Shape` 上，绝不直接叠加在含文本容器上导致文字发糊。
enum SubStoreRaise: Sendable {
  case card
  case control
  case popover
}

extension View {
  /// 在视图背后绘制带 0.5pt 发丝描边与接触微投影的抬升形状。
  func raised<S: InsettableShape>(
    _ raise: SubStoreRaise,
    in shape: S,
    fill: Color = SubStorePalette.card
  ) -> some View {
    background {
      SubStoreRaisedShape(raise: raise, shape: shape, fill: fill)
    }
  }
}

private struct SubStoreRaisedShape<S: InsettableShape>: View {
  let raise: SubStoreRaise
  let shape: S
  let fill: Color

  @Environment(AppPreferences.self) private var preferences: AppPreferences?
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var isPureLiquidGlass: Bool {
    guard !reduceTransparency else { return false }
    let snap = SubStoreThemeRuntime.snapshot
    let themed = preferences?.backdropMode.isThemed ?? snap.backdrop.isThemed
    let material = preferences?.cardMaterial ?? snap.material
    return themed && material == .liquidGlass
  }

  var body: some View {
    if isPureLiquidGlass {
      Color.clear
        .subStoreThemedSurface(
          in: shape,
          solidFill: fill,
          isMainSheet: false,
          allowsNativeGlass: true,
          interactive: raise == .control
        )
    } else {
      let base =
        shape
        .fill(fill)
        .shadow(color: SubStorePalette.raiseContactShadow, radius: 1, y: 1)

      Group {
        if raise == .popover {
          base
            .shadow(color: SubStorePalette.raisePopoverDeepShadow, radius: 12, y: 10)
            .shadow(color: SubStorePalette.raisePopoverMidShadow, radius: 3, y: 2)
        } else {
          base
        }
      }
      .overlay {
        shape.strokeBorder(ringColor, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
  }

  private var ringColor: Color {
    switch raise {
    case .card: SubStorePalette.raiseCardRing
    case .control: SubStorePalette.raiseControlRing
    case .popover: SubStorePalette.raisePopoverRing
    }
  }
}
