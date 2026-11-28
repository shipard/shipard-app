import Foundation
import Testing

@testable import ShipardKit

/// Identita zařízení a podepsaná volání proti falešnému serveru (#177 U49).
@Suite("Zařízení a server")
struct DeviceServiceTests {
    private let server = FakeDeviceServer()
    private let store = InMemoryIdentityStore()
    private let service: DeviceService

    init() {
        service = DeviceService(store: store, keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
    }

    private var dataSource: String { server.dataSource }

    /// Podepíše registraci a nechá „administrátora“ zařízení zaregistrovat.
    @discardableResult
    private func registerOnServer(mode: String = "personal", name: String = "Pokladna 2") async throws -> DeviceRegistration {
        let registration = try await service.register(challenge: "register-challenge", dataSource: dataSource)
        server.register(deviceId: registration.deviceId, publicKey: registration.publicKey, mode: mode, name: name)
        return registration
    }

    private func bridgeError(_ body: () async throws -> Void) async -> BridgeError? {
        do {
            try await body()
            return nil
        } catch {
            return error as? BridgeError
        }
    }

    // MARK: - Identita

    @Test("deviceId vzniká při první práci se zdrojem dat a drží se")
    func deviceIdIsCreatedOnce() async {
        #expect(store.dataSources().isEmpty)
        let first = await service.state(for: dataSource)
        let second = await service.state(for: dataSource)

        #expect(first.deviceId == second.deviceId)
        #expect(first.deviceId == first.deviceId.lowercased())
        #expect(UUID(uuidString: first.deviceId) != nil)
        #expect(first.mode == .unregistered)
        #expect(!first.hasKey)
        #expect(first.keyStorage == .keychain)
        #expect(store.identity(for: dataSource)?.deviceId == first.deviceId)
    }

    @Test("každý zdroj dat má vlastní identitu")
    func identityPerDataSource() async throws {
        let other = "http://10.0.0.5/test-test-test-test/api/v1"
        let here = try await service.register(challenge: "a", dataSource: dataSource)
        let there = try await service.register(challenge: "a", dataSource: other)

        #expect(here.deviceId != there.deviceId)
        #expect(here.publicKey != there.publicKey)
        #expect(store.dataSources() == [dataSource, other].sorted())
    }

    @Test("úložiště v paměti drží identity zvlášť")
    func inMemoryStore() {
        let store = InMemoryIdentityStore()
        store.save(DeviceIdentity(deviceId: "a", mode: .shared, name: "A"), for: "https://a.shpd.dev/api/v1")
        store.save(DeviceIdentity(deviceId: "b"), for: "https://b.shpd.dev/api/v1")

        #expect(store.identity(for: "https://a.shpd.dev/api/v1")?.mode == .shared)
        #expect(store.identity(for: "https://b.shpd.dev/api/v1")?.deviceId == "b")
        #expect(store.identity(for: "https://c.shpd.dev/api/v1") == nil)

        store.delete(for: "https://a.shpd.dev/api/v1")
        #expect(store.identity(for: "https://a.shpd.dev/api/v1") == nil)
        #expect(store.dataSources() == ["https://b.shpd.dev/api/v1"])
    }

    @Test("identita se ukládá jako JSON a klíč se z ní obnoví")
    func identityCoding() throws {
        let key = try SoftwareKeyFactory().generate()
        let identity = DeviceIdentity(deviceId: "996a32b7-a639-4b9e-8223-6630c49b7dfe", key: key.stored, mode: .shared, name: "Pokladna 2")
        let decoded = try JSONDecoder().decode(DeviceIdentity.self, from: JSONEncoder().encode(identity))

        #expect(decoded == identity)
        let restored = try SoftwareKeyFactory().restore(try #require(decoded.key))
        #expect(restored.publicKeyDER == key.publicKeyDER)
    }

    // MARK: - device.register

    @Test("register podepíše výzvu klíčem zařízení a server nevolá")
    func register() async throws {
        let deviceId = await service.state(for: dataSource).deviceId
        let registration = try await service.register(challenge: "p3mX0uJ8m1nq2Yb7c5VtR9kLwZ4aQeH6sD0fGiNoPxE", dataSource: dataSource)

        #expect(registration.deviceId == deviceId)
        #expect(DeviceSigner.verify(
            signature: registration.signature,
            publicKey: registration.publicKey,
            purpose: .register,
            deviceId: deviceId,
            challenge: "p3mX0uJ8m1nq2Yb7c5VtR9kLwZ4aQeH6sD0fGiNoPxE"
        ))
        #expect(server.requests.isEmpty)

        // Metoda jen podepisuje — stav přinese až sync.
        let state = await service.state(for: dataSource)
        #expect(state.mode == .unregistered)
        #expect(state.hasKey)
    }

