import Foundation
import Testing

@testable import ShipardKit

enum TestHostings {
    static let shpdDev = try! Hosting(portal: URL(string: "https://home.shpd.dev/")!, baseDomain: "shpd.dev")

    /// Vydané sestavení: jen hostingy.
    static let release = OriginPolicy(hostings: [shpdDev])

    /// Vývojové sestavení s ručními adresami.
    static func debug(_ addresses: String...) -> OriginPolicy {
        let origins = addresses.map { text -> WebOrigin in
            guard case .success(let address) = ManualAddress.parse(text) else {
                fatalError("Test address \(text) is not a valid manual address")
            }
            return address.origin
        }
        return OriginPolicy(hostings: [shpdDev], manualOrigins: origins)
    }
}

@Suite("Originy")
struct OriginPolicyTests {
    private func origin(_ text: String) -> WebOrigin {
        WebOrigin(url: URL(string: text)!)!
    }

    @Test("origin má tvar location.origin", arguments: [
        ("https://Home.Shpd.Dev/app/", "https://home.shpd.dev"),
        ("https://home.shpd.dev:443/", "https://home.shpd.dev"),
        ("http://10.0.0.5/test-test-test-test/app/", "http://10.0.0.5"),
        ("http://10.0.0.5:80/", "http://10.0.0.5"),
        ("http://10.0.0.5:8080/", "http://10.0.0.5:8080"),
        ("https://10.0.0.5:8443/x?y#z", "https://10.0.0.5:8443"),
    ])
    func serialization(input: String, expected: String) {
        #expect(origin(input).serialized == expected)
    }

    @Test("port 0 z WKSecurityOrigin je výchozí port")
    func zeroPortIsDefault() {
        let origin = WebOrigin(scheme: "https", host: "home.shpd.dev", port: 0)
        #expect(origin?.port == nil)
        #expect(origin?.serialized == "https://home.shpd.dev")
    }

    @Test("jiné schéma než http a https origin nemá", arguments: ["file:///etc/hosts", "about:blank", "ftp://shpd.dev/", "shipard://auth"])
    func otherSchemes(input: String) {
        #expect(WebOrigin(url: URL(string: input)!) == nil)
    }

    @Test("hosting a jeho subdomény", arguments: [
        "https://shpd.dev/",
        "https://home.shpd.dev/",
        "https://firma.shpd.dev/app/",
        "https://a.b.shpd.dev/",
    ])
    func hostingAllowed(input: String) {
        #expect(TestHostings.release.isAllowed(URL(string: input)!))
    }

    @Test("mimo hosting", arguments: [
        "https://evilshpd.dev/",  // hranice domény je tečka
        "https://shpd.dev.evil.example/",
        "https://shpd.dev.",
        "http://home.shpd.dev/",  // jen https
        "https://home.shpd.dev:8443/",  // jen výchozí port
        "https://example.com/",
        "http://10.0.0.5/",
        "http://localhost/",
    ])
    func outsideHosting(input: String) {
        #expect(!TestHostings.release.isAllowed(URL(string: input)!))
    }

    @Test("ruční adresa povolí jen svůj origin")
    func manualOrigin() {
        let policy = TestHostings.debug("http://10.0.0.5/")
        #expect(policy.isAllowed(URL(string: "http://10.0.0.5/test-test-test-test/app/")!))
        #expect(policy.isAllowed(URL(string: "https://home.shpd.dev/")!))
        #expect(!policy.isAllowed(URL(string: "http://10.0.0.6/")!))
        #expect(!policy.isAllowed(URL(string: "http://10.0.0.5:8080/")!))
        #expect(!policy.isAllowed(URL(string: "https://10.0.0.5/")!))
    }

    @Test("vydané sestavení nic ručního nemá")
    func releaseHasNoManualOrigins() {
        #expect(TestHostings.release.manualOrigins.isEmpty)
        #expect(!TestHostings.release.isAllowed(URL(string: "http://10.0.0.5/")!))
        #expect(!TestHostings.release.isAllowed(URL(string: "https://dev.example.com/")!))
    }

