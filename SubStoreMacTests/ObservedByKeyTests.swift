import Observation
import Synchronization
import Testing

@testable import SubStoreMac

struct ObservedByKeyTests {
  @Test
  @MainActor
  func 修改单个Key不会触发其他Key的观察通知() {
    let store = ObservedByKey<String, Int>()
    store["alpha"] = 1
    store["beta"] = 2

    let alphaChanged = Mutex(0)
    let betaChanged = Mutex(0)

    withObservationTracking {
      _ = store["alpha"]
    } onChange: {
      alphaChanged.withLock { $0 += 1 }
    }

    withObservationTracking {
      _ = store["beta"]
    } onChange: {
      betaChanged.withLock { $0 += 1 }
    }

    store["alpha"] = 10

    #expect(alphaChanged.withLock { $0 } == 1)
    #expect(betaChanged.withLock { $0 } == 0)
    #expect(store["alpha"] == 10)
    #expect(store["beta"] == 2)
  }

  @Test
  @MainActor
  func 尚未有值前读取的Key在首次写入时仍会收到通知() {
    let store = ObservedByKey<String, String>()
    let notified = Mutex(false)

    let initial = withObservationTracking {
      store["pending-sub"]
    } onChange: {
      notified.withLock { $0 = true }
    }

    #expect(initial == nil)
    #expect(store.hasSlot(forKey: "pending-sub"))

    store["pending-sub"] = "42 GB / 100 GB"
    #expect(notified.withLock { $0 })
    #expect(store["pending-sub"] == "42 GB / 100 GB")
  }

  @Test
  @MainActor
  func 移除单值与清空容器保持槽位语义清晰() {
    let store = ObservedByKey<String, Int>()
    store["a"] = 100
    store["b"] = 200

    let aNotified = Mutex(false)
    withObservationTracking {
      _ = store["a"]
    } onChange: {
      aNotified.withLock { $0 = true }
    }

    store.removeValue(forKey: "a")
    #expect(aNotified.withLock { $0 })
    #expect(store["a"] == nil)
    #expect(store.hasSlot(forKey: "a"))
    #expect(store["b"] == 200)

    store.removeAll(keepingSlots: false)
    #expect(store["b"] == nil)
    #expect(!store.hasSlot(forKey: "a"))
  }
}
