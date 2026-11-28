import Foundation

/// Adresa API zdroje dat stránky (#177 U45, kontrakt §1) — stejným pravidlem
/// jako webová aplikace (`shipard:frontend/src/api/config.js`). Podle ní se
/// rozlišuje identita zařízení a míří na ni podepsaná volání; webová aplikace
/// ji porovnává s `location.origin + API_BASE_URL` znak po znaku.
public enum DataSourceAddress {
    /// ID zdroje dat jako první segment cesty — regulární výraz z `config.js`.
    /// `Regex` není `Sendable`; hodnota je neměnná a jen se čte.
    nonisolated(unsafe) private static let idPrefix = /^\/([a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4})\//

    /// - Returns: `nil` mimo zdroj dat: nepovolený origin, nebo ruční vývojový
    ///   origin bez ID v cestě (vývojářský dashboard `/_dev/`).
    public static func resolve(pageURL: URL, policy: OriginPolicy) -> String? {
        guard let origin = WebOrigin(url: pageURL), policy.isAllowed(origin) else { return nil }

        // Vývoj: ID zdroje dat v cestě → `<origin>/<ID>/api/v1`.
        if let match = pageURL.path(percentEncoded: true).prefixMatch(of: idPrefix) {
            return "\(origin.serialized)/\(match.1)/api/v1"
        }
        // Hosting: jeden origin = jeden zdroj dat.
        if policy.hosting(for: origin) != nil {
            return "\(origin.serialized)/api/v1"
        }
        return nil
    }
}
