import Foundation

/// Verze a číslo sestavení aplikace (#177 U50). Jeden zdroj pro obrazovku
/// O aplikaci, `info.app` mostu i hlavičku `X-Shipard-App-Version`.
public struct AppVersion: Equatable, Sendable {
    /// `CFBundleShortVersionString`, např. `0.1.0`.
    public let version: String
    /// `CFBundleVersion`, např. `1`.
    public let build: String

    public init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    public init(bundle: Bundle) {
        let info = bundle.infoDictionary ?? [:]
        self.init(
            version: info["CFBundleShortVersionString"] as? String ?? "0",
            build: info["CFBundleVersion"] as? String ?? "0"
        )
    }
}
