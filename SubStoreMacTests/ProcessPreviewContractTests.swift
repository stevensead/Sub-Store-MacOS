import Testing

@testable import SubStoreMac

struct ProcessPreviewContractTests {
  @Test
  func 即时预览会排除关闭项和修改响应处理器() {
    let processes = [
      makeProcess(type: "Flag Operator", id: "flag"),
      makeProcess(type: "Regex Filter", id: "regex"),
      makeProcess(type: "Response Transformer", id: "response"),
    ]

    let result = ProcessPreviewContract.processesForPreview(
      processes,
      excluding: ["regex"]
    )

    #expect(result.map(\.id) == ["flag"])
  }

  @Test
  func 预览选择不会修改原始保存状态() {
    let processes = [
      makeProcess(type: "Flag Operator", id: "enabled", disabled: false),
      makeProcess(type: "Sort Operator", id: "disabled", disabled: true),
    ]

    let result = ProcessPreviewContract.processesForPreview(
      processes,
      excluding: ["enabled"]
    )

    #expect(result.map(\.id) == ["disabled"])
    #expect(result.first?.disabled == true)
    #expect(processes[0].disabled == false)
    #expect(processes[1].disabled == true)
  }

  @Test
  func 无ID扩展处理器仍可参与预览() {
    let process = makeProcess(type: "Future Operator", id: nil)

    #expect(ProcessPreviewContract.canPreview(process))
    #expect(
      ProcessPreviewContract.processesForPreview([process], excluding: ["missing"])
        == [process]
    )
  }

  private func makeProcess(
    type: String,
    id: String?,
    disabled: Bool = false
  ) -> SubscriptionProcess {
    SubscriptionProcess(
      type: type,
      id: id,
      customName: nil,
      args: .null,
      disabled: disabled
    )
  }
}
