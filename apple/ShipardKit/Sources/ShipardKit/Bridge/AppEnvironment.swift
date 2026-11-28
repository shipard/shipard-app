import Foundation

/// Co o sobě aplikace hlásí v `info` (kontrakt §3.1) a co se za běhu nemění.
public struct AppEnvironment: Equatable, Sendable {
    public let version: AppVersion
    public let platform: DevicePlatform
    public let osVersion: String

    public init(version: AppVersion, platform: DevicePlatform, osVersion: String) {
        self.version = version
        self.platform = platform
        self.osVersion = osVersion
    }

    /// Prostředí běžící aplikace. Platformu dodává aplikace — iPad od iPhonu
    /// rozliší jen UIKit.
    public static func current(version: AppVersion, platform: DevicePlatform) -> AppEnvironment {
        AppEnvironment(
            version: version,
            platform: platform,
            osVersion: osVersionText(ProcessInfo.processInfo.operatingSystemVersion)
        )
    }

    /// `26.1`, s opravnou verzí `26.1.2`.
    static func osVersionText(_ version: OperatingSystemVersion) -> String {
        if version.patchVersion == 0 {
            return "\(version.majorVersion).\(version.minorVersion)"
        }
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }
}
