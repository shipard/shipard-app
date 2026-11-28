import CryptoKit
import Foundation

/// Účel výzvy (kontrakt §7.2) — součást podepisovaného řetězce; každý
/// podepsaný endpoint má svůj. Účely `enroll`, `pin-login` a `lock` přidá task 6.
public enum DevicePurpose: String, CaseIterable, Sendable {
    case register
    case selfState = "self"
    case peripherals
    case printerProfiles = "printer-profiles"
}

/// Podpis zařízení (kontrakt §7.1): ECDSA P-256 se SHA-256 (`ES256`), podpis
/// DER v base64, veřejný klíč SPKI DER v base64.
///
/// **Jediné místo, kde se skládá podepisovaný řetězec.** Stejnou funkcí
/// podepisuje aplikace i generátor fixture (`make-device-fixture`).
public enum DeviceSigner {
    public static let algorithm = "ES256"

    private static let prefix = "shipard-device-v1"

    /// `shipard-device-v1|<účel>|<deviceId>|<výzva>` (UTF-8).
    public static func signingString(purpose: DevicePurpose, deviceId: String, challenge: String) -> String {
        "\(prefix)|\(purpose.rawValue)|\(deviceId)|\(challenge)"
    }

    /// Podpis řetězce s daným účelem — DER v base64.
    public static func sign(
        purpose: DevicePurpose,
        deviceId: String,
        challenge: String,
        with key: any DeviceSigningKey
    ) throws -> String {
        let message = Data(signingString(purpose: purpose, deviceId: deviceId, challenge: challenge).utf8)
        return try key.signatureDER(for: message).base64EncodedString()
    }

    /// Veřejný klíč — SPKI DER v base64.
    public static func publicKey(of key: any DeviceSigningKey) -> String {
        key.publicKeyDER.base64EncodedString()
    }

    /// Ověření podpisu stejně, jako ho ověřuje server (`DeviceKey::verify`).
    /// Aplikace ho nepotřebuje; slouží testům a fixtures oběma směry (#177 U48).
    public static func verify(
        signature: String,
        publicKey: String,
        purpose: DevicePurpose,
        deviceId: String,
        challenge: String
    ) -> Bool {
        guard
            let keyData = Data(base64Encoded: publicKey),
            let signatureData = Data(base64Encoded: signature),
            let key = try? P256.Signing.PublicKey(derRepresentation: keyData),
            let parsed = try? P256.Signing.ECDSASignature(derRepresentation: signatureData)
        else { return false }
        let message = Data(signingString(purpose: purpose, deviceId: deviceId, challenge: challenge).utf8)
        return key.isValidSignature(parsed, for: message)
    }
}
