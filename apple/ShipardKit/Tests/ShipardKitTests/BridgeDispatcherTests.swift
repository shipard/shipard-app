import Foundation
import Testing

@testable import ShipardKit

enum TestEnvironment {
    static let mac = AppEnvironment(
        version: AppVersion(version: "0.1.0", build: "1"),
        platform: .macos,
        osVersion: "26.1"
    )

    /// Služba zařízení s identitami v paměti a softwarovými klíči.
    static func devices(store: any IdentityStore = InMemoryIdentityStore()) -> DeviceService {
        DeviceService(store: store, keys: SoftwareKeyFactory(), client: FakeDeviceServer.client())
    }
}

extension BridgeCallContext {
    /// Hlavní rámec stránky na dané adrese.
    static func page(_ text: String, mainFrame: Bool = true) -> BridgeCallContext {
        let url = URL(string: text)!
        return BridgeCallContext(pageURL: url, origin: WebOrigin(url: url), isMainFrame: mainFrame)
    }
}

extension BridgeResponse {
    var result: JSONValue? {
        if case .success(let value) = self { return value }
        return nil
    }

    var error: BridgeError? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

@Suite("Dispečer mostu")
struct BridgeDispatcherTests {
    private let dispatcher = BridgeDispatcher(environment: TestEnvironment.mac, devices: TestEnvironment.devices())
    private let policy = TestHostings.debug("http://10.0.0.5/")
    private let hostingPage = BridgeCallContext.page("https://firma.shpd.dev/app/")

    private func call(_ message: JSONValue?, from context: BridgeCallContext? = nil, policy: OriginPolicy? = nil) async -> BridgeResponse {
        await dispatcher.handle(message: message, context: context ?? hostingPage, policy: policy ?? self.policy)
    }

    // MARK: - info

    @Test("info na stránce hostingu")
    func infoOnHosting() async {
        let info = await call(["method": "info"]).result
        #expect(info?["apiVersion"] == 1)
        #expect(info?["app"] == ["version": "0.1.0", "build": "1"])
        #expect(info?["platform"] == "macos")
        #expect(info?["osVersion"] == "26.1")
        #expect(info?["dataSource"] == "https://firma.shpd.dev/api/v1")
        #expect(UUID(uuidString: info?["deviceId"]?.stringValue ?? "") != nil)
        #expect(info?["keyStorage"] == "keychain")
        #expect(info?["mode"] == "unregistered")
        #expect(info?["profile"] == .null)
        #expect(info?["capabilities"] == ["device"])
    }

