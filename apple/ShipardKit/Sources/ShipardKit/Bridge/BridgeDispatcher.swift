import Foundation
import os

/// Odkud volání mostu přišlo — to, co o zprávě ví WebKit, ne co tvrdí stránka.
public struct BridgeCallContext: Equatable, Sendable {
    /// Adresa dokumentu volajícího rámce.
    public let pageURL: URL?
    /// Origin volajícího rámce (`WKFrameInfo.securityOrigin`).
    public let origin: WebOrigin?
    public let isMainFrame: Bool

    public init(pageURL: URL?, origin: WebOrigin?, isMainFrame: Bool) {
        self.pageURL = pageURL
        self.origin = origin
        self.isMainFrame = isMainFrame
    }
}

/// Dispečer mostu (#177 U44): vstup je zpráva `{method, params}` a kontext
/// volání, výstup obálka odpovědi. Nezávisí na WebKitu — testuje se `swift test`.
public final class BridgeDispatcher: Sendable {
    private let environment: AppEnvironment
    private let logger = Logger(subsystem: "app.shipard.client", category: "bridge")

    public init(environment: AppEnvironment) {
        self.environment = environment
    }

    /// - Parameters:
    ///   - message: tělo zprávy z JS; `nil`, když ho nešlo převést na JSON.
    ///   - policy: povolené originy v okamžiku volání.
    public func handle(message: JSONValue?, context: BridgeCallContext, policy: OriginPolicy) async -> BridgeResponse {
        do {
            return .success(try await dispatch(message: message, context: context, policy: policy))
        } catch let error as BridgeError {
            return .failure(error)
        } catch {
            return .failure(BridgeError(.internalError, "Unexpected error: \(error.localizedDescription)"))
        }
    }

    private func dispatch(message: JSONValue?, context: BridgeCallContext, policy: OriginPolicy) async throws -> JSONValue {
        // Kontrola původu u každého volání (kontrakt §2.2, §9) — rozhoduje ona,
        // ne obálka v JS: handler jde zavolat i přímo.
        guard context.isMainFrame, let origin = context.origin, policy.isAllowed(origin) else {
            logger.error(
                "Bridge call refused: origin \(context.origin?.serialized ?? "none", privacy: .public), main frame \(context.isMainFrame)"
            )
            throw BridgeError(.notSupported, "The bridge is not available for this page")
        }

        guard let message, message.objectValue != nil, let name = message["method"]?.stringValue else {
            throw BridgeError(.invalidParams, "method must be a string")
        }
        guard let method = BridgeMethod(rawValue: name) else {
            throw BridgeError(.unknownMethod, "Unknown method \(name)")
        }

        let params: [String: JSONValue]
        switch message["params"] {
        case nil, .some(.null):
            params = [:]
        case .some(.object(let object)):
            params = object
        default:
            throw BridgeError(.invalidParams, "params must be an object")
        }

        guard BridgeMethod.implemented.contains(method) else {
            throw BridgeError(.notSupported, "This version of the app does not offer \(name)")
        }

        // Zdroj dat stránky. Adresa dokumentu musí patřit originu, který hlásí WebKit.
        let dataSource = context.pageURL.flatMap { url -> String? in
            guard WebOrigin(url: url) == origin else { return nil }
            return DataSourceAddress.resolve(pageURL: url, policy: policy)
        }

        _ = params
        switch method {
        case .info:
            return info(dataSource: dataSource)
        default:
            throw BridgeError(.notSupported, "This version of the app does not offer \(name)")
        }
    }

    /// `info` (§3.1).
    private func info(dataSource: String?) -> JSONValue {
        [
            "apiVersion": .number(Double(BridgeContract.apiVersion)),
            "app": [
                "version": .string(environment.version.version),
                "build": .string(environment.version.build),
            ],
            "platform": .string(environment.platform.rawValue),
            "osVersion": .string(environment.osVersion),
            "dataSource": dataSource.map(JSONValue.string) ?? .null,
            "deviceId": .null,
            "keyStorage": .string(environment.preferredKeyStorage.rawValue),
            "mode": .string(DeviceMode.unregistered.rawValue),
            "profile": .null,
            "capabilities": [],
        ]
    }
}
