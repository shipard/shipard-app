import Foundation

@testable import ShipardKit

/// Falešný server zařízení (kontrakt §7.2) pro testy `DeviceClient`
/// a `DeviceService`: vydává jednorázové výzvy vázané na účel a zařízení,
/// **ověřuje podpis** veřejným klíčem z registrace a odpovídá obálkou
/// `{success, data}` / `{success: false, error}`. Chová se jako
/// `shipard:modules/core/devices` — zařízení → stav → spotřeba výzvy → podpis.
///
/// Každý test má vlastní server na vlastním hostu, takže testy běží souběžně.
/// `@unchecked Sendable`: stav chrání zámek.
final class FakeDeviceServer: @unchecked Sendable {
    struct Request: Equatable {
        let method: String
        /// Cesta za `/api/v1`.
        let path: String
        let headers: [String: String]
        let body: JSONValue?
    }

    enum Reply {
        case json(status: Int, JSONValue)
        case text(status: Int, String)
        case networkError(URLError.Code)
    }

    private struct Device {
        var publicKey: String
        var mode: String
        var name: String
        var revoked = false
        var appVersion: String?
    }

    private struct Challenge {
        let deviceId: String
        let purpose: String
        var used = false
    }

    let host = "t\(UUID().uuidString.lowercased().prefix(12)).shpd.dev"
    var dataSource: String { "https://\(host)/api/v1" }
    var pageURL: String { "https://\(host)/app/" }

    private let lock = NSLock()
    private var devices: [String: Device] = [:]
    private var challenges: [String: Challenge] = [:]
    private var recorded: [Request] = []
    private var overrides: [String: Reply] = [:]
    private var isOffline = false

    init() {
        FakeServerProtocol.register(self)
    }

    deinit {
        FakeServerProtocol.unregister(host: host)
    }

    /// Klient, který místo sítě mluví s falešnými servery.
    static func client(appVersion: String = "0.1.0") -> DeviceClient {
        DeviceClient(
            session: DeviceClient.makeSession(protocolClasses: [FakeServerProtocol.self]),
            appVersion: appVersion
        )
    }

    // MARK: - Ovládání z testu

    /// Administrátor zařízení zaregistroval (v aplikaci to dělá webová strana).
    func register(deviceId: String, publicKey: String, mode: String = "personal", name: String = "Test device") {
        lock.withLock { devices[deviceId] = Device(publicKey: publicKey, mode: mode, name: name) }
    }

    func revoke(deviceId: String) {
        lock.withLock { devices[deviceId]?.revoked = true }
    }

    /// Místo běžné odpovědi vrátí endpoint tuhle (cesta za `/api/v1`).
    func override(_ path: String, with reply: Reply?) {
        lock.withLock { overrides[path] = reply }
    }

    func setOffline(_ offline: Bool) {
        lock.withLock { isOffline = offline }
    }

    var requests: [Request] { lock.withLock { recorded } }

    func appVersion(of deviceId: String) -> String? {
        lock.withLock { devices[deviceId]?.appVersion }
    }

    // MARK: - Server

    fileprivate func handle(_ request: URLRequest, body: Data?) -> Reply {
        lock.withLock {
            let fullPath = request.url?.path ?? ""
            let path = fullPath.hasPrefix("/api/v1") ? String(fullPath.dropFirst("/api/v1".count)) : fullPath
            let entry = Request(
                method: request.httpMethod ?? "GET",
                path: path,
                headers: request.allHTTPHeaderFields ?? [:],
                body: body.flatMap(JSONValue.parse)
            )
            recorded.append(entry)

            if isOffline { return .networkError(.notConnectedToInternet) }
            if let reply = overrides[path] { return reply }

            switch (entry.method, path) {
            case ("POST", "/_devices/challenge"):
                return issueChallenge(entry)
            case ("GET", "/_devices/self"):
                return authenticated(entry, purpose: "self") { device in
                    [
                        "mode": .string(device.mode),
                        "name": .string(device.name),
                        "state": "active",
                        "users": [],
                        "pinPolicy": ["enabled": false, "minLength": 4, "maxLength": 8, "maxAttempts": 5],
                        "autoLockMinutes": .null,
                    ]
                }
            case ("PUT", "/_devices/self/peripherals"):
                guard let peripherals = entry.body?["peripherals"]?.arrayValue else {
                    return Self.error(422, "VALIDATION_ERROR")
                }
                return authenticated(entry, purpose: "peripherals") { _ in
                    ["count": .number(Double(peripherals.count))]
                }
            case ("GET", "/_devices/printer-profiles"):
                return authenticated(entry, purpose: "printer-profiles") { _ in
                    [
                        "profiles": [
                            [
                                "id": "escpos-80-cp852", "name": "ESC/POS 80 mm, CP852", "columns": 42,
                                "columnsSmall": 56, "dotsPerLine": 512, "codePage": "cp852",
                                "features": ["cut", "drawer"], "models": [],
                            ],
                        ],
                    ]
                }
            default:
                return Self.error(404, "NOT_FOUND")
            }
        }
    }

