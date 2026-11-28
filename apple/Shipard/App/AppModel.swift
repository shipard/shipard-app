import Foundation
import Observation
import ShipardKit
import WebKit

/// Kam se má otevřít nové okno prohlížeče.
enum BrowserRoute: Codable, Hashable, Sendable {
    /// Okno, které si vyžádala stránka (`window.open`); WebView už existuje.
    case popup(UUID)
    /// Okno na zadané adrese.
    case address(URL)
}

/// Stav sdílený všemi okny: povolené originy, úložiště WebView osobního
/// profilu a verze aplikace. Logika je v `ShipardKit`, tady se jen skládá.
@MainActor
@Observable
final class AppModel {
    let hostings: [Hosting]
    let version: AppVersion
    private(set) var policy: OriginPolicy

    #if DEBUG
    /// Ruční adresy vývojového serveru (#177 D37) — jen vývojové sestavení.
    private(set) var manualAddresses: [ManualAddress] = []
    #endif

    /// Úložiště osobního profilu (#177 U47). Všechna okna sdílí jedno.
    @ObservationIgnored let dataStore: WKWebsiteDataStore
    /// Skripty a handlery zpráv sdílené všemi WebView.
    @ObservationIgnored let contentController = WKUserContentController()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pendingPopups: [UUID: BrowserModel] = [:]

    private enum Key {
        static let personalProfile = "personalProfileID"
        static let lastVisited = "lastVisitedURL"
        static let manualAddresses = "manualAddresses"
    }

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.version = AppVersion(bundle: bundle)

        // hostings.json je součást sestavení — chyba v něm je chyba sestavení.
        guard
            let url = bundle.url(forResource: "hostings", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let hostings = try? HostingList.decode(data)
        else {
            fatalError("hostings.json is missing or invalid")
        }
        self.hostings = hostings
        self.policy = OriginPolicy(hostings: hostings)
        self.dataStore = WKWebsiteDataStore(forIdentifier: Self.personalProfileID(in: defaults))

        #if DEBUG
        self.manualAddresses = (defaults.stringArray(forKey: Key.manualAddresses) ?? [])
            .compactMap { try? ManualAddress.parse($0).get() }
        rebuildPolicy()
        #endif
    }

    /// UUID osobního profilu vzniká při prvním spuštění.
    private static func personalProfileID(in defaults: UserDefaults) -> UUID {
        if let text = defaults.string(forKey: Key.personalProfile), let id = UUID(uuidString: text) {
            return id
        }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Key.personalProfile)
        return id
    }

    // MARK: - WebView

    func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.userContentController = contentController
        return configuration
    }

    var startURL: URL {
        policy.startURL(lastVisited: defaults.string(forKey: Key.lastVisited)) ?? hostings[0].portal
    }

    func recordVisited(_ url: URL) {
        guard policy.isAllowed(url) else { return }
        defaults.set(url.absoluteString, forKey: Key.lastVisited)
    }

    // MARK: - Okna

    func browser(for route: BrowserRoute?) -> BrowserModel {
        switch route {
        case .popup(let id):
            if let popup = pendingPopups.removeValue(forKey: id) {
                return popup
            }
            // Obnovené okno po restartu: původní WebView už není.
            return BrowserModel(app: self, initialURL: startURL)
        case .address(let url):
            return BrowserModel(app: self, initialURL: policy.isAllowed(url) ? url : startURL)
        case nil:
            return BrowserModel(app: self, initialURL: startURL)
        }
    }

    func registerPopup(_ popup: BrowserModel) -> UUID {
        let id = UUID()
        pendingPopups[id] = popup
        return id
    }

    // MARK: - Ruční adresy (jen Debug)

    #if DEBUG
    func addManualAddress(_ text: String) -> Result<ManualAddress, ManualAddress.Failure> {
        let result = ManualAddress.parse(text)
        if case .success(let address) = result, !manualAddresses.contains(address) {
            manualAddresses.append(address)
            saveManualAddresses()
        }
        return result
    }

    func removeManualAddress(_ address: ManualAddress) {
        manualAddresses.removeAll { $0 == address }
        saveManualAddresses()
    }

    private func saveManualAddresses() {
        defaults.set(manualAddresses.map(\.url.absoluteString), forKey: Key.manualAddresses)
        rebuildPolicy()
    }

    private func rebuildPolicy() {
        policy = OriginPolicy(hostings: hostings, manualOrigins: manualAddresses.map(\.origin))
    }
    #endif
}
