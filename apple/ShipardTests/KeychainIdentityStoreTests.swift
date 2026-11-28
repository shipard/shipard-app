import Foundation
import ShipardKit
import Testing

@testable import Shipard

/// Keychain potřebuje identitu aplikace: v simulátoru a v sestavení podepsaném
/// Teamem (vývojový profil) funguje, v ad-hoc sestavení pro macOS (CI, čistý
/// klon) ne — tam se testy přeskočí (docs/troubleshooting.md). S Teamem bere
/// `scripts/test.sh` přeskočení jako chybu; pozná ho podle důvodu, který
/// začíná „Keychain“.
private enum KeychainProbe {
    static let isAvailable: Bool = {
        let store = KeychainIdentityStore(service: "app.shipard.client.tests.probe")
        do {
            try store.save(DeviceIdentity(deviceId: "probe"), for: "probe")
            try store.delete(for: "probe")
            return true
        } catch {
            return false
        }
    }()
}

@Suite("Identity v Keychainu", .enabled(if: KeychainProbe.isAvailable, "Keychain is not available in this build"))
struct KeychainIdentityStoreTests {
    /// Vlastní služba, ať test nesahá na identity aplikace.
    private let store = KeychainIdentityStore(service: "app.shipard.client.tests.\(UUID().uuidString)")
    private let first = "https://firma.shpd.dev/api/v1"
    private let second = "http://10.0.0.5/test-test-test-test/api/v1"

    private func cleanUp() {
        try? store.delete(for: first)
        try? store.delete(for: second)
    }

    @Test("uložení, čtení, přepis a smazání")
    func roundTrip() throws {
        defer { cleanUp() }
        #expect(try store.identity(for: first) == nil)
        #expect(try store.dataSources().isEmpty)

        let key = try SoftwareKeyFactory().generate()
        var identity = DeviceIdentity(deviceId: "996a32b7-a639-4b9e-8223-6630c49b7dfe", key: key.stored)
        try store.save(identity, for: first)
        #expect(try store.identity(for: first) == identity)

        identity.mode = .shared
        identity.name = "Pokladna 2"
        try store.save(identity, for: first)
        #expect(try store.identity(for: first) == identity)
        #expect(try store.dataSources() == [first])

        try store.delete(for: first)
        #expect(try store.identity(for: first) == nil)
        // Smazání neexistující identity chyba není.
        try store.delete(for: first)
    }

    @Test("každý zdroj dat má vlastní položku")
    func separateItems() throws {
        defer { cleanUp() }
        try store.save(DeviceIdentity(deviceId: "a"), for: first)
        try store.save(DeviceIdentity(deviceId: "b", mode: .personal), for: second)

        #expect(try store.identity(for: first)?.deviceId == "a")
        #expect(try store.identity(for: second)?.deviceId == "b")
        #expect(try store.dataSources() == [first, second].sorted())

        // DEVICE_REVOKED maže identitu jen jednoho zdroje dat.
        try store.delete(for: first)
        #expect(try store.identity(for: first) == nil)
        #expect(try store.identity(for: second)?.mode == .personal)
    }

    @Test("služba zařízení nad Keychainem: identita přežije nový start")
    func serviceOverKeychain() async throws {
        defer { cleanUp() }
        let client = DeviceClient(appVersion: "0.0.0-test")
        let service = DeviceService(store: store, keys: SoftwareKeyFactory(), client: client)
        let registration = try await service.register(challenge: "abc", dataSource: first)

        let restarted = DeviceService(store: store, keys: SoftwareKeyFactory(), client: client)
        let state = await restarted.state(for: first)
        #expect(state.deviceId == registration.deviceId)
        #expect(state.hasKey)
        #expect(try await restarted.register(challenge: "abc", dataSource: first).publicKey == registration.publicKey)
    }
}
