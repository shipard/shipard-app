import Foundation

// Výčty kontraktu mostu verze 1 (shipard:docs/native-bridge.md). Kontrakt se
// tady nemění ani nerozšiřuje — co v něm není, aplikace neimplementuje.

public enum BridgeContract {
    /// §2.4
    public static let apiVersion = 1
}

/// Metody kontraktu (§3) — jediný seznam v aplikaci.
public enum BridgeMethod: String, CaseIterable, Sendable {
    case info
    case deviceRegister = "device.register"
    case deviceSync = "device.sync"
    case deviceEnroll = "device.enroll"
    case peripheralsList = "peripherals.list"
    case printSubmit = "print.submit"
    case sessionLock = "session.lock"
    case sessionTake = "session.take"
    case authExternal = "auth.external"

    /// Co tato verze aplikace umí. Ostatní metody kontraktu zná, ale nenabízí
    /// (`NOT_SUPPORTED`); cokoli mimo kontrakt je `UNKNOWN_METHOD`.
    public static let implemented: Set<BridgeMethod> = [.info, .deviceRegister, .deviceSync]
}

/// Capabilities (§2.5), které aplikace umí nabídnout.
public enum BridgeCapability: String, Sendable {
    case device
}

/// Obecné chybové kódy mostu (§2.3).
public enum BridgeErrorCode: String, Sendable {
    case unknownMethod = "UNKNOWN_METHOD"
    case invalidParams = "INVALID_PARAMS"
    case notSupported = "NOT_SUPPORTED"
    case notRegistered = "NOT_REGISTERED"
    case deviceRevoked = "DEVICE_REVOKED"
    case networkError = "NETWORK_ERROR"
    case serverError = "SERVER_ERROR"
    case cancelled = "CANCELLED"
    case internalError = "INTERNAL_ERROR"
}

/// Chyba volání mostu `{code, message, details?}` (§2.3). `message` je text
/// pro vývojáře, anglicky.
public struct BridgeError: Error, Equatable, Sendable {
    public let code: BridgeErrorCode
    public let message: String
    public let details: JSONValue?

    public init(_ code: BridgeErrorCode, _ message: String, details: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.details = details
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "code": .string(code.rawValue),
            "message": .string(message),
        ]
        if let details {
            object["details"] = details
        }
        return .object(object)
    }
}

/// §3.1 `platform`
public enum DevicePlatform: String, Sendable {
    case macos
    case ipados
    case ios
}

/// §3.1 `keyStorage`
public enum KeyStorage: String, Codable, Sendable {
    case secureEnclave
    case keychain
}

/// §1 Režimy zařízení
public enum DeviceMode: String, Codable, Sendable {
    case unregistered
    case personal
    case shared
}

/// Odpověď nativní strany. Do JS jde vždy jako obálka — chybový řetězec
/// `replyHandler` by tam skončil jako `Error` se zprávou, ne jako objekt s `code`.
public enum BridgeResponse: Equatable, Sendable {
    case success(JSONValue)
    case failure(BridgeError)

    /// `{ok: true, result}` nebo `{ok: false, error: {code, message, details?}}`.
    public var envelope: JSONValue {
        switch self {
        case .success(let result):
            return ["ok": true, "result": result]
        case .failure(let error):
            return ["ok": false, "error": error.json]
        }
    }
}
