import AppKit
import QuartzCore

/// 切换后端或外观时为当前 Key Window 执行轻柔交叉淡化，避免状态瞬间跳变。
@MainActor
enum WindowCrossFade {
  static func perform(
    duration: TimeInterval = SubStoreMetrics.Motion.crossFadeDuration,
    _ change: () -> Void
  ) {
    run(duration: duration, change)
  }

  static func run(
    duration: TimeInterval = SubStoreMetrics.Motion.crossFadeDuration,
    _ change: () -> Void
  ) {
    guard
      let contentView = NSApp?.keyWindow?.contentView,
      let layer = contentView.layer,
      duration > 0
    else {
      change()
      return
    }

    let transition = CATransition()
    transition.type = .fade
    transition.duration = duration
    transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer.add(transition, forKey: "substore.window.crossfade")
    change()
  }
}
