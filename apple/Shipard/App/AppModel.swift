import Foundation
import Observation
import ShipardKit
import WebKit

#if !os(macOS)
import UIKit
#endif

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

    /// Identity zařízení a podepsaná volání serveru (#177 D39, U46).
    @ObservationIgnored let devices: DeviceService

    /// Úložiště osobního profilu (#177 U47). Všechna okna sdílí jedno.
    @ObservationIgnored let dataStore: WKWebsiteDataStore
    /// Skripty a handlery zpráv sdílené všemi WebView.
    @ObservationIgnored let contentController = WKUserContentController()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pendingPopups: [UUID: BrowserModel] = [:]
    @ObservationIgnored private var bridgeHandler: BridgeMessageHandler?

    private enum Key {
        static let personalProfile = "personalProfileID"
        static let lastVisited = "lastVisitedURL"
        static let manualAddresses = "manualAddresses"
    }

    /// - Parameters:
    ///   - dataStore: jen pro testy; aplikace používá úložiště osobního profilu.
    ///   - devices: jen pro testy; aplikace drží identity v Keychainu a klíče
    ///     v Secure Enclave.
    init(
        bundle: Bundle = .main,
        defaults: UserDefaults = .standard,
        dataStore: WKWebsiteDataStore? = nil,
        devices: DeviceService? = nil
    ) {
        self.defaults = defaults
        let version = AppVersion(bundle: bundle)
        self.version = version
        self.devices = devices ?? DeviceService(
            store: KeychainIdentityStore(),
            keys: SystemKeyFactory(),
            client: DeviceClient(appVersion: version.version)
        )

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
        self.dataStore = dataStore ?? WKWebsiteDataStore(forIdentifier: Self.personalProfileID(in: defaults))

        #if DEBUG
        self.manualAddresses = (defaults.stringArray(forKey: Key.manualAddresses) ?? [])
            .compactMap { try? ManualAddress.parse($0).get() }
        self.policy = OriginPolicy(hostings: hostings, manualOrigins: manualAddresses.map(\.origin))
        #endif

        installBridge()
    }

    /// UUID osobního profilu WebView (#177 U47).
    var personalProfileID: UUID {
        Self.personalProfileID(in: defaults)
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

    // MARK: - Most

    /// Platforma pro `info` (kontrakt §3.1); iPad od iPhonu rozliší jen UIKit.
    private static var platform: DevicePlatform {
        #if os(macOS)
        .macos
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? .ipados : .ios
        #endif
    }

    /// Handler zpráv a obálka `window.shipardNative` pro všechna WebView.
    private func installBridge() {
        let dispatcher = BridgeDispatcher(
            environment: .current(version: version, platform: Self.platform),
            devices: devices
        )
        let handler = BridgeMessageHandler(dispatcher: dispatcher) { [weak self] in
            // Bez modelu aplikace není povolený žádný origin.
            self?.policy ?? OriginPolicy(hostings: [])
        }
        bridgeHandler = handler
        contentController.addScriptMessageHandler(handler, contentWorld: .page, name: BridgeScript.handlerName)
        installBridgeScript()
    }

    /// Obálka nese seznam povolených originů — po jeho změně se vkládá znovu.
    /// Už načtené stránky ji dostanou po novém načtení; nativní kontrola původu
    /// platí hned.
    private func installBridgeScript() {
        contentController.removeAllUserScripts()
        guard let source = try? BridgeScript.source(policy: policy) else {
            assertionFailure("bridge.js is missing from ShipardKit resources")
            return
        }
        contentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)
        )
    }

    /// Hlavní rámec načetl stránku. Aplikace synchronizuje sama jednou po
    /// startu — při prvním načtení stránky zdroje dat, pro který má klíč (U46).
    func pageLoaded(_ url: URL) {
        guard let dataSource = DataSourceAddress.resolve(pageURL: url, policy: policy) else { return }
        Task { [devices] in
            await devices.autoSyncIfNeeded(dataSource: dataSource)
        }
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
        installBridgeScript()
    }
    #endif
}
