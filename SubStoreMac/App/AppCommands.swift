import SwiftUI

struct AppCommands: Commands {
  let coordinator: NavigationCoordinator

  private func menuLabel(_ title: String) -> Text {
    if AppPreferences.isSimplifiedChineseTransitionLocked {
      Text(verbatim: title)
    } else {
      Text(LocalizedStringKey(title))
    }
  }

  var body: some Commands {
    CommandGroup(replacing: .appSettings) {
      Button {
        coordinator.openSettings()
      } label: {
        menuLabel("设置…")
      }
      .keyboardShortcut(",", modifiers: .command)
    }

    CommandMenu(AppPreferences.isSimplifiedChineseTransitionLocked ? Text(verbatim: "导航") : Text("导航")) {
      Button { coordinator.select(.subscriptions) } label: { menuLabel("订阅") }
        .keyboardShortcut("1", modifiers: .command)
      Button { coordinator.select(.files) } label: { menuLabel("文件") }
        .keyboardShortcut("2", modifiers: .command)
      Button { coordinator.select(.artifacts) } label: { menuLabel("同步产物") }
        .keyboardShortcut("3", modifiers: .command)
      Button { coordinator.select(.shares) } label: { menuLabel("分享") }
        .keyboardShortcut("4", modifiers: .command)
      Divider()
      Button { coordinator.select(.archives) } label: { menuLabel("归档") }
        .keyboardShortcut("5", modifiers: .command)
      Button { coordinator.select(.logs) } label: { menuLabel("日志") }
        .keyboardShortcut("6", modifiers: .command)
      Button { coordinator.select(.ageKeys) } label: { menuLabel("Age 密钥") }
        .keyboardShortcut("7", modifiers: .command)
      Button { coordinator.select(.iconLibrary) } label: { menuLabel("图标库") }
        .keyboardShortcut("8", modifiers: .command)
      Divider()
      Button { coordinator.send(.toggleSidebar) } label: { menuLabel("显示或隐藏侧边栏") }
        .keyboardShortcut("s", modifiers: [.command, .option])
      Button { coordinator.send(.manageBackends) } label: { menuLabel("管理后端…") }
        .keyboardShortcut("b", modifiers: [.command, .shift])
    }

    CommandGroup(replacing: .newItem) {
      Button {
        coordinator.send(.create)
      } label: {
        menuLabel("新建资源")
      }
      .keyboardShortcut("n", modifiers: .command)
    }

    CommandGroup(after: .toolbar) {
      Button {
        coordinator.send(.refresh)
      } label: {
        menuLabel("刷新当前页面")
      }
      .keyboardShortcut("r", modifiers: .command)
    }
  }
}
