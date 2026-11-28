import Foundation
import ShipardKit
import Testing
import WebKit

@testable import Shipard

/// Most ve skutečném `WKWebView` (#177 U49): obálka `bridge.js`, handler
/// zpráv a nativní kontrola původu dohromady. Stránky se načítají
/// z řetězce s adresou jako základem — bez sítě.
@MainActor
@Suite("Most ve WKWebView")
struct BridgeWebViewTests {
    private let app: AppModel
    private let identities: InMemoryIdentityStore
    private let defaults: UserDefaults
    private let suite: String

    init() {
        suite = "app.shipard.client.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        // Identity v paměti a softwarové klíče: testy nesahají na Keychain ani na síť.
        identities = InMemoryIdentityStore()
        let devices = DeviceService(
            store: identities,
            keys: SoftwareKeyFactory(),
            client: DeviceClient(appVersion: "0.0.0-test")
        )
        app = AppModel(defaults: defaults, dataStore: .nonPersistent(), devices: devices)
        // Vývojové sestavení: ruční adresa vývojového serveru.
        _ = app.addManualAddress("http://10.0.0.5/")
    }

    private func cleanUp() {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Pomůcky

    private func loadPage(_ address: String, body: String = "<p>test</p>") async throws -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: app.makeConfiguration())
        let loader = PageLoader()
        webView.navigationDelegate = loader
        try await loader.load("<!doctype html><html><body>\(body)</body></html>", baseURL: URL(string: address)!, in: webView)
        return webView
    }

    /// Spustí tělo asynchronní funkce ve světě stránky a vrátí její výsledek.
    private func run(_ script: String, in webView: WKWebView) async throws -> Any? {
        try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    }

    /// Zavolá most a vrátí `{resolved, value}` nebo `{rejected, error, isError}`.
    private func callBridge(_ call: String, in webView: WKWebView) async throws -> [String: Any] {
        let script = """
            try {
              return { resolved: true, value: await window.shipardNative.\(call) };
            } catch (error) {
              return { resolved: false, error: error, isError: error instanceof Error };
            }
            """
        return try #require(try await run(script, in: webView) as? [String: Any])
    }

    // MARK: - Obálka

    @Test("na povoleném originu obálka je")
    func bridgeOnAllowedOrigin() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        #expect(try await run("return typeof window.shipardNative", in: webView) as? String == "object")
        #expect(try await run("return typeof window.shipardNative.call", in: webView) as? String == "function")
    }

    @Test("na nepovoleném originu obálka není", arguments: ["https://example.com/", "https://evilshpd.dev/", "http://10.0.0.6/"])
    func noBridgeOnForeignOrigin(address: String) async throws {
        defer { cleanUp() }
        let webView = try await loadPage(address)
        #expect(try await run("return typeof window.shipardNative", in: webView) as? String == "undefined")
    }

    @Test("v iframe obálka není")
    func noBridgeInIframe() async throws {
        defer { cleanUp() }
        let webView = try await loadPage(
            "https://firma.shpd.dev/app/",
            body: #"<iframe id="inner" srcdoc="<p>inner</p>"></iframe>"#
        )
        let script = """
            const frame = document.getElementById('inner');
            if (!frame.contentDocument || frame.contentDocument.readyState !== 'complete') {
              await new Promise((resolve) => frame.addEventListener('load', resolve, { once: true }));
            }
            return { top: typeof window.shipardNative, inner: typeof frame.contentWindow.shipardNative };
            """
        let result = try #require(try await run(script, in: webView) as? [String: Any])
        #expect(result["top"] as? String == "object")
        #expect(result["inner"] as? String == "undefined")
    }

    @Test("objekt je zmrazený a nejde přepsat")
    func bridgeIsFrozen() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let script = """
            const original = window.shipardNative;
            try { window.shipardNative = { call: () => 'fake' }; } catch (error) {}
            try { delete window.shipardNative; } catch (error) {}
            try { window.shipardNative.call = () => 'fake'; } catch (error) {}
            const descriptor = Object.getOwnPropertyDescriptor(window, 'shipardNative');
            return {
              same: window.shipardNative === original,
              frozen: Object.isFrozen(window.shipardNative),
              configurable: descriptor.configurable,
              writable: descriptor.writable,
              callIsNative: window.shipardNative.call === original.call,
            };
            """
        let result = try #require(try await run(script, in: webView) as? [String: Any])
        #expect(result["same"] as? Bool == true)
        #expect(result["frozen"] as? Bool == true)
        #expect(result["configurable"] as? Bool == false)
        #expect(result["writable"] as? Bool == false)
        #expect(result["callIsNative"] as? Bool == true)
    }

    // MARK: - Volání

    @Test("info se vyřeší s apiVersion 1")
    func info() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let outcome = try await callBridge("call('info')", in: webView)
        #expect(outcome["resolved"] as? Bool == true)

        let info = try #require(outcome["value"] as? [String: Any])
        #expect(info["apiVersion"] as? Int == 1)
        #expect(info["dataSource"] as? String == "https://firma.shpd.dev/api/v1")
        #expect(info["mode"] as? String == "unregistered")
        #expect(info["profile"] is NSNull)
        #expect(info["capabilities"] as? [String] == ["device"])
        // Identita vzniká při prvním `info` ve zdroji dat (#177 D39).
        #expect(info["deviceId"] as? String == identities.identity(for: "https://firma.shpd.dev/api/v1")?.deviceId)
        #expect(info["deviceId"] is String)

        // O aplikaci a `info.app` ukazují totéž (#177 U50).
        let version = try #require(info["app"] as? [String: Any])
        #expect(version["version"] as? String == app.version.version)
        #expect(version["build"] as? String == app.version.build)

        #if os(macOS)
        #expect(info["platform"] as? String == "macos")
        #endif
    }

    @Test("info.dataSource se shoduje s adresou API stránky")
    func dataSourceMatchesPage() async throws {
        defer { cleanUp() }
        // Webová aplikace porovnává `info.dataSource` s `location.origin + API_BASE_URL`.
        let webView = try await loadPage("http://10.0.0.5/test-test-test-test/app/")
        let script = """
            const info = await window.shipardNative.call('info');
            const match = window.location.pathname.match(/^\\/([a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4})\\//);
            const apiBase = window.location.origin + (match ? '/' + match[1] : '') + '/api/v1';
            return { dataSource: info.dataSource, apiBase: apiBase };
            """
        let result = try #require(try await run(script, in: webView) as? [String: Any])
        #expect(result["dataSource"] as? String == "http://10.0.0.5/test-test-test-test/api/v1")
        #expect(result["dataSource"] as? String == result["apiBase"] as? String)
    }

    @Test("vývojářský dashboard je mimo zdroj dat")
    func devDashboard() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("http://10.0.0.5/_dev/bridge")
        let outcome = try await callBridge("call('info')", in: webView)
        let info = try #require(outcome["value"] as? [String: Any])
        #expect(info["dataSource"] is NSNull)
        #expect(info["deviceId"] is NSNull)
        #expect((info["capabilities"] as? [Any])?.isEmpty == true)
    }

    @Test("neznámá metoda se zamítne objektem s kódem")
    func unknownMethodRejectsWithObject() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let outcome = try await callBridge("call('nope')", in: webView)
        #expect(outcome["resolved"] as? Bool == false)
        #expect(outcome["isError"] as? Bool == false)

        let error = try #require(outcome["error"] as? [String: Any])
        #expect(error["code"] as? String == "UNKNOWN_METHOD")
        #expect(error["message"] is String)
    }

    @Test("metoda kontraktu mimo tuto verzi je NOT_SUPPORTED")
    func notSupported() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let outcome = try await callBridge("call('print.submit', { jobId: 'x' })", in: webView)
        #expect((outcome["error"] as? [String: Any])?["code"] as? String == "NOT_SUPPORTED")
    }

    @Test("parametry mimo tvar jsou INVALID_PARAMS")
    func invalidParams() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        for call in ["call('info', 'x')", "call('info', [1])", "call(5)", "call()"] {
            let outcome = try await callBridge(call, in: webView)
            #expect((outcome["error"] as? [String: Any])?["code"] as? String == "INVALID_PARAMS", "\(call)")
        }
        // Chybějící a prázdné parametry jsou v pořádku.
        for call in ["call('info', undefined)", "call('info', null)", "call('info', {})"] {
            #expect(try await callBridge(call, in: webView)["resolved"] as? Bool == true, "\(call)")
        }
    }

    // MARK: - Zařízení

    @Test("device.register podepíše výzvu klíčem zařízení")
    func deviceRegister() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let script = """
            const info = await window.shipardNative.call('info');
            const signed = await window.shipardNative.call('device.register', { challenge: 'p3mX0uJ8m1nq2Yb7c5VtR9kLwZ4aQeH6sD0fGiNoPxE' });
            return { info: info, signed: signed };
            """
        let result = try #require(try await run(script, in: webView) as? [String: Any])
        let info = try #require(result["info"] as? [String: Any])
        let signed = try #require(result["signed"] as? [String: Any])

        #expect(signed["algorithm"] as? String == "ES256")
        #expect(signed["deviceId"] as? String == info["deviceId"] as? String)
        #expect(DeviceSigner.verify(
            signature: signed["signature"] as? String ?? "",
            publicKey: signed["publicKey"] as? String ?? "",
            purpose: .register,
            deviceId: signed["deviceId"] as? String ?? "",
            challenge: "p3mX0uJ8m1nq2Yb7c5VtR9kLwZ4aQeH6sD0fGiNoPxE"
        ))
    }

    @Test("device.register bez výzvy je INVALID_PARAMS")
    func deviceRegisterInvalidParams() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        for call in ["call('device.register')", "call('device.register', {})", "call('device.register', { challenge: '' })"] {
            let outcome = try await callBridge(call, in: webView)
            #expect((outcome["error"] as? [String: Any])?["code"] as? String == "INVALID_PARAMS", "\(call)")
        }
    }

    @Test("device.sync bez registrace je NOT_REGISTERED")
    func deviceSyncNotRegistered() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://firma.shpd.dev/app/")
        let outcome = try await callBridge("call('device.sync')", in: webView)
        #expect((outcome["error"] as? [String: Any])?["code"] as? String == "NOT_REGISTERED")
    }

    @Test("metody device.* mimo zdroj dat jsou NOT_SUPPORTED")
    func deviceOutsideDataSource() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("http://10.0.0.5/_dev/bridge")
        for call in ["call('device.register', { challenge: 'x' })", "call('device.sync')"] {
            let outcome = try await callBridge(call, in: webView)
            #expect((outcome["error"] as? [String: Any])?["code"] as? String == "NOT_SUPPORTED", "\(call)")
        }
        #expect(identities.dataSources().isEmpty)
    }

    // MARK: - Kontrola původu

    @Test("přímé volání handleru z nepovoleného originu neprojde")
    func directHandlerCallFromForeignOrigin() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("https://example.com/")
        let script = "return await window.webkit.messageHandlers.shipard.postMessage({ method: 'info' });"
        let envelope = try #require(try await run(script, in: webView) as? [String: Any])
        #expect(envelope["ok"] as? Bool == false)
        #expect((envelope["error"] as? [String: Any])?["code"] as? String == "NOT_SUPPORTED")
        #expect(envelope["result"] == nil)
    }

    @Test("přímé volání handleru z iframe neprojde")
    func directHandlerCallFromIframe() async throws {
        defer { cleanUp() }
        let webView = try await loadPage(
            "https://firma.shpd.dev/app/",
            body: #"<iframe id="inner" srcdoc="<p>inner</p>"></iframe>"#
        )
        let script = """
            const frame = document.getElementById('inner');
            if (!frame.contentDocument || frame.contentDocument.readyState !== 'complete') {
              await new Promise((resolve) => frame.addEventListener('load', resolve, { once: true }));
            }
            const handlers = frame.contentWindow.webkit && frame.contentWindow.webkit.messageHandlers;
            if (!handlers || !handlers.shipard) return { reachable: false };
            return { reachable: true, envelope: await handlers.shipard.postMessage({ method: 'info' }) };
            """
        let result = try #require(try await run(script, in: webView) as? [String: Any])
        if result["reachable"] as? Bool == true {
            let envelope = try #require(result["envelope"] as? [String: Any])
            #expect(envelope["ok"] as? Bool == false)
            #expect((envelope["error"] as? [String: Any])?["code"] as? String == "NOT_SUPPORTED")
        }
    }

    @Test("odebraná ruční adresa most ztratí hned")
    func removedManualAddress() async throws {
        defer { cleanUp() }
        let webView = try await loadPage("http://10.0.0.5/test-test-test-test/app/")
        #expect(try await callBridge("call('info')", in: webView)["resolved"] as? Bool == true)

        let address = try #require(app.manualAddresses.first)
        app.removeManualAddress(address)

        // Obálka na načtené stránce zůstala, ale nativní kontrola původu už volání nepustí.
        let outcome = try await callBridge("call('info')", in: webView)
        #expect((outcome["error"] as? [String: Any])?["code"] as? String == "NOT_SUPPORTED")
    }
}

/// Načte stránku z řetězce a počká na dokončení navigace.
@MainActor
private final class PageLoader: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, any Error>?

    func load(_ html: String, baseURL: URL, in webView: WKWebView) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            webView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
