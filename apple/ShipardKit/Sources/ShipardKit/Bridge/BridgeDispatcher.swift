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
    private let devices: DeviceService
    private let logger = Logger(subsystem: "app.shipard.client", category: "bridge")

    public init(environment: AppEnvironment, devices: DeviceService) {
        self.environment = environment
        self.devices = devices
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

        switch method {
        case .info:
            return await info(dataSource: dataSource)

        case .deviceRegister:
            let dataSource = try requireDataSource(dataSource, for: name)
            guard let challenge = params["challenge"]?.stringValue, !challenge.isEmpty else {
                throw BridgeError(.invalidParams, "challenge must be a non-empty string")
            }
            let registration = try await devices.register(challenge: challenge, dataSource: dataSource)
            return [
                "deviceId": .string(registration.deviceId),
                "algorithm": .string(DeviceSigner.algorithm),
                "publicKey": .string(registration.publicKey),
                "signature": .string(registration.signature),
            ]

        case .deviceSync:
            let dataSource = try requireDataSource(dataSource, for: name)
            try await devices.sync(dataSource: dataSource)
            return await info(dataSource: dataSource)

        default:
            throw BridgeError(.notSupported, "This version of the app does not offer \(name)")
        }
    }

    /// Metody `device.*` mimo zdroj dat nejsou (kontrakt §1).
    private func requireDataSource(_ dataSource: String?, for method: String) throws -> String {
        guard let dataSource else {
            throw BridgeError(.notSupported, "\(method) is not available outside a data source")
        }
        return dataSource
    }

    /// `info` (§3.1). Mimo zdroj dat bez identity, `unregistered` a bez capabilities.
    private func info(dataSource: String?) async -> JSONValue {
        var info: [String: JSONValue] = [
            "apiVersion": .number(Double(BridgeContract.apiVersion)),
            "app": [
                "version": .string(environment.version.version),
                "build": .string(environment.version.build),
            ],
            "platform": .string(environment.platform.rawValue),
            "osVersion": .string(environment.osVersion),
            "dataSource": .null,
            "deviceId": .null,
            "keyStorage": .string(devices.preferredKeyStorage.rawValue),
            "mode": .string(DeviceMode.unregistered.rawValue),
            // Profily přinese task 6 — do té doby `null` i v režimu `shared`.
            "profile": .null,
            "capabilities": [],
        ]
        if let dataSource {
            let state = await devices.state(for: dataSource)
            info["dataSource"] = .string(dataSource)
            info["deviceId"] = .string(state.deviceId)
            info["keyStorage"] = .string(state.keyStorage.rawValue)
            info["mode"] = .string(state.mode.rawValue)
            info["capabilities"] = [.string(BridgeCapability.device.rawValue)]
        }
        return .object(info)
    }
}
