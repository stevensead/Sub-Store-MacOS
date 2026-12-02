import Foundation

enum AppDiagnostics {
  @MainActor
  static func report(appState: AppState) -> String {
    let bundle = Bundle.main
    let version =
      bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "未知"
    let environment = appState.environment
    let profileSecurity =
      appState.currentProfile == nil
      ? "未配置" : appState.currentProfile?.usesInsecureHTTP == true ? "HTTP" : "HTTPS"

    return """
      Sub Store 诊断摘要
      App: \(version) (\(build))
      System: \(ProcessInfo.processInfo.operatingSystemVersionString)
      Locale: \(Locale.current.identifier)
      Backend: \(environment?.backend ?? "未连接")
      Backend Version: \(environment?.version ?? "未知")
      Connection Security: \(profileSecurity)

      此摘要不包含后端地址、Token、私钥、资源内容或设备标识。
      """
  }
}
