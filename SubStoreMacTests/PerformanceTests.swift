import XCTest

@testable import SubStoreMac

final class PerformanceTests: XCTestCase {
  func test五百条定义导入分类性能() throws {
    let values = (0..<500).map { index in
      [
        "name": "subscription-\(index)",
        "source": "remote",
        "url": "https://example.com/\(index)",
      ]
    }
    let data = try JSONSerialization.data(withJSONObject: values)

    measure {
      for _ in 0..<100 {
        XCTAssertEqual(
          ResourceImportClassifier.classify(data: data, filename: "subscriptions.json"),
          .subscriptions
        )
      }
    }
  }
}
