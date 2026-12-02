import SwiftUI

struct AppCommands: Commands {
  let coordinator: NavigationCoordinator

  var body: some Commands {
    CommandMenu("导航") {
      Button("订阅") { coordinator.select(.subscriptions) }
        .keyboardShortcut("1", modifiers: .command)
      Button("文件") { coordinator.select(.files) }
        .keyboardShortcut("2", modifiers: .command)
      Button("同步产物") { coordinator.select(.artifacts) }
        .keyboardShortcut("3", modifiers: .command)
      Button("分享") { coordinator.select(.shares) }
        .keyboardShortcut("4", modifiers: .command)
      Divider()
      Button("归档") { coordinator.select(.archives) }
        .keyboardShortcut("5", modifiers: .command)
      Button("日志") { coordinator.select(.logs) }
        .keyboardShortcut("6", modifiers: .command)
      Button("Age 密钥") { coordinator.select(.ageKeys) }
        .keyboardShortcut("7", modifiers: .command)
      Button("图标库") { coordinator.select(.iconLibrary) }
        .keyboardShortcut("8", modifiers: .command)
      Divider()
      Button("管理后端…") { coordinator.send(.manageBackends) }
        .keyboardShortcut("b", modifiers: [.command, .shift])
    }

    CommandGroup(replacing: .newItem) {
      Button("新建资源") {
        coordinator.send(.create)
      }
      .keyboardShortcut("n", modifiers: .command)
    }

    CommandGroup(after: .toolbar) {
      Button("刷新当前页面") {
        coordinator.send(.refresh)
      }
      .keyboardShortcut("r", modifiers: .command)
    }
  }
}
