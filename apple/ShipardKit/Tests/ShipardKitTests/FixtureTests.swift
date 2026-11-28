import Foundation
import Testing

@testable import ShipardKit

/// Fixtures podpisu oběma směry (#177 U48): podpisy z WebCrypto (kopie
/// z hlavního repa — tak podepisuje simulace mostu a tak ověřuje server)
/// i z CryptoKitu (tak podepisuje aplikace). Soubory jsou společné pro
/// platformy v `testing/fixtures/devices/`.
@Suite("Fixtures podpisu")
struct FixtureTests {
    struct Fixture: Decodable {
        struct Signature: Decodable {
            let purpose: String
            let challenge: String
            let signingString: String
            let signature: String
        }

        let source: String
        let algorithm: String
        let deviceId: String
        let publicKey: String
        let signatures: [Signature]
    }

    static func load(_ name: String) throws -> Fixture {
        // apple/ShipardKit/Tests/ShipardKitTests/FixtureTests.swift → kořen repa
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            root.deleteLastPathComponent()
        }
        let url = root.appendingPathComponent("testing/fixtures/devices/\(name)")
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    @Test("podpisy z fixture projdou", arguments: ["webcrypto-es256.json", "cryptokit-es256.json"])
    func signaturesVerify(name: String) throws {
        let fixture = try Self.load(name)
        #expect(fixture.algorithm == DeviceSigner.algorithm)
        #expect(!fixture.signatures.isEmpty)

        for entry in fixture.signatures {
            let purpose = try #require(DevicePurpose(rawValue: entry.purpose), "\(entry.purpose)")
            #expect(DeviceSigner.verify(
                signature: entry.signature,
                publicKey: fixture.publicKey,
                purpose: purpose,
                deviceId: fixture.deviceId,
                challenge: entry.challenge
            ), "\(name): \(entry.purpose) \(entry.challenge)")
        }
    }

    @Test("signingString z fixture je řetězec z DeviceSigner", arguments: ["webcrypto-es256.json", "cryptokit-es256.json"])
    func signingStringMatches(name: String) throws {
        let fixture = try Self.load(name)
        for entry in fixture.signatures {
            let purpose = try #require(DevicePurpose(rawValue: entry.purpose))
            #expect(DeviceSigner.signingString(purpose: purpose, deviceId: fixture.deviceId, challenge: entry.challenge) == entry.signingString)
        }
    }

    @Test("jiný účel, výzva nebo zařízení neprojde", arguments: ["webcrypto-es256.json", "cryptokit-es256.json"])
    func tamperedDoesNotVerify(name: String) throws {
        let fixture = try Self.load(name)
        for entry in fixture.signatures {
            let purpose = try #require(DevicePurpose(rawValue: entry.purpose))
            func verify(_ purpose: DevicePurpose, _ deviceId: String, _ challenge: String) -> Bool {
                DeviceSigner.verify(
                    signature: entry.signature, publicKey: fixture.publicKey,
                    purpose: purpose, deviceId: deviceId, challenge: challenge
                )
            }
            for other in DevicePurpose.allCases where other != purpose {
                #expect(!verify(other, fixture.deviceId, entry.challenge))
            }
            #expect(!verify(purpose, fixture.deviceId, entry.challenge + "x"))
            #expect(!verify(purpose, fixture.deviceId, String(entry.challenge.dropLast())))
            #expect(!verify(purpose, "00000000-0000-4000-8000-000000000000", entry.challenge))
        }
    }

    @Test("podpis jedné výzvy neprojde pro jinou výzvu téže fixture")
    func signaturesAreNotInterchangeable() throws {
        let fixture = try Self.load("cryptokit-es256.json")
        let first = try #require(fixture.signatures.first)
        let purpose = try #require(DevicePurpose(rawValue: first.purpose))
        for other in fixture.signatures.dropFirst() where other.purpose == first.purpose {
            #expect(!DeviceSigner.verify(
                signature: other.signature, publicKey: fixture.publicKey,
                purpose: purpose, deviceId: fixture.deviceId, challenge: first.challenge
            ))
        }
    }

    @Test("fixture z WebCrypto je kopie z hlavního repa")
    func webCryptoSource() throws {
        let fixture = try Self.load("webcrypto-es256.json")
        #expect(fixture.source == "WebCrypto (Node) via frontend/src/native/mock/deviceKey.js")
        #expect(Set(fixture.signatures.map(\.purpose)) == ["register", "self", "peripherals"])
    }

    @Test("fixture z CryptoKitu: čtyři kola všech účelů, tvar jako u WebCrypto")
    func cryptoKitShape() throws {
        let fixture = try Self.load("cryptokit-es256.json")
        #expect(fixture.source == "CryptoKit (P256.Signing) via apple/ShipardKit make-device-fixture")
        #expect(fixture.deviceId == fixture.deviceId.lowercased())
        #expect(UUID(uuidString: fixture.deviceId) != nil)
        #expect(fixture.signatures.count == 16)
        for purpose in DevicePurpose.allCases {
            #expect(fixture.signatures.filter { $0.purpose == purpose.rawValue }.count == 4)
        }
        // SPKI klíče P-256 má 91 bajtů; server bere nejvýš 200 znaků base64.
        #expect(Data(base64Encoded: fixture.publicKey)?.count == 91)
        // DER podpis P-256 má nejvýš 72 bajtů; server bere nejvýš 128 znaků base64.
        #expect(fixture.signatures.allSatisfy { $0.signature.count <= 128 })
        #expect(Set(fixture.signatures.map(\.challenge)).count == 16)
    }
}
