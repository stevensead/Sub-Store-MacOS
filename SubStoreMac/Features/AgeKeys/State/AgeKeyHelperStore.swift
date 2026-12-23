import Foundation
import Observation

protocol AgeKeyOperating: Sendable {
  func generateKeyPair(type: AgeKeyType, baseURL: URL) async throws -> AgeKeyPair
  func derivePublicKey(secretKey: String, baseURL: URL) async throws -> AgePublicKey
}

extension AgeService: AgeKeyOperating {}

enum AgeKeyApplyMode: Equatable, Sendable {
  case publicKey
  case secretKey
}

@MainActor
@Observable
final class AgeKeyHelperStore {
  var secretKey = ""
  var publicKey = ""
  private(set) var isBusy = false
  private(set) var errorMessage: String?
  var keyType = AgeKeyType.x25519

  @ObservationIgnored private let service: any AgeKeyOperating
  @ObservationIgnored private var baseURL: URL?

  init(service: any AgeKeyOperating = AgeService(client: URLSessionAPIClient())) {
    self.service = service
  }

  func configure(baseURL: URL?, initialValue: String, mode: AgeKeyApplyMode) {
    self.baseURL = baseURL
    if mode == .secretKey {
      secretKey = initialValue
    } else {
      publicKey = initialValue
    }
    errorMessage = nil
  }

  func generate() async {
    isBusy = true
    errorMessage = nil
    defer { isBusy = false }
    do {
      guard let baseURL else { throw AgeKeyHelperError.missingConnection }
      let pair = try await service.generateKeyPair(type: keyType, baseURL: baseURL)
      try Task.checkCancellation()
      secretKey = pair.secretKey
      publicKey = pair.publicKey
    } catch is CancellationError {
      return
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func derive() async {
    let normalizedSecret = secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedSecret.isEmpty else {
      errorMessage = L10n.tr("请先输入 age 解密私钥")
      return
    }
    isBusy = true
    errorMessage = nil
    defer { isBusy = false }
    do {
      guard let baseURL else { throw AgeKeyHelperError.missingConnection }
      let result = try await service.derivePublicKey(
        secretKey: normalizedSecret,
        baseURL: baseURL
      )
      try Task.checkCancellation()
      publicKey = result.publicKey
    } catch is CancellationError {
      return
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func appliedValue(for mode: AgeKeyApplyMode) -> String {
    let value = mode == .secretKey ? secretKey : publicKey
    return value.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

private enum AgeKeyHelperError: LocalizedError {
  case missingConnection

  var errorDescription: String? {
    L10n.tr("尚未连接后端，无法执行 age 密钥操作")
  }
}
