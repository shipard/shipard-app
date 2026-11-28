import Foundation
import Testing
import WebKit

@testable import Shipard

@MainActor
@Suite("Aplikace")
struct AppModelTests {
    /// Vlastní úložiště nastavení, ať test nesahá na nastavení aplikace.
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "app.shipard.client.tests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test("hostings.json ze sestavení a startovní adresa")
    func startsAtPortal() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let app = AppModel(defaults: defaults)
        #expect(app.hostings.map(\.baseDomain) == ["shpd.dev"])
        #expect(app.startURL.absoluteString == "https://home.shpd.dev/")

        // Osobní profil vzniká při prvním spuštění a drží se (#177 U47).
        let profile = try #require(defaults.string(forKey: "personalProfileID").flatMap(UUID.init(uuidString:)))
        #expect(app.dataStore.identifier == profile)
        #expect(AppModel(defaults: defaults).dataStore.identifier == profile)

        // Test si profil založil sám — úložiště po sobě uklidí.
        defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: profile) } }

        app.recordVisited(URL(string: "https://firma.shpd.dev/app/")!)
        #expect(app.startURL.absoluteString == "https://firma.shpd.dev/app/")
        app.recordVisited(URL(string: "https://example.com/")!)
        #expect(app.startURL.absoluteString == "https://firma.shpd.dev/app/")
    }

    @Test("verze je z Info.plist aplikace")
    func version() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let app = AppModel(defaults: defaults, dataStore: .nonPersistent())
        #expect(app.version.version == Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        #expect(app.version.build == Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
        #expect(!app.version.version.isEmpty)
    }
}