    @Test("start: poslední adresa na povoleném originu, jinak portál")
    func startURL() {
        let release = TestHostings.release
        #expect(release.startURL(lastVisited: nil)?.absoluteString == "https://home.shpd.dev/")
        #expect(release.startURL(lastVisited: "https://firma.shpd.dev/app/")?.absoluteString == "https://firma.shpd.dev/app/")
        #expect(release.startURL(lastVisited: "https://example.com/")?.absoluteString == "https://home.shpd.dev/")
        #expect(release.startURL(lastVisited: "")?.absoluteString == "https://home.shpd.dev/")
        // Adresa z vývojového sestavení ve vydaném neplatí.
        #expect(release.startURL(lastVisited: "http://10.0.0.5/test-test-test-test/app/")?.absoluteString == "https://home.shpd.dev/")
        let debug = TestHostings.debug("http://10.0.0.5/")
        #expect(debug.startURL(lastVisited: "http://10.0.0.5/test-test-test-test/app/")?.absoluteString == "http://10.0.0.5/test-test-test-test/app/")
    }
}

@Suite("Seznam hostingů")
struct HostingListTests {
    @Test("hostings.json")
    func decode() throws {
        let json = #"{"hostings":[{"portal":"https://home.shpd.dev/","baseDomain":"SHPD.dev"}]}"#
        let hostings = try HostingList.decode(Data(json.utf8))
        #expect(hostings.count == 1)
        #expect(hostings[0].baseDomain == "shpd.dev")
        #expect(hostings[0].portal.absoluteString == "https://home.shpd.dev/")
    }

    @Test("prázdný seznam je chyba")
    func empty() {
        #expect(throws: HostingError.emptyList) {
            try HostingList.decode(Data(#"{"hostings":[]}"#.utf8))
        }
    }

    @Test("portál musí ležet v doméně hostingu a na https", arguments: [
        "https://home.example.com/",
        "http://home.shpd.dev/",
        "https://home.shpd.dev:8443/",
    ])
    func portalOutside(portal: String) {
        #expect(throws: HostingError.self) {
            try Hosting(portal: URL(string: portal)!, baseDomain: "shpd.dev")
        }
    }

    @Test("doména hostingu", arguments: ["dev", "", ".shpd.dev", "shpd..dev", "*.shpd.dev", "shpd.dev/"])
    func invalidBaseDomain(domain: String) {
        #expect(throws: HostingError.self) {
            try Hosting(portal: URL(string: "https://home.shpd.dev/")!, baseDomain: domain)
        }
    }
}

@Suite("Ruční adresy")
struct ManualAddressTests {
    @Test("https kdekoli, http na privátní adrese a localhost", arguments: [
        ("https://dev.example.com/", "https://dev.example.com"),
        ("https://203.0.113.7:8443/x", "https://203.0.113.7:8443"),
        ("http://10.0.0.5/", "http://10.0.0.5"),
        ("  http://192.168.1.20/test-test-test-test/app/ ", "http://192.168.1.20"),
        ("http://172.16.0.1/", "http://172.16.0.1"),
        ("http://172.31.255.254:8080/", "http://172.31.255.254:8080"),
        ("http://localhost/", "http://localhost"),
        ("http://127.0.0.1:8080/", "http://127.0.0.1:8080"),
    ])
    func accepted(input: String, origin: String) throws {
        let address = try ManualAddress.parse(input).get()
        #expect(address.origin.serialized == origin)
    }

    @Test("http mimo privátní adresu", arguments: [
        "http://dev.example.com/",
        "http://203.0.113.7/",
        "http://172.15.0.1/",
        "http://172.32.0.1/",
        "http://192.169.0.1/",
        "http://11.0.0.1/",
        "http://10.0.0.5.example.com/",
        "http://010.0.0.5/",
        "http://10.0.5/",
        "http://localhost.example.com/",
    ])
    func insecure(input: String) {
        #expect(ManualAddress.parse(input) == .failure(.insecureHost))
    }

    @Test("co adresa není")
    func rejected() {
        #expect(ManualAddress.parse("10.0.0.5") == .failure(.invalidURL))
        #expect(ManualAddress.parse("") == .failure(.invalidURL))
        #expect(ManualAddress.parse("ftp://10.0.0.5/") == .failure(.unsupportedScheme))
        #expect(ManualAddress.parse("file:///etc/hosts") == .failure(.unsupportedScheme))
        #expect(ManualAddress.parse("https://user:secret@dev.example.com/") == .failure(.credentialsNotAllowed))
        #expect(ManualAddress.parse("https:///path") == .failure(.invalidURL))
    }

