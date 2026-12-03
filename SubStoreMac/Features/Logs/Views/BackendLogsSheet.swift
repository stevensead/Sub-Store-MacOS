import SwiftUI

/// 全局模态弹层拉起的实时后端日志窗口（复用于同步产物与分享等上下文快速排障）。
struct BackendLogsSheet: View {
  var body: some View {
    SubStoreLogsContentView(presentedInSheet: true)
      .frame(minWidth: 720, idealWidth: 820, minHeight: 540, idealHeight: 620)
      .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
      .tint(SubStorePalette.control)
      .overlay(alignment: .bottom) {
        SubStoreToastHost(bottomPadding: 16)
      }
  }
}
