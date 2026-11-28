import Foundation

/// Povolené originy (#177 D37): hostingy ze sestavení a — jen ve vývojovém
/// sestavení — ručně zadané adresy. Jediné místo, které rozhoduje, kam smí
/// hlavní rámec a kde je most.
public struct OriginPolicy: Equatable, Sendable {
    public let hostings: [Hosting]
    /// Originy ručních adres. Vydané sestavení (Release) předává prázdný seznam.
    public let manualOrigins: [WebOrigin]

    public init(hostings: [Hosting], manualOrigins: [WebOrigin] = []) {
        self.hostings = hostings
        self.manualOrigins = manualOrigins
    }

    public func hosting(for origin: WebOrigin) -> Hosting? {
        hostings.first { $0.contains(origin) }
    }

    public func isManual(_ origin: WebOrigin) -> Bool {
        manualOrigins.contains(origin)
    }

    public func isAllowed(_ origin: WebOrigin) -> Bool {
        hosting(for: origin) != nil || isManual(origin)
    }

    public func isAllowed(_ url: URL) -> Bool {
        guard let origin = WebOrigin(url: url) else { return false }
        return isAllowed(origin)
    }

    /// Kam se aplikace otevře: posledně navštívená adresa, pokud je pořád na
    /// povoleném originu, jinak portál prvního hostingu.
    public func startURL(lastVisited: String?) -> URL? {
        if let lastVisited, let url = URL(string: lastVisited), isAllowed(url) {
            return url
        }
        return hostings.first?.portal
    }
}
