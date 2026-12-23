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
}
