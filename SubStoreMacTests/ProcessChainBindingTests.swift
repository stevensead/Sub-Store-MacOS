import SwiftUI
import Testing

@testable import SubStoreMac

struct ProcessChainBindingTests {
  @Test
  @MainActor
  func 删除唯一处理器后再次求值启用绑定不会越界崩溃() {
    let target = SubscriptionProcess(type: "Flag Operator", id: "flag-1", disabled: false)
    var items = [target]
    let arrayBinding = Binding(get: { items }, set: { items = $0 })
    let enabled = ProcessChainBinding.makeEnabledBinding(
      for: target,
      fallbackIndex: 0,
      processes: arrayBinding
    )

    #expect(enabled.wrappedValue == true)
    enabled.wrappedValue = false
    #expect(items[0].disabled == true)

    // 模拟删除处理器后，行退场动画期间 SwiftUI 再次读取/写入已失效 Binding
    items.removeAll()
    #expect(enabled.wrappedValue == false)
    enabled.wrappedValue = true
    #expect(items.isEmpty)
  }

  @Test
  @MainActor
  func 删除首项后按ID定位不会误读写后续处理器() {
    let first = SubscriptionProcess(type: "Flag Operator", id: "id-1", disabled: false)
    let second = SubscriptionProcess(type: "Sort Operator", id: "id-2", disabled: false)
    var items = [first, second]
    let arrayBinding = Binding(get: { items }, set: { items = $0 })

    let firstBinding = ProcessChainBinding.makeEnabledBinding(
      for: first,
      fallbackIndex: 0,
      processes: arrayBinding
    )
    let secondBinding = ProcessChainBinding.makeEnabledBinding(
      for: second,
      fallbackIndex: 1,
      processes: arrayBinding
    )

    // 删除首项后，原 index 0 变为 second；firstBinding 必须按 id 判定失效且不影响 second
    items.removeFirst()
    #expect(firstBinding.wrappedValue == false)
    firstBinding.wrappedValue = false
    #expect(items.count == 1)
    #expect(items[0].id == "id-2")
    #expect(items[0].disabled == false)

    // second 原 fallbackIndex=1 已越界，但按 id 仍可精准定位到新下标 0
    #expect(secondBinding.wrappedValue == true)
    secondBinding.wrappedValue = false
    #expect(items[0].disabled == true)
  }

  @Test
  @MainActor
  func 无ID处理器在fallbackIndex越界时安全回退() {
    let legacy = SubscriptionProcess(type: "Quick Setting Operator", id: nil, disabled: false)
    var items = [legacy]
    let arrayBinding = Binding(get: { items }, set: { items = $0 })
    let enabled = ProcessChainBinding.makeEnabledBinding(
      for: legacy,
      fallbackIndex: 0,
      processes: arrayBinding
    )

    #expect(enabled.wrappedValue == true)
    items.removeAll()
    #expect(enabled.wrappedValue == false)
    enabled.wrappedValue = true
    #expect(items.isEmpty)
  }
}