    private func issueChallenge(_ request: Request) -> Reply {
        guard
            let deviceId = request.body?["deviceId"]?.stringValue,
            let purpose = request.body?["purpose"]?.stringValue,
            DevicePurpose(rawValue: purpose) != nil
        else { return Self.error(422, "VALIDATION_ERROR") }

        // Výzvu k registraci vydá server jen se session administrátora.
        if purpose == "register" { return Self.error(401, "UNAUTHORIZED") }
        guard let device = devices[deviceId] else { return Self.error(401, "DEVICE_UNKNOWN") }
        if device.revoked { return Self.error(403, "DEVICE_REVOKED") }

        let pending = challenges.values.filter { $0.deviceId == deviceId && !$0.used }.count
        if pending >= 5 { return Self.error(429, "RATE_LIMITED") }

        let challenge = Self.randomChallenge()
        challenges[challenge] = Challenge(deviceId: deviceId, purpose: purpose)
        return Self.success(["challenge": .string(challenge), "expiresIn": 60])
    }

    private func authenticated(_ request: Request, purpose: String, _ body: (Device) -> JSONValue) -> Reply {
        let deviceId = request.headers["X-Shipard-Device"] ?? ""
        guard var device = devices[deviceId] else { return Self.error(401, "DEVICE_UNKNOWN") }
        if device.revoked { return Self.error(403, "DEVICE_REVOKED") }

        let challenge = request.headers["X-Shipard-Challenge"] ?? ""
        guard var issued = challenges[challenge], !issued.used, issued.deviceId == deviceId, issued.purpose == purpose else {
            return Self.error(401, "CHALLENGE_INVALID")
        }
        issued.used = true
        challenges[challenge] = issued

        guard
            let devicePurpose = DevicePurpose(rawValue: purpose),
            DeviceSigner.verify(
                signature: request.headers["X-Shipard-Signature"] ?? "",
                publicKey: device.publicKey,
                purpose: devicePurpose,
                deviceId: deviceId,
                challenge: challenge
            )
        else { return Self.error(401, "SIGNATURE_INVALID") }

        device.appVersion = request.headers["X-Shipard-App-Version"]
        devices[deviceId] = device
        return Self.success(body(device))
    }

    private static func success(_ data: JSONValue) -> Reply {
        .json(status: 200, ["success": true, "data": data])
    }

    static func error(_ status: Int, _ code: String) -> Reply {
        .json(status: status, ["success": false, "error": ["code": .string(code), "message": .string(code)]])
    }

    private static func randomChallenge() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: .min ... .max)
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// `URLProtocol`, který požadavky předává falešnému serveru podle hostu.
/// `@unchecked Sendable` a `nonisolated(unsafe)`: instanci řídí URLSession,
/// sdílený seznam serverů chrání zámek.
final class FakeServerProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: Weak] = [:]

    private final class Weak {
        weak var server: FakeDeviceServer?
        init(_ server: FakeDeviceServer) { self.server = server }
    }

    static func register(_ server: FakeDeviceServer) {
        lock.withLock { servers[server.host] = Weak(server) }
    }

    static func unregister(host: String) {
        lock.withLock { _ = servers.removeValue(forKey: host) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let server = Self.lock.withLock { Self.servers[request.url?.host ?? ""]?.server }
        guard let server, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }

        switch server.handle(request, body: Self.body(of: request)) {
        case .networkError(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .json(let status, let value):
            respond(url: url, status: status, contentType: "application/json", data: (try? value.serialized()) ?? Data())
        case .text(let status, let text):
            respond(url: url, status: status, contentType: "text/html", data: Data(text.utf8))
        }
    }

    override func stopLoading() {}

    private func respond(url: URL, status: Int, contentType: String, data: Data) {
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": contentType]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Tělo požadavku — `URLSession` ho protokolu předává jako proud.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// Úložiště, které nic neuloží — jako Keychain v sestavení bez Teamu.
struct UnavailableIdentityStore: IdentityStore {
    func identity(for dataSource: String) throws -> DeviceIdentity? {
        throw IdentityStoreError.keychain(-34018)
    }

    func save(_ identity: DeviceIdentity, for dataSource: String) throws {
        throw IdentityStoreError.keychain(-34018)
    }

    func delete(for dataSource: String) throws {
        throw IdentityStoreError.keychain(-34018)
    }

    func dataSources() throws -> [String] {
        throw IdentityStoreError.keychain(-34018)
    }
}
