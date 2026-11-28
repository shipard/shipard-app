import Foundation

/// Ručně zadaná adresa vývojového serveru (#177 D37) — jen ve vývojovém
/// sestavení. `https` kdekoli, `http` jen na privátní adrese IPv4 a `localhost`.
public struct ManualAddress: Hashable, Sendable {
    /// Adresa, jak ji vývojář zadal — tu aplikace otevře.
    public let url: URL
    /// Origin, který se tím povoluje.
    public let origin: WebOrigin

    public enum Failure: Error, Equatable {
        case invalidURL
        case unsupportedScheme
        case credentialsNotAllowed
        /// `http` mimo privátní adresu IPv4 a `localhost`.
        case insecureHost
    }

    public static func parse(_ text: String) -> Result<ManualAddress, Failure> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(),
            let url = components.url
        else { return .failure(.invalidURL) }
        guard scheme == "http" || scheme == "https" else { return .failure(.unsupportedScheme) }
        guard components.user == nil, components.password == nil else {
            return .failure(.credentialsNotAllowed)
        }
        guard let origin = WebOrigin(url: url) else { return .failure(.invalidURL) }
        if scheme == "http", !PrivateIPv4.isLocalDevelopmentHost(origin.host) {
            return .failure(.insecureHost)
        }
        return .success(ManualAddress(url: url, origin: origin))
    }
}

/// Privátní rozsahy IPv4 (RFC 1918) a smyčka — kde smí vývojové sestavení
/// mluvit `http`.
public enum PrivateIPv4 {
    /// Čtyři desítkové oktety; nic jiného (zkrácené, šestnáctkové ani osmičkové
    /// zápisy) adresa není.
    public static func octets(_ host: String) -> [UInt8]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [UInt8] = []
        for part in parts {
            guard
                (1...3).contains(part.count),
                part.allSatisfy({ $0.isASCII && $0.isNumber }),
                part.count == 1 || part.first != "0",
                let value = UInt8(part)
            else { return nil }
            octets.append(value)
        }
        return octets
    }

    public static func isPrivate(_ host: String) -> Bool {
        guard let o = octets(host) else { return false }
        return o[0] == 10
            || (o[0] == 172 && (16...31).contains(o[1]))
            || (o[0] == 192 && o[1] == 168)
    }

    public static func isLoopback(_ host: String) -> Bool {
        guard let o = octets(host) else { return false }
        return o[0] == 127
    }

    /// Privátní adresa IPv4, smyčka nebo `localhost`.
    public static func isLocalDevelopmentHost(_ host: String) -> Bool {
        host == "localhost" || isPrivate(host) || isLoopback(host)
    }
}
