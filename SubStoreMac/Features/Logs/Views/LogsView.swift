import SwiftUI

/// macOS 侧边栏「日志」主分区视图（`Cmd+6`）。
struct LogsView: View {
  var body: some View {
    SubStoreLogsContentView(presentedInSheet: false)
  }
}
