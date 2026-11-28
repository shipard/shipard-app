import Foundation

/// Zdrojový text obálky `window.shipardNative` pro `WKUserScript`.
public enum BridgeScript {
    /// Jméno handleru zpráv (`window.webkit.messageHandlers.shipard`).
    public static let handlerName = "shipard"

    private static let placeholder = "__SHIPARD_ALLOWED_ORIGINS__"

    public enum Failure: Error {
        case resourceMissing
    }

    /// `bridge.js` s doplněným seznamem povolených originů. Seznam je v JS jen
    /// proto, aby objekt mimo ně nevznikl; rozhoduje nativní kontrola původu.
    public static func source(policy: OriginPolicy) throws -> String {
        guard
            let url = Bundle.module.url(forResource: "bridge", withExtension: "js"),
            let template = try? String(contentsOf: url, encoding: .utf8),
            template.contains(placeholder)
        else {
            throw Failure.resourceMissing
        }

        let allowed: JSONValue = [
            "domains": .array(policy.hostings.map { .string($0.baseDomain) }),
            "origins": .array(policy.manualOrigins.map { .string($0.serialized) }),
        ]
        let json = String(decoding: try allowed.serialized(), as: UTF8.self)
        return template.replacingOccurrences(of: placeholder, with: json)
    }
}
