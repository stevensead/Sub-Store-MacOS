import Foundation

enum ShareExpirationDateContract {
  static let minimumBackendVersion = "2.22.6"
  static let minimumMilliseconds: Int64 = 1_000_000_000_000
  static let maximumMilliseconds: Int64 = 9_007_199_254_740_991

  static func milliseconds(for date: Date) -> Int64? {
    let value = date.timeIntervalSince1970 * 1_000
    guard
      value.isFinite,
      value >= Double(minimumMilliseconds),
      value < Double(Int64.max)
    else {
      return nil
    }
    let milliseconds = Int64(value)
    guard milliseconds <= maximumMilliseconds else { return nil }
    return milliseconds
  }

  static func supportsBackendVersion(_ version: String?) -> Bool {
    guard
      let current = components(from: version),
      let minimum = components(from: minimumBackendVersion)
    else {
      return false
    }
    return current.lexicographicallyPrecedes(minimum) == false
  }

  static func formatted(_ date: Date) -> String {
    date.formatted(
      Date.FormatStyle(date: .numeric, time: .shortened)
    )
  }

  private static func components(from version: String?) -> [Int]? {
    guard let version else { return nil }
    let pattern = #"(\d+)(?:\.(\d+))?(?:\.(\d+))?"#
    guard
      let expression = try? NSRegularExpression(pattern: pattern),
      let match = expression.firstMatch(
        in: version,
        range: NSRange(version.startIndex..<version.endIndex, in: version)
      )
    else {
      return nil
    }

    return (1...3).map { index in
      guard
        match.range(at: index).location != NSNotFound,
        let range = Range(match.range(at: index), in: version)
      else {
        return 0
      }
      return Int(version[range]) ?? 0
    }
  }
}
