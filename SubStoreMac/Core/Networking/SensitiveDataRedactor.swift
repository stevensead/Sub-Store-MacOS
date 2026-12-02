import Foundation

enum SensitiveDataRedactor {
  private static let sensitiveKeys = [
    "gistToken",
    "age-secret-key",
    "token",
    "password",
    "url",
  ]

  static func redact(_ text: String) -> String {
    sensitiveKeys.reduce(text) { current, key in
      let escapedKey = NSRegularExpression.escapedPattern(for: key)
      let jsonPattern = #"(?i)(["']\#(escapedKey)["']\s*:\s*)["'][^"']*["']"#
      let queryPattern = #"(?i)(\b\#(escapedKey)=)[^&\s]+"#
      let redactedJSON = current.replacingOccurrences(
        of: jsonPattern,
        with: #"$1"<已脱敏>""#,
        options: .regularExpression
      )
      return redactedJSON.replacingOccurrences(
        of: queryPattern,
        with: "$1<已脱敏>",
        options: .regularExpression
      )
    }
  }
}
