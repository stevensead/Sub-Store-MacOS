import SwiftUI

struct AppCommands: Commands {
  let coordinator: NavigationCoordinator
  let preferences: AppPreferences

  private func menuText(_ localizedTitle: String) -> Text {
    let _ = preferences.languageRevision
    return Text(verbatim: localizedTitle)
  }

  var body: some Commands {
    let _ = preferences.languageRevision

    CommandGroup(replacing: .appSettings) {
      Button {
        coordinator.openSettings()
      } label: {
        menuText(L10n.tr("设置…"))
      }
      .keyboardShortcut(",", modifiers: .command)
    }

    CommandMenu(Text(verbatim: L10n.tr("导航"))) {
      Button {
        coordinator.select(.subscriptions)
      } label: {
        menuText(L10n.tr("订阅"))
      }
      .keyboardShortcut("1", modifiers: .command)
      Button {
        coordinator.select(.files)
      } label: {
        menuText(L10n.tr("文件"))
      }
      .keyboardShortcut("2", modifiers: .command)
      Button {
        coordinator.select(.artifacts)
      } label: {
        menuText(L10n.tr("同步产物"))
      }
      .keyboardShortcut("3", modifiers: .command)
      Button {
        coordinator.select(.shares)
      } label: {
        menuText(L10n.tr("分享"))
      }
      .keyboardShortcut("4", modifiers: .command)
      Divider()
      Button {
        coordinator.select(.archives)
      } label: {
        menuText(L10n.tr("归档"))
      }
      .keyboardShortcut("5", modifiers: .command)
      Button {
        coordinator.select(.logs)
      } label: {
        menuText(L10n.tr("日志"))
      }
      .keyboardShortcut("6", modifiers: .command)
      Button {
        coordinator.select(.ageKeys)
      } label: {
        menuText(L10n.tr("Age 密钥"))
      }
      .keyboardShortcut("7", modifiers: .command)
      Button {
        coordinator.select(.iconLibrary)
      } label: {
        menuText(L10n.tr("图标库"))
      }
      .keyboardShortcut("8", modifiers: .command)
      Divider()
      Button {
        coordinator.send(.toggleSidebar)
      } label: {
        menuText(L10n.tr("显示或隐藏侧边栏"))
      }
      .keyboardShortcut("s", modifiers: [.command, .option])
      Button {
        coordinator.send(.manageBackends)
      } label: {
        menuText(L10n.tr("管理后端…"))
      }
      .keyboardShortcut("b", modifiers: [.command, .shift])
    }

    CommandGroup(replacing: .newItem) {
      Button {
        coordinator.send(.create)
      } label: {
        menuText(L10n.tr("新建资源"))
      }
      .keyboardShortcut("n", modifiers: .command)
    }

    CommandGroup(after: .toolbar) {
      Button {
        coordinator.send(.refresh)
      } label: {
        menuText(L10n.tr("刷新当前页面"))
      }
      .keyboardShortcut("r", modifiers: .command)
    }
  }
}