    @Test("klíč vzniká jednou")
    func keyIsCreatedOnce() async throws {
        let first = try await service.register(challenge: "one", dataSource: dataSource)
        let second = try await service.register(challenge: "two", dataSource: dataSource)

        #expect(first.publicKey == second.publicKey)
        #expect(first.deviceId == second.deviceId)
        #expect(first.signature != second.signature)
    }

    // MARK: - device.sync

    @Test("sync: pořadí volání, hlavičky a nová výzva pro každé")
    func syncSequence() async throws {
        let registration = try await registerOnServer(mode: "shared")
        try await service.sync(dataSource: dataSource)

        let requests = server.requests
        #expect(requests.map { "\($0.method) \($0.path)" } == [
            "POST /_devices/challenge", "GET /_devices/self",
            "POST /_devices/challenge", "PUT /_devices/self/peripherals",
            "POST /_devices/challenge", "GET /_devices/printer-profiles",
        ])

        // Výzvy: správný účel a zařízení, bez session a bez hlaviček zařízení.
        let challenges = requests.filter { $0.path == "/_devices/challenge" }
        #expect(challenges.map { $0.body?["purpose"] } == ["self", "peripherals", "printer-profiles"])
        #expect(challenges.allSatisfy { $0.body?["deviceId"] == .string(registration.deviceId) })
        #expect(challenges.allSatisfy { $0.headers["X-Shipard-Device"] == nil && $0.headers["Cookie"] == nil })

        // Podepsaná volání: všechny čtyři hlavičky a pro každé jiná výzva.
        let signed = requests.filter { $0.path != "/_devices/challenge" }
        #expect(signed.allSatisfy { $0.headers["X-Shipard-Device"] == registration.deviceId })
        #expect(signed.allSatisfy { $0.headers["X-Shipard-App-Version"] == "0.1.0" })
        #expect(signed.allSatisfy { !($0.headers["X-Shipard-Signature"] ?? "").isEmpty })
        #expect(signed.allSatisfy { $0.headers["Cookie"] == nil && $0.headers["Authorization"] == nil })
        #expect(Set(signed.compactMap { $0.headers["X-Shipard-Challenge"] }).count == 3)

        // Aplikace v 5a periferie nemá; seznam je vždy úplný.
        #expect(signed[1].body == ["peripherals": []])
        #expect(server.appVersion(of: registration.deviceId) == "0.1.0")
    }

    @Test("sync uloží režim a název a katalog profilů")
    func syncStoresState() async throws {
        try await registerOnServer(mode: "shared", name: "Pokladna 2")
        try await service.sync(dataSource: dataSource)

        #expect(await service.state(for: dataSource).mode == .shared)
        #expect(store.identity(for: dataSource)?.name == "Pokladna 2")
        #expect(await service.printerProfiles(for: dataSource)?.arrayValue?.first?["id"] == "escpos-80-cp852")
    }

    @Test("bez klíče je NOT_REGISTERED bez volání serveru")
    func syncWithoutKey() async {
        _ = await service.state(for: dataSource)
        let error = await bridgeError { try await service.sync(dataSource: dataSource) }

        #expect(error?.code == .notRegistered)
        #expect(server.requests.isEmpty)
    }

    @Test("DEVICE_UNKNOWN je NOT_REGISTERED; identita zůstává")
    func deviceUnknown() async throws {
        // Klíč je, ale server zařízení nezná (registrace na serveru neproběhla).
        let registration = try await service.register(challenge: "x", dataSource: dataSource)
        let error = await bridgeError { try await service.sync(dataSource: dataSource) }

        #expect(error?.code == .notRegistered)
        #expect(store.identity(for: dataSource)?.deviceId == registration.deviceId)
        #expect(store.identity(for: dataSource)?.key != nil)
        #expect(server.requests.map(\.path) == ["/_devices/challenge"])
    }

    @Test("DEVICE_UNKNOWN po dřívější registraci vrátí režim na unregistered")
    func deviceUnknownResetsMode() async throws {
        let registration = try await registerOnServer(mode: "shared")
        try await service.sync(dataSource: dataSource)
        #expect(await service.state(for: dataSource).mode == .shared)

        server.override("/_devices/challenge", with: FakeDeviceServer.error(401, "DEVICE_UNKNOWN"))
        let error = await bridgeError { try await service.sync(dataSource: dataSource) }

        #expect(error?.code == .notRegistered)
        let state = await service.state(for: dataSource)
        #expect(state.mode == .unregistered)
        #expect(state.deviceId == registration.deviceId)
        #expect(state.hasKey)
    }

    @Test("DEVICE_REVOKED smaže identitu jen tohoto zdroje dat")
    func deviceRevoked() async throws {
        let other = "http://10.0.0.5/test-test-test-test/api/v1"
        let elsewhere = try await service.register(challenge: "x", dataSource: other)

        let registration = try await registerOnServer()
        try await service.sync(dataSource: dataSource)
        server.revoke(deviceId: registration.deviceId)

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.code == .deviceRevoked)
        #expect(store.identity(for: dataSource) == nil)
        #expect(await service.printerProfiles(for: dataSource) == nil)

        // Jiný zdroj dat se nemění.
        #expect(store.identity(for: other)?.deviceId == elsewhere.deviceId)

        // Nová práce se zdrojem dat = nové deviceId a nový klíč.
        let fresh = await service.state(for: dataSource)
        #expect(fresh.deviceId != registration.deviceId)
        #expect(fresh.mode == .unregistered)
        #expect(!fresh.hasKey)
        let again = try await service.register(challenge: "y", dataSource: dataSource)
        #expect(again.publicKey != registration.publicKey)
    }

    @Test("selhání katalogu profilů synchronizaci neshodí")
    func catalogFailureIsNotFatal() async throws {
        try await registerOnServer(mode: "personal")
        server.override("/_devices/printer-profiles", with: FakeDeviceServer.error(500, "INTERNAL_ERROR"))

        try await service.sync(dataSource: dataSource)
        #expect(await service.state(for: dataSource).mode == .personal)
        #expect(await service.printerProfiles(for: dataSource) == nil)
    }

    @Test("jiná chyba serveru je SERVER_ERROR s details")
    func serverError() async throws {
        try await registerOnServer()
        server.override("/_devices/self", with: FakeDeviceServer.error(500, "INTERNAL_ERROR"))

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.code == .serverError)
        #expect(error?.details == ["status": 500, "code": "INTERNAL_ERROR"])
    }

    @Test("odpověď mimo obálku je SERVER_ERROR bez kódu")
    func nonEnvelopeResponse() async throws {
        try await registerOnServer()
        server.override("/_devices/self", with: .text(status: 502, "<html>Bad Gateway</html>"))

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.code == .serverError)
        #expect(error?.details == ["status": 502, "code": .null])
    }

    @Test("výzva bez hodnoty je SERVER_ERROR")
    func missingChallenge() async throws {
        try await registerOnServer()
        server.override("/_devices/challenge", with: .json(status: 200, ["success": true, "data": [:]]))

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.code == .serverError)
        #expect(error?.details == ["status": 200, "code": .null])
    }

    @Test("limit výzev serveru je SERVER_ERROR s kódem RATE_LIMITED")
    func rateLimited() async throws {
        try await registerOnServer()
        server.override("/_devices/challenge", with: FakeDeviceServer.error(429, "RATE_LIMITED"))

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.details == ["status": 429, "code": "RATE_LIMITED"])
    }

    @Test("nedostupný server je NETWORK_ERROR", arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotConnectToHost])
    func networkError(code: URLError.Code) async throws {
        let registration = try await registerOnServer()
        server.override("/_devices/challenge", with: .networkError(code))

        let error = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(error?.code == .networkError)
        // Výpadek sítě na identitě nic nemění.
        #expect(store.identity(for: dataSource)?.deviceId == registration.deviceId)
    }

    @Test("souběžný sync téhož zdroje dat běží jednou")
    func concurrentSyncIsCoalesced() async throws {
        try await registerOnServer()

        async let first: Void = service.sync(dataSource: dataSource)
        async let second: Void = service.sync(dataSource: dataSource)
        async let third: Void = service.sync(dataSource: dataSource)
        _ = try await (first, second, third)

        #expect(server.requests.filter { $0.path == "/_devices/self" }.count == 1)

        // Další volání po dokončení už synchronizuje znovu.
        try await service.sync(dataSource: dataSource)
        #expect(server.requests.filter { $0.path == "/_devices/self" }.count == 2)
    }

    @Test("automatický sync jednou po startu a jen s klíčem")
    func autoSync() async throws {
        // Bez klíče se server nevolá.
        let fresh = DeviceService(store: InMemoryIdentityStore(), keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
        await fresh.autoSyncIfNeeded(dataSource: dataSource)
        #expect(server.requests.isEmpty)

        // „Po startu“: nová služba nad úložištěm s klíčem.
        try await registerOnServer(mode: "shared")
        let restarted = DeviceService(store: store, keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
        await restarted.autoSyncIfNeeded(dataSource: dataSource)
        await restarted.autoSyncIfNeeded(dataSource: dataSource)

        #expect(server.requests.filter { $0.path == "/_devices/self" }.count == 1)
        #expect(await restarted.state(for: dataSource).mode == .shared)
    }

    @Test("automatický sync chybu nepropaguje")
    func autoSyncSwallowsErrors() async throws {
        try await registerOnServer()
        server.setOffline(true)
        let restarted = DeviceService(store: store, keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
        await restarted.autoSyncIfNeeded(dataSource: dataSource)
        #expect(await restarted.state(for: dataSource).hasKey)
    }

    // MARK: - Bez Keychainu

    @Test("bez úložiště info funguje, registrace je INTERNAL_ERROR")
    func unavailableStore() async {
        let service = DeviceService(store: UnavailableIdentityStore(), keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())

        // deviceId se drží aspoň po dobu běhu.
        let first = await service.state(for: dataSource)
        let second = await service.state(for: dataSource)
        #expect(first.deviceId == second.deviceId)

        let error = await bridgeError { _ = try await service.register(challenge: "x", dataSource: dataSource) }
        #expect(error?.code == .internalError)
        #expect(error?.message.contains("Keychain") == true)

        let syncError = await bridgeError { try await service.sync(dataSource: dataSource) }
        #expect(syncError?.code == .notRegistered)
        #expect(server.requests.isEmpty)
    }

    // MARK: - Klient

    @Test("klient: efemérní session s limitem 15 s")
    func clientSession() {
        let session = DeviceClient.makeSession()
        #expect(DeviceClient.timeout == 15)
        #expect(session.configuration.timeoutIntervalForRequest == 15)
        #expect(session.configuration.httpCookieStorage == nil)
        #expect(session.configuration.urlCache == nil)
        #expect(session.configuration.httpShouldSetCookies == false)
    }

    @Test("falešný server odmítne špatný podpis a použitou výzvu")
    func fakeServerVerifies() async throws {
        let registration = try await registerOnServer()
        let client = FakeDeviceServer.client()
        let foreignKey = try SoftwareKeyFactory().generate()

        await #expect(throws: DeviceClientError.server(status: 401, code: "SIGNATURE_INVALID")) {
            _ = try await client.signedCall(
                "GET", "/_devices/self", purpose: .selfState,
                dataSource: dataSource, deviceId: registration.deviceId, key: foreignKey
            )
        }
        // Výzva s jiným účelem, než má endpoint.
        await #expect(throws: DeviceClientError.server(status: 401, code: "CHALLENGE_INVALID")) {
            _ = try await client.signedCall(
                "GET", "/_devices/self", purpose: .peripherals,
                dataSource: dataSource, deviceId: registration.deviceId, key: foreignKey
            )
        }
    }
}

