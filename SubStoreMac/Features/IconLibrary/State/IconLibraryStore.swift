import Foundation
import Observation

@MainActor
@Observable
final class IconLibraryStore {
  enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
  }

  private enum PreferenceKey {
    static let selectedCollection = "iconLibrary.selectedCollection"
    static let customCollections = "iconLibrary.customCollections"
  }

  private(set) var loadState = LoadState.idle
  private(set) var collection: IconLibraryCollection?
  private(set) var options: [IconCollectionOption]
  var searchText = ""
  var customCollectionURL = ""
  var selectedCollectionURL: String

  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let loader: any IconCollectionLoading
  @ObservationIgnored private var settingsService: SettingsService?
  @ObservationIgnored private var baseURL: URL?
  @ObservationIgnored private var rewriter = GitHubProxyURLRewriter(
    proxyBase: "",
    pattern: ""
  )

  init(
    defaults: UserDefaults = .standard,
    loader: any IconCollectionLoading = IconCollectionService()
  ) {
    self.defaults = defaults
    self.loader = loader
    let custom = Self.customOptions(from: defaults)
    let mergedOptions = Self.mergedOptions(custom + IconCollectionOption.defaults)
    options = mergedOptions
    selectedCollectionURL =
      defaults.string(forKey: PreferenceKey.selectedCollection)
      ?? mergedOptions.first?.url
      ?? ""
  }

  var filteredIcons: [IconLibraryItem] {
    guard let icons = collection?.icons else { return [] }
    guard !searchText.isEmpty else { return icons }
    return icons.filter {
      $0.name.localizedCaseInsensitiveContains(searchText)
    }
  }

  var proxyIsActive: Bool {
    let candidate = IconCollectionOption.defaults.first?.url ?? ""
    return rewriter.rewrite(candidate) != candidate
  }

  func configure(
    client: any APIClient,
    baseURL: URL?
  ) {
    self.baseURL = baseURL
    settingsService = SettingsService(client: client)
  }

  func loadInitial() async {
    await loadRemotePreferences()
    await loadSelectedCollection()
  }

  func selectCollection(_ url: String) async {
    selectedCollectionURL = url
    defaults.set(url, forKey: PreferenceKey.selectedCollection)
    await loadSelectedCollection()
  }

  func loadCustomCollection() async {
    let value = customCollectionURL.trimmingCharacters(in: .whitespacesAndNewlines)
    guard GitHubProxyURLRewriter.isHTTPURL(value) else {
      loadState = .failed(IconLibraryError.invalidCollectionURL.localizedDescription)
      return
    }
    selectedCollectionURL = value
    await loadSelectedCollection(addAsCustom: true)
  }

  func resetCollections() async {
    options = IconCollectionOption.defaults
    defaults.removeObject(forKey: PreferenceKey.customCollections)
    selectedCollectionURL = options.first?.url ?? ""
    defaults.set(selectedCollectionURL, forKey: PreferenceKey.selectedCollection)
    customCollectionURL = ""
    await loadSelectedCollection()
  }

  func displayURL(for item: IconLibraryItem) -> URL? {
    URL(string: rewriter.rewrite(item.url))
  }

  private func loadSelectedCollection(addAsCustom: Bool = false) async {
    guard GitHubProxyURLRewriter.isHTTPURL(selectedCollectionURL) else {
      loadState = .failed(IconLibraryError.invalidCollectionURL.localizedDescription)
      return
    }
    guard let url = URL(string: rewriter.rewrite(selectedCollectionURL)) else {
      loadState = .failed(IconLibraryError.invalidCollectionURL.localizedDescription)
      return
    }
    loadState = .loading
    do {
      let collection = try await loader.load(from: url, timeout: 50)
      try Task.checkCancellation()
      self.collection = collection
      loadState = collection.icons.isEmpty ? .empty : .loaded
      defaults.set(selectedCollectionURL, forKey: PreferenceKey.selectedCollection)
      if addAsCustom {
        addCustomOption(
          IconCollectionOption(name: collection.name, url: selectedCollectionURL)
        )
      }
    } catch IconLibraryError.canceled {
      return
    } catch is CancellationError {
      return
    } catch {
      collection = nil
      loadState = .failed(error.localizedDescription)
    }
  }

  private func loadRemotePreferences() async {
    guard let baseURL, let settingsService else { return }
    guard let settings = try? await settingsService.get(baseURL: baseURL) else { return }
    rewriter = GitHubProxyURLRewriter(
      proxyBase: settings.string("githubProxy"),
      pattern: settings.string("githubProxyRegex")
    )
  }

  private func addCustomOption(_ option: IconCollectionOption) {
    let custom = Self.mergedOptions(
      [option]
        + options.filter { candidate in
          !IconCollectionOption.defaults.contains { $0.url == candidate.url }
        }
    )
    options = Self.mergedOptions(custom + IconCollectionOption.defaults)
    if let data = try? JSONEncoder().encode(custom) {
      defaults.set(data, forKey: PreferenceKey.customCollections)
    }
  }

  private static func customOptions(from defaults: UserDefaults) -> [IconCollectionOption] {
    guard
      let data = defaults.data(forKey: PreferenceKey.customCollections),
      let values = try? JSONDecoder().decode([IconCollectionOption].self, from: data)
    else {
      return []
    }
    return values
  }

  private static func mergedOptions(_ values: [IconCollectionOption])
    -> [IconCollectionOption]
  {
    var seen = Set<String>()
    return values.filter { seen.insert($0.url).inserted }
  }
}
