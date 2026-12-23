import Foundation

enum AppDiagnostics {
  @MainActor
  static func report(appState: AppState) -> String {
    let bundle = Bundle.main
    let unknown = L10n.tr("未知")
    let version =
      bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? unknown
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? unknown
    let environment = appState.environment
    let profileSecurity =
      appState.currentProfile == nil
      ? L10n.tr("未配置") : appState.currentProfile?.usesInsecureHTTP == true ? "HTTP" : "HTTPS"

    return """
      \(L10n.tr("Sub Store 诊断摘要"))
      App: \(version) (\(build))
      System: \(ProcessInfo.processInfo.operatingSystemVersionString)
      Locale: \(Locale.current.identifier)
      Backend: \(environment?.backend ?? L10n.tr("未连接"))
      Backend Version: \(environment?.version ?? unknown)
      Connection Security: \(profileSecurity)

      \(L10n.tr("此摘要不包含后端地址、Token、私钥、资源内容或设备标识。"))
      """
  }
}