@Suite("Most: device.register a device.sync")
struct DeviceBridgeTests {
    private let server = FakeDeviceServer()
    private let store = InMemoryIdentityStore()
    private let dispatcher: BridgeDispatcher
    private let policy = TestHostings.debug("http://10.0.0.5/")

    init() {
        let devices = DeviceService(store: store, keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
        dispatcher = BridgeDispatcher(environment: TestEnvironment.mac, devices: devices)
    }

    private func call(_ message: JSONValue, from page: String? = nil) async -> BridgeResponse {
        await dispatcher.handle(message: message, context: .page(page ?? server.pageURL), policy: policy)
    }

    @Test("info na stránce zdroje dat nese identitu a capability device")
    func info() async {
        let info = await call(["method": "info"]).result
        #expect(info?["dataSource"] == .string(server.dataSource))
        #expect(info?["deviceId"]?.stringValue == store.identity(for: server.dataSource)?.deviceId)
        #expect(info?["deviceId"]?.stringValue != nil)
        #expect(info?["keyStorage"] == "keychain")
        #expect(info?["mode"] == "unregistered")
        #expect(info?["profile"] == .null)
        #expect(info?["capabilities"] == ["device"])
    }

    @Test("device.register vrací tvar §3.2 shodný s info.deviceId")
    func register() async {
        let deviceId = await call(["method": "info"]).result?["deviceId"]?.stringValue
        let result = await call(["method": "device.register", "params": ["challenge": "abc"]]).result

        #expect(Set(result?.objectValue?.keys.map { $0 } ?? []) == ["deviceId", "algorithm", "publicKey", "signature"])
        #expect(result?["algorithm"] == "ES256")
        #expect(result?["deviceId"]?.stringValue == deviceId)
        #expect(DeviceSigner.verify(
            signature: result?["signature"]?.stringValue ?? "",
            publicKey: result?["publicKey"]?.stringValue ?? "",
            purpose: .register,
            deviceId: deviceId ?? "",
            challenge: "abc"
        ))
    }

    @Test("challenge musí být neprázdný řetězec", arguments: [
        JSONValue.object([:]),
        ["challenge": ""],
        ["challenge": 5],
        ["challenge": .null],
        ["challenge": ["x"]],
    ])
    func registerInvalidParams(params: JSONValue) async {
        #expect(await call(["method": "device.register", "params": params]).error?.code == .invalidParams)
        #expect(await call(["method": "device.register"]).error?.code == .invalidParams)
    }

    @Test("metody device.* mimo zdroj dat jsou NOT_SUPPORTED")
    func outsideDataSource() async {
        let page = "http://10.0.0.5/_dev/bridge"
        #expect(await call(["method": "device.register", "params": ["challenge": "abc"]], from: page).error?.code == .notSupported)
        #expect(await call(["method": "device.sync"], from: page).error?.code == .notSupported)
        #expect(store.dataSources().isEmpty)
    }

    @Test("registrace celá: register → server → sync vrátí info s režimem")
    func fullRegistration() async {
        let signed = await call(["method": "device.register", "params": ["challenge": "abc"]]).result
        server.register(
            deviceId: signed?["deviceId"]?.stringValue ?? "",
            publicKey: signed?["publicKey"]?.stringValue ?? "",
            mode: "shared"
        )

        let info = await call(["method": "device.sync"]).result
        #expect(info?["mode"] == "shared")
        #expect(info?["apiVersion"] == 1)
        #expect(info?["deviceId"] == signed?["deviceId"])
        #expect(info?["capabilities"] == ["device"])
        // Profily přinese task 6.
        #expect(info?["profile"] == .null)
        #expect(await call(["method": "info"]).result?["mode"] == "shared")
    }

    @Test("device.sync bez registrace je NOT_REGISTERED")
    func syncNotRegistered() async {
        #expect(await call(["method": "device.sync"]).error?.code == .notRegistered)
        #expect(server.requests.isEmpty)
    }

    @Test("zneplatnění: sync vrátí DEVICE_REVOKED a info nové deviceId")
    func revoked() async {
        let signed = await call(["method": "device.register", "params": ["challenge": "abc"]]).result
        let deviceId = signed?["deviceId"]?.stringValue ?? ""
        server.register(deviceId: deviceId, publicKey: signed?["publicKey"]?.stringValue ?? "")
        _ = await call(["method": "device.sync"])
        server.revoke(deviceId: deviceId)

        #expect(await call(["method": "device.sync"]).error?.code == .deviceRevoked)
        let info = await call(["method": "info"]).result
        #expect(info?["mode"] == "unregistered")
        #expect(info?["deviceId"]?.stringValue != deviceId)
    }
}

