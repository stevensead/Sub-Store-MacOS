import Testing

@testable import SubStoreMac

struct LimitRingTests {
  @Test
  func 整数百分比严格遵守三档色阶阈值() {
    #expect(QuotaLevel.level(forPercent: -10) == .ok)
    #expect(QuotaLevel.level(forPercent: 0) == .ok)
    #expect(QuotaLevel.level(forPercent: 69) == .ok)

    #expect(QuotaLevel.level(forPercent: 70) == .warn)
    #expect(QuotaLevel.level(forPercent: 89) == .warn)

    #expect(QuotaLevel.level(forPercent: 90) == .bad)
    #expect(QuotaLevel.level(forPercent: 100) == .bad)
    #expect(QuotaLevel.level(forPercent: 135) == .bad)
  }

  @Test
  func 小数使用比例边界与异常值安全映射() {
    #expect(QuotaLevel.level(forFraction: 0.0) == .ok)
    #expect(QuotaLevel.level(forFraction: 0.699) == .ok)
    #expect(QuotaLevel.level(forFraction: 0.70) == .warn)
    #expect(QuotaLevel.level(forFraction: 0.899) == .warn)
    #expect(QuotaLevel.level(forFraction: 0.90) == .bad)
    #expect(QuotaLevel.level(forFraction: 1.0) == .bad)
    #expect(QuotaLevel.level(forFraction: 1.25) == .bad)
    #expect(QuotaLevel.level(forFraction: .nan) == .ok)
    #expect(QuotaLevel.level(forFraction: -0.5) == .ok)
  }

  @Test
  func 订阅流量模型可直接映射到正确色阶() {
    let lowFlow = SubscriptionFlow(
      planName: "Standard",
      appURL: nil,
      remainingDays: 20,
      expires: nil,
      total: 1_000,
      usage: .init(upload: 100, download: 300)
    )
    let warnFlow = SubscriptionFlow(
      planName: "Standard",
      appURL: nil,
      remainingDays: 5,
      expires: nil,
      total: 1_000,
      usage: .init(upload: 250, download: 500)
    )
    let criticalFlow = SubscriptionFlow(
      planName: "Standard",
      appURL: nil,
      remainingDays: 1,
      expires: nil,
      total: 1_000,
      usage: .init(upload: 400, download: 550)
    )

    #expect(QuotaLevel.level(forFraction: lowFlow.fractionUsed ?? 0) == .ok)
    #expect(QuotaLevel.level(forFraction: warnFlow.fractionUsed ?? 0) == .warn)
    #expect(QuotaLevel.level(forFraction: criticalFlow.fractionUsed ?? 0) == .bad)
  }
}
