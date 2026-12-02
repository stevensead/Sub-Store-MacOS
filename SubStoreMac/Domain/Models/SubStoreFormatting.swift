import Foundation

/// 兼容 10 位 Unix 秒级与 13 位毫秒级时间戳的统一安全解析工具。
/// 真实生产后端中 `SubscriptionFlow.expires` 常返回 10 位秒级时间戳（如 `1909386300`），
/// 而部分记录字段使用 13 位毫秒级时间戳；阈值 `10_000_000_000` 可在 2286 年前精确区分二者。
nonisolated enum SubStoreTimestamp {
  static let millisecondThreshold: Int64 = 10_000_000_000

  static func seconds(from raw: Int64) -> TimeInterval {
    raw > millisecondThreshold ? Double(raw) / 1_000 : Double(raw)
  }

  static func seconds(from raw: Double) -> TimeInterval {
    raw > Double(millisecondThreshold) ? raw / 1_000 : raw
  }

  static func date(from raw: Int64) -> Date {
    Date(timeIntervalSince1970: seconds(from: raw))
  }

  static func date(from raw: Double) -> Date {
    Date(timeIntervalSince1970: seconds(from: raw))
  }
}

/// 严格对齐 Sub-Store Web 端 `flowTransfer.ts` 的 1024 进率流量字节格式化工具。
/// 输出形如 `0 B`、`50 GB`、`578.16 GB`、`1.28 TB`（最多保留两位小数并去除尾随零）。
nonisolated enum SubStoreByteFormatter {
  private static let units = ["B", "KB", "MB", "GB", "TB", "PB", "EB"]

  static func string(fromByteCount bytes: Int64) -> String {
    let isNegative = bytes < 0
    var value = abs(Double(bytes))
    var unitIndex = 0
    while value >= 1_024 && unitIndex < units.count - 1 {
      value /= 1_024
      unitIndex += 1
    }
    let rounded = (value * 100).rounded() / 100
    let numberText = formatDecimal(rounded)
    let sign = isNegative && rounded != 0 ? "-" : ""
    return "\(sign)\(numberText) \(units[unitIndex])"
  }

  private static func formatDecimal(_ value: Double) -> String {
    let centis = Int64((value * 100).rounded())
    let integerPart = centis / 100
    let fractionPart = centis % 100
    if fractionPart == 0 {
      return String(integerPart)
    }
    if fractionPart % 10 == 0 {
      return "\(integerPart).\(fractionPart / 10)"
    }
    return String(format: "%lld.%02lld", integerPart, fractionPart)
  }
}