    @Test("oktety IPv4")
    func octets() {
        #expect(PrivateIPv4.octets("10.0.0.5") == [10, 0, 0, 5])
        #expect(PrivateIPv4.octets("256.0.0.1") == nil)
        #expect(PrivateIPv4.octets("10.0.0") == nil)
        #expect(PrivateIPv4.octets("10.0.0.5.") == nil)
        #expect(PrivateIPv4.octets("0x0a.0.0.5") == nil)
        #expect(PrivateIPv4.octets("١٠.0.0.5") == nil)
    }
}

@Suite("Navigace")
struct NavigationPolicyTests {
    private let policy = TestHostings.debug("http://10.0.0.5/")

    private func decide(_ text: String, mainFrame: Bool = true) -> NavigationDecision {
        NavigationPolicy.decide(url: URL(string: text), isMainFrame: mainFrame, policy: policy)
    }

    @Test("hlavní rámec na povoleném originu")
    func allowed() {
        #expect(decide("https://firma.shpd.dev/app/") == .allow)
        #expect(decide("http://10.0.0.5/test-test-test-test/app/") == .allow)
        #expect(decide("about:blank") == .allow)
        #expect(decide("blob:https://firma.shpd.dev/2f1c9a54-5f1e-4a55-9a7c-1f1f6f0a2b3c") == .allow)
    }

    @Test("odkaz jinam otevře systém")
    func external() {
        let url = URL(string: "https://example.com/docs")!
        #expect(decide("https://example.com/docs") == .openInBrowser(url))
        #expect(decide("mailto:info@example.com") == .openBySystem(URL(string: "mailto:info@example.com")!))
        #expect(decide("tel:+420123456789") == .openBySystem(URL(string: "tel:+420123456789")!))
    }

    @Test("ostatní schémata se zahodí", arguments: [
        "file:///etc/hosts",
        "javascript:alert(1)",
        "data:text/html,<p>x</p>",
        "shipard://auth?code=x",
        "blob:https://example.com/2f1c9a54-5f1e-4a55-9a7c-1f1f6f0a2b3c",
        "blob:null/2f1c9a54",
    ])
    func dropped(input: String) {
        #expect(decide(input) == .cancel)
    }

    @Test("podrámce se nehlídají")
    func subframes() {
        #expect(decide("https://example.com/embed", mainFrame: false) == .allow)
    }

    @Test("nové okno")
    func newWindow() {
        func decideNew(_ text: String?) -> NewWindowDecision {
            NavigationPolicy.decideNewWindow(url: text.flatMap { URL(string: $0) }, policy: policy)
        }
        #expect(decideNew("https://firma.shpd.dev/app/print") == .open)
        #expect(decideNew(nil) == .open)
        #expect(decideNew("about:blank") == .open)
        #expect(decideNew("blob:https://firma.shpd.dev/2f1c9a54") == .open)
        #expect(decideNew("https://example.com/") == .openInBrowser(URL(string: "https://example.com/")!))
        #expect(decideNew("mailto:info@example.com") == .cancel)
        #expect(decideNew("blob:https://example.com/2f1c9a54") == .cancel)
    }
}

@Suite("Stahování")
struct DownloadPolicyTests {
    @Test("příloha se stahuje")
    func attachment() {
        #expect(DownloadPolicy.shouldDownload(contentDisposition: "attachment; filename=\"faktura.pdf\"", canShowMIMEType: true))
        #expect(DownloadPolicy.shouldDownload(contentDisposition: " Attachment", canShowMIMEType: true))
        #expect(!DownloadPolicy.shouldDownload(contentDisposition: "inline; filename=\"attachment.pdf\"", canShowMIMEType: true))
        #expect(!DownloadPolicy.shouldDownload(contentDisposition: nil, canShowMIMEType: true))
    }

    @Test("typ, který WebView nezobrazí, se stahuje")
    func unsupportedType() {
        #expect(DownloadPolicy.shouldDownload(contentDisposition: nil, canShowMIMEType: false))
        #expect(DownloadPolicy.shouldDownload(contentDisposition: "inline", canShowMIMEType: false))
    }

    @Test("název souboru bez cesty", arguments: [
        ("faktura.pdf", "faktura.pdf"),
        ("../../etc/passwd", "passwd"),
        ("/tmp/x.csv", "x.csv"),
        ("", "download"),
        ("..", "download"),
        ("  ", "download"),
    ])
    func filename(suggested: String, expected: String) {
        #expect(DownloadPolicy.safeFilename(suggested) == expected)
    }
}
