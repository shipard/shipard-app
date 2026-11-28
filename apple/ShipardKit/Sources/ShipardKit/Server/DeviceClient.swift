import Foundation

/// Chyba volání serveru — ještě ne chyba mostu; tu z ní dělá `DeviceService`.
public enum DeviceClientError: Error, Equatable, Sendable {
    /// Server není dosažitelný nebo vypršel časový limit.
    case network(String)
    /// Server odpověděl chybou: stav HTTP a kód z obálky (`error.code`), je-li.
    case server(status: Int, code: String?)
}

/// Podepsaná volání serveru (kontrakt §7, #177 U46). Míří na adresu API
/// zdroje dat, nenesou session uživatele a pro každé volání si berou novou
/// výzvu.
public struct DeviceClient: Sendable {
    public static let timeout: TimeInterval = 15

    private let session: URLSession
    private let appVersion: String

    /// - Parameters:
    ///   - session: výchozí je efemérní — žádné cookies ani cache WebView.
    ///   - appVersion: `info.app.version` pro hlavičku `X-Shipard-App-Version`.
    public init(session: URLSession = DeviceClient.makeSession(), appVersion: String) {
        self.session = session
        self.appVersion = appVersion
    }

    /// Efemérní `URLSession` s časovým limitem 15 s. `protocolClasses` slouží
    /// testům proti falešnému serveru.
    public static func makeSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        if let protocolClasses {
            configuration.protocolClasses = protocolClasses
        }
        return URLSession(configuration: configuration)
    }

    /// Podepsané volání: nová výzva s účelem endpointu, podpis, hlavičky §7.1.
    ///
    /// - Returns: obsah `data` z obálky odpovědi.
    public func signedCall(
        _ method: String,
        _ path: String,
        purpose: DevicePurpose,
        body: JSONValue? = nil,
        dataSource: String,
        deviceId: String,
        key: any DeviceSigningKey
    ) async throws -> JSONValue {
        let challenge = try await challenge(dataSource: dataSource, deviceId: deviceId, purpose: purpose)
        let signature: String
        do {
            signature = try DeviceSigner.sign(purpose: purpose, deviceId: deviceId, challenge: challenge, with: key)
        } catch {
            throw BridgeError(.internalError, "Signing failed: \(error.localizedDescription)")
        }
        return try await send(method, dataSource + path, body: body, headers: [
            "X-Shipard-Device": deviceId,
            "X-Shipard-Challenge": challenge,
            "X-Shipard-Signature": signature,
            // Nepovinná: server si podle ní aktualizuje verzi aplikace u zařízení.
            "X-Shipard-App-Version": appVersion,
        ])
    }

    /// `POST /_devices/challenge` — výzva je jednorázová a vázaná na účel a zařízení.
    func challenge(dataSource: String, deviceId: String, purpose: DevicePurpose) async throws -> String {
        let data = try await send(
            "POST",
            dataSource + "/_devices/challenge",
            body: ["deviceId": .string(deviceId), "purpose": .string(purpose.rawValue)],
            headers: [:]
        )
        guard let challenge = data["challenge"]?.stringValue, !challenge.isEmpty else {
            throw DeviceClientError.server(status: 200, code: nil)
        }
        return challenge
    }

    /// Jedno volání s obálkou `{success, data}` / `{success: false, error}`
    /// (shipard:docs/rest-api.md §4).
    private func send(_ method: String, _ address: String, body: JSONValue?, headers: [String: String]) async throws -> JSONValue {
        guard let url = URL(string: address) else {
            throw DeviceClientError.network("Invalid address \(address)")
        }
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? body.serialized()
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DeviceClientError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw DeviceClientError.network("Not an HTTP response")
        }

        let payload = JSONValue.parse(data)
        if (200...299).contains(http.statusCode), payload?["success"] == true {
            if let result = payload?["data"], !result.isNull {
                return result
            }
            return [:]
        }
        throw DeviceClientError.server(status: http.statusCode, code: payload?["error"]?["code"]?.stringValue)
    }
}
