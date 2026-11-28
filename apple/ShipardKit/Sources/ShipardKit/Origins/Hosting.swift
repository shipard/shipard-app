import Foundation

/// Hosting Shipardu, ke kterému se sestavení aplikace smí připojit (#177 D37):
/// portál a doména, pod kterou běží zdroje dat.
public struct Hosting: Hashable, Sendable {
    /// Adresa portálu hostingu — startovní stránka aplikace.
    public let portal: URL
    /// Doména hostingu malými písmeny; povolený je `https://<baseDomain>`
    /// a `https://*.<baseDomain>` na výchozím portu.
    public let baseDomain: String

    public init(portal: URL, baseDomain: String) throws {
        let domain = baseDomain.lowercased()
        guard Self.isDomain(domain) else {
            throw HostingError.invalidBaseDomain(baseDomain)
        }
        guard
            let origin = WebOrigin(url: portal),
            origin.scheme == "https",
            origin.isDefaultPort,
            Self.host(origin.host, isWithin: domain)
        else {
            throw HostingError.portalOutsideHosting(portal.absoluteString)
        }
        self.portal = portal
        self.baseDomain = domain
    }

    /// Patří origin tomuto hostingu? Jen `https` na výchozím portu; hranice
    /// domény je tečka — `evilshpd.dev` doméně `shpd.dev` nepatří.
    public func contains(_ origin: WebOrigin) -> Bool {
        origin.scheme == "https" && origin.isDefaultPort && Self.host(origin.host, isWithin: baseDomain)
    }

    private static func host(_ host: String, isWithin domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    private static func isDomain(_ text: String) -> Bool {
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty
                && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

public enum HostingError: Error, Equatable {
    case invalidBaseDomain(String)
    case portalOutsideHosting(String)
    case emptyList
}

/// Seznam hostingů ze souboru `hostings.json`, který je součástí sestavení.
public enum HostingList {
    private struct File: Decodable {
        struct Entry: Decodable {
            let portal: URL
            let baseDomain: String
        }

        let hostings: [Entry]
    }

    public static func decode(_ data: Data) throws -> [Hosting] {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard !file.hostings.isEmpty else { throw HostingError.emptyList }
        return try file.hostings.map { try Hosting(portal: $0.portal, baseDomain: $0.baseDomain) }
    }
}
