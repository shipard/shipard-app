// Fixture interoperability podpisu zařízení (#177 U48): klíč P-256 a podpisy
// z CryptoKitu, vyrobené **týmž `DeviceSigner` jako aplikace**. Server je
// ověřuje v `DeviceKeyTest` (shipard:tests/Fixtures/Devices/) — hlídá, že
// aplikace a server skládají tentýž řetězec a rozumí si ve formátu klíče
// (SPKI DER) i podpisu (DER).
//
// Klíč je softwarový; kódování veřejného klíče i podpisu je stejné jako
// u klíče ze Secure Enclave.
//
// Fixture se generuje jednou a commituje; nový běh dá jiný klíč i podpisy:
//
//   cd apple/ShipardKit
//   swift run make-device-fixture > ../../testing/fixtures/devices/cryptokit-es256.json

import Foundation
import ShipardKit

/// Řetězec JSON. Hodnoty fixture jsou base64, UUID a řetězec s `|` — stačí
/// ošetřit uvozovky, zpětné lomítko a řídicí znaky.
func quoted(_ text: String) -> String {
    var result = "\""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "\"": result += "\\\""
        case "\\": result += "\\\\"
        case _ where scalar.value < 0x20: result += String(format: "\\u%04x", scalar.value)
        default: result.unicodeScalars.append(scalar)
        }
    }
    return result + "\""
}

/// Výzva jako na serveru: 32 náhodných bajtů v base64url.
func randomChallenge() -> String {
    var generator = SystemRandomNumberGenerator()
    let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    return Data(bytes).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let key = try SoftwareKeyFactory().generate()
let deviceId = DeviceIdentity.new().deviceId

// Čtyři kola všech účelů: DER kóduje r a s proměnnou délkou (úvodní nula
// u čísla s nejvyšším bitem), jediný vzorek by nepokryl všechny tvary.
var signatures: [String] = []
for _ in 0..<4 {
    for purpose in DevicePurpose.allCases {
        let challenge = randomChallenge()
        let signature = try DeviceSigner.sign(purpose: purpose, deviceId: deviceId, challenge: challenge, with: key)
        signatures.append("""
                {
                  "purpose": \(quoted(purpose.rawValue)),
                  "challenge": \(quoted(challenge)),
                  "signingString": \(quoted(DeviceSigner.signingString(purpose: purpose, deviceId: deviceId, challenge: challenge))),
                  "signature": \(quoted(signature))
                }
            """)
    }
}

// Stejný tvar a pořadí polí jako fixture z WebCrypto.
print("""
    {
      "source": \(quoted("CryptoKit (P256.Signing) via apple/ShipardKit make-device-fixture")),
      "algorithm": \(quoted(DeviceSigner.algorithm)),
      "deviceId": \(quoted(deviceId)),
      "publicKey": \(quoted(DeviceSigner.publicKey(of: key))),
      "signatures": [
    \(signatures.joined(separator: ",\n"))
      ]
    }
    """)