    @Test("info má všechna pole kontraktu §3.1")
    func infoShape() async {
        let info = await call(["method": "info"]).result?.objectValue ?? [:]
        #expect(Set(info.keys) == [
            "apiVersion", "app", "platform", "osVersion", "dataSource",
            "deviceId", "keyStorage", "mode", "profile", "capabilities",
        ])
    }

    @Test("info mimo zdroj dat: bez identity a unregistered")
    func infoOutsideDataSource() async {
        let info = await call(["method": "info"], from: .page("http://10.0.0.5/_dev/bridge")).result
        #expect(info?["dataSource"] == .null)
        #expect(info?["deviceId"] == .null)
        #expect(info?["mode"] == "unregistered")
        #expect(info?["keyStorage"] == "keychain")
        #expect(info?["capabilities"] == [])
    }

    @Test("info na vývojovém serveru nese ID zdroje dat v adrese")
    func infoOnDevServer() async {
        let info = await call(["method": "info"], from: .page("http://10.0.0.5/test-test-test-test/app/")).result
        #expect(info?["dataSource"] == "http://10.0.0.5/test-test-test-test/api/v1")
    }

    @Test("params smí chybět, být null nebo objekt")
    func paramsShapes() async {
        #expect(await call(["method": "info"]).result != nil)
        #expect(await call(["method": "info", "params": .null]).result != nil)
        #expect(await call(["method": "info", "params": [:]]).result != nil)
        #expect(await call(["method": "info", "params": ["extra": 1]]).result != nil)
    }

    // MARK: - směrování a chyby

    @Test("metoda mimo kontrakt je UNKNOWN_METHOD", arguments: ["nope", "", "Info", "device", "print.cancel"])
    func unknownMethod(name: String) async {
        #expect(await call(["method": .string(name)]).error?.code == .unknownMethod)
    }

    @Test("metody kontraktu mimo 5a jsou NOT_SUPPORTED", arguments: [
        "device.enroll", "peripherals.list", "print.submit", "session.lock", "session.take", "auth.external",
    ])
    func notOffered(name: String) async {
        #expect(await call(["method": .string(name)]).error?.code == .notSupported)
    }

    @Test("seznam metod odpovídá kontraktu §3")
    func methodList() {
        #expect(Set(BridgeMethod.allCases.map(\.rawValue)) == [
            "info", "device.register", "device.sync", "device.enroll", "peripherals.list",
            "print.submit", "session.lock", "session.take", "auth.external",
        ])
    }

    @Test("zpráva mimo tvar je INVALID_PARAMS")
    func invalidMessages() async {
        #expect(await call(nil).error?.code == .invalidParams)
        #expect(await call("info").error?.code == .invalidParams)
        #expect(await call([:]).error?.code == .invalidParams)
        #expect(await call(["method": 5]).error?.code == .invalidParams)
        #expect(await call(["method": .null]).error?.code == .invalidParams)
        #expect(await call(["method": "info", "params": "x"]).error?.code == .invalidParams)
        #expect(await call(["method": "info", "params": [1, 2]]).error?.code == .invalidParams)
        #expect(await call(["method": "info", "params": 5]).error?.code == .invalidParams)
    }

    // MARK: - kontrola původu

    @Test("volání z nepovoleného originu se neprovede")
    func foreignOrigin() async {
        #expect(await call(["method": "info"], from: .page("https://example.com/")).error?.code == .notSupported)
        #expect(await call(["method": "info"], from: .page("https://evilshpd.dev/")).error?.code == .notSupported)
        // I neznámá metoda odjinud dostane jen NOT_SUPPORTED — nic o mostu se neprozradí.
        #expect(await call(["method": "nope"], from: .page("https://example.com/")).error?.code == .notSupported)
    }

    @Test("volání z podrámce se neprovede")
    func subframe() async {
        let frame = BridgeCallContext.page("https://firma.shpd.dev/app/", mainFrame: false)
        #expect(await call(["method": "info"], from: frame).error?.code == .notSupported)
    }

    @Test("volání bez originu se neprovede")
    func missingOrigin() async {
        let context = BridgeCallContext(pageURL: URL(string: "https://firma.shpd.dev/app/"), origin: nil, isMainFrame: true)
        #expect(await call(["method": "info"], from: context).error?.code == .notSupported)
    }

    @Test("ruční adresa platí jen ve vývojovém sestavení")
    func manualOriginOnlyInDebug() async {
        let page = BridgeCallContext.page("http://10.0.0.5/test-test-test-test/app/")
        #expect(await call(["method": "info"], from: page, policy: policy).result != nil)
        #expect(await call(["method": "info"], from: page, policy: TestHostings.release).error?.code == .notSupported)
    }

    @Test("adresa dokumentu z jiného originu než rámec nedá zdroj dat")
    func mismatchedPageURL() async {
        let context = BridgeCallContext(
            pageURL: URL(string: "https://jina.shpd.dev/app/"),
            origin: WebOrigin(url: URL(string: "https://firma.shpd.dev/")!),
            isMainFrame: true
        )
        #expect(await call(["method": "info"], from: context).result?["dataSource"] == .null)
    }

    // MARK: - obálka

    @Test("obálka úspěchu a chyby")
    func envelopes() {
        let success = BridgeResponse.success(["apiVersion": 1])
        #expect(success.envelope == ["ok": true, "result": ["apiVersion": 1]])

        let failure = BridgeResponse.failure(BridgeError(.unknownMethod, "Unknown method nope"))
        #expect(failure.envelope == ["ok": false, "error": ["code": "UNKNOWN_METHOD", "message": "Unknown method nope"]])

        let detailed = BridgeResponse.failure(
            BridgeError(.serverError, "Server responded with 500", details: ["status": 500, "code": .null])
        )
        #expect(detailed.envelope["error"]?["details"] == ["status": 500, "code": .null])
    }
}

@Suite("Adresa zdroje dat")
struct DataSourceAddressTests {
    private let policy = TestHostings.debug("http://10.0.0.5/", "https://dev.example.com:8443/")

    private func resolve(_ text: String, policy: OriginPolicy? = nil) -> String? {
        DataSourceAddress.resolve(pageURL: URL(string: text)!, policy: policy ?? self.policy)
    }

    @Test("ID zdroje dat v cestě")
    func idInPath() {
        #expect(resolve("http://10.0.0.5/test-test-test-test/app/") == "http://10.0.0.5/test-test-test-test/api/v1")
        #expect(resolve("http://10.0.0.5/test-test-test-test/app/#/docs?x=1") == "http://10.0.0.5/test-test-test-test/api/v1")
        #expect(resolve("https://dev.example.com:8443/abcd-efgh-ijkl-mnop/app/") == "https://dev.example.com:8443/abcd-efgh-ijkl-mnop/api/v1")
        // Stejné pravidlo jako config.js: ID v cestě vyhraje i na hostingu.
        #expect(resolve("https://firma.shpd.dev/test-test-test-test/app/") == "https://firma.shpd.dev/test-test-test-test/api/v1")
    }