@Suite("Podpis zařízení")
struct DeviceSignerTests {
    @Test("podepisovaný řetězec")
    func signingString() {
        #expect(DeviceSigner.signingString(purpose: .register, deviceId: "0b9f6c1e-52a4-4f0e-9a43-6f2d1c7e8a10", challenge: "abc")
            == "shipard-device-v1|register|0b9f6c1e-52a4-4f0e-9a43-6f2d1c7e8a10|abc")
        #expect(DeviceSigner.signingString(purpose: .selfState, deviceId: "d", challenge: "c") == "shipard-device-v1|self|d|c")
        #expect(DeviceSigner.signingString(purpose: .printerProfiles, deviceId: "d", challenge: "c") == "shipard-device-v1|printer-profiles|d|c")
    }

    @Test("účely odpovídají kontraktu §7.2")
    func purposes() {
        #expect(DevicePurpose.allCases.map(\.rawValue) == ["register", "self", "peripherals", "printer-profiles"])
    }

    @Test("podpis je vázaný na účel, zařízení a výzvu")
    func signatureBinding() throws {
        let key = try SoftwareKeyFactory().generate()
        let publicKey = DeviceSigner.publicKey(of: key)
        let signature = try DeviceSigner.sign(purpose: .selfState, deviceId: "device", challenge: "challenge", with: key)

        func verify(_ purpose: DevicePurpose, _ deviceId: String, _ challenge: String) -> Bool {
            DeviceSigner.verify(signature: signature, publicKey: publicKey, purpose: purpose, deviceId: deviceId, challenge: challenge)
        }
        #expect(verify(.selfState, "device", "challenge"))
        #expect(!verify(.peripherals, "device", "challenge"))
        #expect(!verify(.selfState, "other", "challenge"))
        #expect(!verify(.selfState, "device", "challenge2"))
    }

    @Test("kódování: SPKI DER a podpis DER v base64")
    func encoding() throws {
        let key = try SoftwareKeyFactory().generate()
        let spki = try #require(Data(base64Encoded: DeviceSigner.publicKey(of: key)))
        // SPKI klíče P-256 má 91 bajtů a začíná SEQUENCE.
        #expect(spki.count == 91)
        #expect(spki.first == 0x30)

        let signature = try #require(Data(base64Encoded: try DeviceSigner.sign(purpose: .register, deviceId: "d", challenge: "c", with: key)))
        // DER podpis P-256: SEQUENCE, nejvýš 72 bajtů.
        #expect(signature.first == 0x30)
        #expect((68...72).contains(signature.count))
    }
}
