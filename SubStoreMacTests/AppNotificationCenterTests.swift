import Foundation
import Testing

@testable import SubStoreMac

@MainActor
struct AppNotificationCenterTests {
  @Test
  func 通知会规范文案类型与展示时长() throws {
    let center = AppNotificationCenter(
      defaultDuration: 2.5,
      minimumDuration: 0.8,
      maximumDuration: 10
    )

    center.show(
      title: "   ",
      content: "\n  请求失败详情  ",
      kind: .error,
      duration: 30
    )

    let current = try #require(center.current)
    #expect(current.title == L10n.tr("操作失败"))
    #expect(current.content == "请求失败详情")
    #expect(current.kind == .error)
    #expect(current.duration == 10)
  }

  @Test
  func 同频道替换当前通知且不同频道按顺序排队() throws {
    let center = AppNotificationCenter()

    center.show(title: "正在同步", kind: .progress, channel: "sync")
    center.show(title: "第二条", kind: .success, channel: "files")
    center.show(title: "同步失败", kind: .error, channel: "sync")

    #expect(center.current?.title == "同步失败")
    #expect(center.current?.kind == .error)
    #expect(center.pending.map(\.title) == ["第二条"])

    center.dismissCurrent()
    #expect(center.current?.title == "第二条")
    #expect(center.pending.isEmpty)
  }

  @Test
  func 写入状态可以替换进度并清理指定频道() {
    let center = AppNotificationCenter()

    center.update(
      SettingsStore.WriteState.submitting("正在上传"),
      channel: "settings.write"
    )
    #expect(center.current?.kind == .progress)
    #expect(center.current?.duration == nil)

    center.update(
      SettingsStore.WriteState.succeeded("上传完成"),
      channel: "settings.write"
    )
    #expect(center.current?.title == "上传完成")
    #expect(center.current?.kind == .success)

    center.update(SettingsStore.WriteState.ready, channel: "settings.write")
    #expect(center.current == nil)
  }

  @Test
  func 临时通知到期后自动关闭() async {
    let center = AppNotificationCenter(
      defaultDuration: 0.02,
      minimumDuration: 0.01,
      maximumDuration: 1
    )

    center.show(title: "短通知")
    #expect(center.current != nil)
    try? await Task.sleep(for: .milliseconds(80))
    #expect(center.current == nil)
  }

  @Test
  func 单宿主注册后成为唯一活跃宿主并在注销后清空() {
    let center = AppNotificationCenter()
    let mainHost = UUID()
    let otherHost = UUID()

    #expect(center.activeHostID == nil)
    #expect(!center.isActiveHost(mainHost))

    center.registerHost(mainHost)
    #expect(center.activeHostID == mainHost)
    #expect(center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(otherHost))

    center.unregisterHost(mainHost)
    #expect(center.activeHostID == nil)
    #expect(!center.isActiveHost(mainHost))
  }

  @Test
  func 双层与三层嵌套弹窗仅最顶层宿主活跃且关闭后逐层恢复() {
    let center = AppNotificationCenter()
    let mainHost = UUID()
    let firstSheetHost = UUID()
    let secondSheetHost = UUID()

    center.registerHost(mainHost)
    #expect(center.isActiveHost(mainHost))

    // 打开第一层弹窗（如 SubscriptionExportSheet）
    center.registerHost(firstSheetHost)
    #expect(!center.isActiveHost(mainHost))
    #expect(center.isActiveHost(firstSheetHost))

    // 打开第二层嵌套子弹窗（如 ExportRawOutputSheet）
    center.registerHost(secondSheetHost)
    #expect(!center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(firstSheetHost))
    #expect(center.isActiveHost(secondSheetHost))

    // 底层宿主重复 onAppear 不会把底层错误提升到顶层之上
    center.registerHost(mainHost)
    #expect(center.isActiveHost(secondSheetHost))

    // 关闭第二层弹窗，第一层自动恢复活跃
    center.unregisterHost(secondSheetHost)
    #expect(!center.isActiveHost(mainHost))
    #expect(center.isActiveHost(firstSheetHost))
    #expect(!center.isActiveHost(secondSheetHost))

    // 关闭第一层弹窗，主窗口宿主自动恢复活跃
    center.unregisterHost(firstSheetHost)
    #expect(center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(firstSheetHost))
  }