    @Test("hosting: jeden origin = jeden zdroj dat")
    func hosting() {
        #expect(resolve("https://firma.shpd.dev/app/") == "https://firma.shpd.dev/api/v1")
        #expect(resolve("https://home.shpd.dev/") == "https://home.shpd.dev/api/v1")
        #expect(resolve("https://FIRMA.shpd.dev:443/app/") == "https://firma.shpd.dev/api/v1")
    }

    @Test("vývojový origin bez ID v cestě zdroj dat nemá", arguments: [
        "http://10.0.0.5/_dev/",
        "http://10.0.0.5/_dev/bridge",
        "http://10.0.0.5/",
        "http://10.0.0.5/test-test-test-test",  // bez lomítka za ID, jako config.js
        "http://10.0.0.5/TEST-test-test-test/app/",
        "http://10.0.0.5/test-test-test/app/",
        "http://10.0.0.5/x/test-test-test-test/app/",
    ])
    func devWithoutID(page: String) {
        #expect(resolve(page) == nil)
    }

    @Test("nepovolený origin zdroj dat nemá")
    func foreign() {
        #expect(resolve("https://example.com/test-test-test-test/app/") == nil)
        #expect(resolve("http://10.0.0.5/test-test-test-test/app/", policy: TestHostings.release) == nil)
        #expect(resolve("about:blank") == nil)
    }
}

@Suite("Hodnoty JSON")
struct JSONValueTests {
    @Test("zpráva z WebKitu a zpět")
    func foundationRoundTrip() throws {
        let body: [String: Any] = [
            "method": "device.register",
            "params": ["challenge": "abc", "n": 3, "ratio": 1.5, "flag": true, "none": NSNull(), "list": [1, "x"]],
        ]
        let value = try #require(JSONValue(foundation: body))
        #expect(value["method"] == "device.register")
        #expect(value["params"]?["n"] == 3)
        #expect(value["params"]?["ratio"] == 1.5)
        #expect(value["params"]?["flag"] == true)
        #expect(value["params"]?["none"] == .null)
        #expect(value["params"]?["list"] == [1, "x"])
        #expect(JSONValue(foundation: value.foundation) == value)
    }

    @Test("logická hodnota není číslo")
    func boolIsNotNumber() {
        #expect(JSONValue(foundation: NSNumber(value: true)) == .bool(true))
        #expect(JSONValue(foundation: NSNumber(value: 1)) == .number(1))
        #expect(JSONValue.bool(true) != .number(1))
    }

    @Test("co do JSON nepatří, se nepřevede")
    func nonJSON() {
        #expect(JSONValue(foundation: Date()) == nil)
        #expect(JSONValue(foundation: ["when": Date()]) == nil)
        #expect(JSONValue(foundation: [Data()]) == nil)
    }

    @Test("celé číslo se zapíše bez desetinné části")
    func integersStayIntegers() throws {
        let text = String(decoding: try JSONValue.object(["apiVersion": 1, "ratio": 1.5]).serialized(), as: UTF8.self)
        #expect(text == #"{"apiVersion":1,"ratio":1.5}"#)
    }

    @Test("text JSON")
    func parse() {
        #expect(JSONValue.parse(Data(#"{"success":true,"data":{"challenge":"x","expiresIn":60}}"#.utf8))
            == ["success": true, "data": ["challenge": "x", "expiresIn": 60]])
        #expect(JSONValue.parse(Data("not json".utf8)) == nil)
    }
}

@Suite("Skript mostu")
struct BridgeScriptTests {
    @Test("do obálky se vloží povolené originy")
    func source() throws {
        let script = try BridgeScript.source(policy: TestHostings.debug("http://10.0.0.5/"))
        #expect(script.contains(#"{"domains":["shpd.dev"],"origins":["http://10.0.0.5"]}"#))
        #expect(!script.contains("__SHIPARD_ALLOWED_ORIGINS__"))
        #expect(script.contains("shipardNative"))
    }

    @Test("vydané sestavení nemá v obálce žádný ruční origin")
    func releaseSource() throws {
        let script = try BridgeScript.source(policy: TestHostings.release)
        #expect(script.contains(#""origins":[]"#))
    }

    @Test("verze systému")
    func osVersion() {
        #expect(AppEnvironment.osVersionText(OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0)) == "26.1")
        #expect(AppEnvironment.osVersionText(OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)) == "27.2.1")
    }
}
