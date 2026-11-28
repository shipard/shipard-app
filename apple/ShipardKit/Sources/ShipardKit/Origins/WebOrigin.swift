import Foundation

/// Origin stránky — schéma, host a port — v tomtéž tvaru, v jakém ho vrací
/// `location.origin`: malými písmeny a bez výchozího portu.
public struct WebOrigin: Hashable, Sendable, CustomStringConvertible {
    public let scheme: String
    public let host: String
    /// `nil` = výchozí port schématu (80 pro `http`, 443 pro `https`).
    public let port: Int?

    /// - Parameter port: `nil` nebo `0` znamená výchozí port (tak ho hlásí `WKSecurityOrigin`).
    public init?(scheme: String, host: String, port: Int?) {
        let scheme = scheme.lowercased()
        let host = host.lowercased()
        guard scheme == "http" || scheme == "https", !host.isEmpty else { return nil }
        if let port, port != 0 {
            guard (1...65535).contains(port) else { return nil }
            self.port = port == Self.defaultPort(of: scheme) ? nil : port
        } else {
            self.port = nil
        }
        self.scheme = scheme
        self.host = host
    }

    /// Origin adresy `http` nebo `https`; jiná schémata origin pro most nemají.
    public init?(url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
            let scheme = components.scheme,
            let host = components.encodedHost
        else { return nil }
        self.init(scheme: scheme, host: host, port: components.port)
    }

    public var isDefaultPort: Bool { port == nil }

    /// `https://firma.example.com`, `http://10.0.0.5:8080` — shodné s `location.origin`.
    public var serialized: String {
        if let port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    public var description: String { serialized }

    private static func defaultPort(of scheme: String) -> Int {
        scheme == "https" ? 443 : 80
    }
}