  @Test
  func 多窗口切换焦点时仅焦点窗口栈顶宿主活跃() {
    let center = AppNotificationCenter()
    let mainWindow = ToastHostWindowID("window.main")
    let mainSheetWindow = ToastHostWindowID("window.main.sheet")
    let settingsWindow = ToastHostWindowID("window.settings")

    let mainHost = UUID()
    let mainSheetHost = UUID()
    let settingsHost = UUID()

    center.registerHost(mainHost, windowID: mainWindow, isKeyWindow: true)
    center.registerHost(settingsHost, windowID: settingsWindow, isKeyWindow: true)

    // 独立设置窗口成为 key window 时仅设置窗口活跃
    #expect(center.isActiveHost(settingsHost))
    #expect(!center.isActiveHost(mainHost))

    // 点击主窗口切回焦点时主窗口宿主活跃
    center.setFocusedWindow(mainWindow)
    #expect(center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(settingsHost))

    // 在主窗口内打开 Sheet（rootWindowID 指向主窗口），仅该 Sheet 活跃
    center.registerHost(mainSheetHost)
    center.updateHostWindow(
      mainSheetHost,
      windowID: mainSheetWindow,
      rootWindowID: mainWindow,
      isKeyWindow: true
    )
    #expect(center.isActiveHost(mainSheetHost))
    #expect(!center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(settingsHost))

    // 即便主窗口短暂收到焦点通知，仍优先渲染挂载在其上的顶层 Sheet
    center.setFocusedWindow(mainWindow)
    #expect(center.isActiveHost(mainSheetHost))

    // 切到独立设置窗口，设置窗口成为唯一活跃宿主
    center.setFocusedWindow(settingsWindow)
    #expect(center.isActiveHost(settingsHost))
    #expect(!center.isActiveHost(mainSheetHost))

    // 独立设置窗口关闭，自动回退到主窗口当前最顶层的 Sheet 宿主
    center.handleWindowWillClose(settingsWindow)
    #expect(center.isActiveHost(mainSheetHost))
    #expect(!center.isActiveHost(settingsHost))

    // 关闭主窗口 Sheet 后，主窗口宿主自动恢复
    center.handleWindowWillClose(mainSheetWindow)
    #expect(center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(mainSheetHost))
  }

  @Test
  func 注销不存在宿主幂等安全且已注销宿主不会被异步绑定复活() {
    let center = AppNotificationCenter()
    let mainHost = UUID()
    let vanishedHost = UUID()
    let unknownHost = UUID()
    let mainWindow = ToastHostWindowID("window.main")
    let sheetWindow = ToastHostWindowID("window.sheet")

    // 空栈注销不存在 ID 不崩溃、不产生副作用
    center.unregisterHost(unknownHost)
    #expect(center.activeHostID == nil)

    center.registerHost(mainHost, windowID: mainWindow, isKeyWindow: true)
    center.registerHost(vanishedHost)
    #expect(center.isActiveHost(vanishedHost))

    // 注销不存在 ID 保持当前活跃宿主不变
    center.unregisterHost(unknownHost)
    #expect(center.isActiveHost(vanishedHost))

    // 弹窗迅速关闭并重复注销（幂等）
    center.unregisterHost(vanishedHost)
    center.unregisterHost(vanishedHost)
    #expect(center.isActiveHost(mainHost))

    // 模拟关闭后迟到的异步窗口绑定回调，绝不会复活已注销宿主
    center.updateHostWindow(
      vanishedHost,
      windowID: sheetWindow,
      rootWindowID: mainWindow,
      isKeyWindow: true
    )
    #expect(center.isActiveHost(mainHost))
    #expect(!center.isActiveHost(vanishedHost))
  }

  @Test
  func 同一条通知在宿主切换期间仅允许播报一次VoiceOver() throws {
    let center = AppNotificationCenter()
    center.show(title: "已复制")
    let notification = try #require(center.current)

    #expect(center.consumeAnnouncementPermission(for: notification.id))
    #expect(!center.consumeAnnouncementPermission(for: notification.id))

    center.show(title: "已保存", channel: "second")
    center.dismissCurrent()
    let next = try #require(center.current)
    #expect(center.consumeAnnouncementPermission(for: next.id))
  }
}
