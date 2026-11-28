import CryptoKit
import Foundation
import Security

/// Uložená podoba klíče zařízení: kde klíč je a data, ze kterých ho jde
/// obnovit. U Secure Enclave jsou data jen odkaz použitelný na tomto
/// zařízení — soukromý klíč čip neopouští.
public struct StoredKey: Codable, Equatable, Sendable {
    public let storage: KeyStorage
    public let data: Data

    public init(storage: KeyStorage, data: Data) {
        self.storage = storage
        self.data = data
    }
}

/// Klíč zařízení P-256 (#177 D39).
public protocol DeviceSigningKey: Sendable {
    var stored: StoredKey { get }
    /// Veřejný klíč, SPKI DER.
    var publicKeyDER: Data { get }
    /// ECDSA se SHA-256 nad daty; podpis DER.
    func signatureDER(for data: Data) throws -> Data
}

/// Vznik a obnova klíče zařízení.
public protocol DeviceKeyFactory: Sendable {
    /// Kde vznikne nový klíč — hlásí se v `info.keyStorage`, dokud žádný není.
    var preferredStorage: KeyStorage { get }
    func generate() throws -> any DeviceSigningKey
    func restore(_ stored: StoredKey) throws -> any DeviceSigningKey
}

public enum DeviceKeyError: Error, Equatable {
    case accessControl
    case unsupportedStorage(KeyStorage)
}

/// Softwarový klíč CryptoKitu — kde není Secure Enclave (simulátor). Stejné
/// kódování veřejného klíče i podpisu jako klíč ze Secure Enclave.
struct SoftwareSigningKey: DeviceSigningKey {
    private let key: P256.Signing.PrivateKey

    init() {
        key = P256.Signing.PrivateKey()
    }

    init(rawRepresentation: Data) throws {
        key = try P256.Signing.PrivateKey(rawRepresentation: rawRepresentation)
    }

    var stored: StoredKey { StoredKey(storage: .keychain, data: key.rawRepresentation) }
    var publicKeyDER: Data { key.publicKey.derRepresentation }

    func signatureDER(for data: Data) throws -> Data {
        try key.signature(for: data).derRepresentation
    }
}

/// Klíč v Secure Enclave. Přístup jen `privateKeyUsage` — podpis bez
/// potvrzení uživatelem; data klíče patří jen tomuto zařízení.
struct SecureEnclaveSigningKey: DeviceSigningKey {
    private let key: SecureEnclave.P256.Signing.PrivateKey

    init() throws {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            .privateKeyUsage,
            &error
        ) else {
            throw DeviceKeyError.accessControl
        }
        key = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access)
    }

    init(dataRepresentation: Data) throws {
        key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: dataRepresentation)
    }

    var stored: StoredKey { StoredKey(storage: .secureEnclave, data: key.dataRepresentation) }
    var publicKeyDER: Data { key.publicKey.derRepresentation }

    func signatureDER(for data: Data) throws -> Data {
        try key.signature(for: data).derRepresentation
    }
}

/// Klíče běžící aplikace: Secure Enclave, kde je; jinak softwarový klíč.
public struct SystemKeyFactory: DeviceKeyFactory {
    public init() {}

    public var preferredStorage: KeyStorage {
        SecureEnclave.isAvailable ? .secureEnclave : .keychain
    }

    public func generate() throws -> any DeviceSigningKey {
        switch preferredStorage {
        case .secureEnclave: try SecureEnclaveSigningKey()
        case .keychain: SoftwareSigningKey()
        }
    }

    public func restore(_ stored: StoredKey) throws -> any DeviceSigningKey {
        switch stored.storage {
        case .secureEnclave: try SecureEnclaveSigningKey(dataRepresentation: stored.data)
        case .keychain: try SoftwareSigningKey(rawRepresentation: stored.data)
        }
    }
}

/// Jen softwarové klíče — testy a generátor fixture (`make-device-fixture`).
public struct SoftwareKeyFactory: DeviceKeyFactory {
    public init() {}

    public var preferredStorage: KeyStorage { .keychain }

    public func generate() throws -> any DeviceSigningKey {
        SoftwareSigningKey()
    }

    public func restore(_ stored: StoredKey) throws -> any DeviceSigningKey {
        guard stored.storage == .keychain else {
            throw DeviceKeyError.unsupportedStorage(stored.storage)
        }
        return try SoftwareSigningKey(rawRepresentation: stored.data)
    }
}
