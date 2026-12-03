import SwiftUI

/// 零二次布局开销的水平进度矩形形状：
/// 直接基于传入的 `rect` 按夹紧后的进度比例 `[0, 1]` 生成路径，避免卡片内嵌套 `GeometryReader`。
nonisolated struct HorizontalProgressBarShape: Shape {
  var progress: Double
  var cornerRadius: CGFloat = 0

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  /// 夹紧到 `[0, 1]` 的安全比例（`NaN` 归一为 `0`）。
  var clampedProgress: CGFloat {
    if progress.isNaN {
      return 0
    }
    return CGFloat(min(max(progress, 0), 1))
  }

  func path(in rect: CGRect) -> Path {
    let width = rect.width * clampedProgress
    guard width > 0, rect.height > 0 else { return Path() }
    let barRect = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
    if cornerRadius > 0 {
      let radius = min(cornerRadius, min(width, rect.height) * 0.5)
      return Path(roundedRect: barRect, cornerRadius: radius, style: .continuous)
    }
    return Path(barRect)
  }
}
