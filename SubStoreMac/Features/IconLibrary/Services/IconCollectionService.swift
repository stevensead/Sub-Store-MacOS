import Foundation

protocol IconCollectionLoading: Sendable {
  func load(from url: URL, timeout: TimeInterval) async throws -> IconLibraryCollection
}

struct IconCollectionService: IconCollectionLoading, Sendable {
  private static let maximumPayloadSize = 20 * 1_024 * 1_024

  let session: URLSession

  init(session: URLSession = .shared) {
    self.session = session
  }

  func load(from url: URL, timeout: TimeInterval = 50) async throws
    -> IconLibraryCollection
  {
    guard GitHubProxyURLRewriter.isHTTPURL(url.absoluteString) else {
      throw IconLibraryError.invalidCollectionURL
    }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    do {
      let (data, response) = try await session.data(for: request)
      guard let response = response as? HTTPURLResponse else {
        throw IconLibraryError.invalidResponse
      }
      guard (200..<300).contains(response.statusCode) else {
        throw IconLibraryError.httpStatus(response.statusCode)
      }
      return try decode(data, sourceURL: url)
    } catch is CancellationError {
      throw IconLibraryError.canceled
    } catch let error as IconLibraryError {
      throw error
    } catch let error as URLError where error.code == .cancelled {
      throw IconLibraryError.canceled
    } catch {
      throw IconLibraryError.transport(error.localizedDescription)
    }
  }

  func decode(_ data: Data, sourceURL: URL) throws -> IconLibraryCollection {
    guard data.count <= Self.maximumPayloadSize else {
      throw IconLibraryError.payloadTooLarge
    }
    guard
      let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rawIcons = object["icons"] as? [[String: Any]]
    else {
      throw IconLibraryError.invalidCollection
    }
    let icons = rawIcons.compactMap { object -> IconLibraryItem? in
      guard
        let url = object["url"] as? String,
        !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        return nil
      }
      let name =
        nonempty(object["name"] as? String)
        ?? nonempty(URL(string: url)?.deletingPathExtension().lastPathComponent)
        ?? L10n.tr("未命名图标")
      return IconLibraryItem(name: name, url: url, systemImage: nil)
    }
    guard !rawIcons.isEmpty ? !icons.isEmpty : true else {
      throw IconLibraryError.invalidCollection
    }
    return IconLibraryCollection(
      name: nonempty(object["name"] as? String)
        ?? sourceURL.host
        ?? L10n.tr("自定义图标仓库"),
      description: (object["description"] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        ?? "",
      icons: icons
    )
  }

  private func nonempty(_ value: String?) -> String? {
    let value = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return value.isEmpty ? nil : value
  }
}
