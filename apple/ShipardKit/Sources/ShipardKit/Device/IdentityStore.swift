import Foundation
import Security

/// Identita zařízení v jednom zdroji dat (#177 D39, kontrakt §1): `deviceId`
/// vzniká při prvním `info`, klíč při prvním `device.register`, stav přináší
/// `device.sync`.
public struct DeviceIdentity: Codable, Equatable, Sendable {
    /// UUID malými písmeny. Server ho porovnává přesně a je součástí podpisu,
    /// proto se po vzniku nemění.
    public var deviceId: String
    public var key: StoredKey?
    /// Stav z posledního `device.sync`.
    public var mode: DeviceMode
    /// Název zařízení ze záznamu v Shipardu.
    public var name: String?

    public init(deviceId: String, key: StoredKey? = nil, mode: DeviceMode = .unregistered, name: String? = nil) {
        self.deviceId = deviceId
        self.key = key
        self.mode = mode
        self.name = name
    }

    /// Nová identita s čerstvým `deviceId` (UUID v4).
    public static func new() -> DeviceIdentity {
        DeviceIdentity(deviceId: UUID().uuidString.lowercased())
    }
}

/// Úložiště identit — jedna pro každou adresu API zdroje dat. V aplikaci
/// Keychain, v testech paměť.
public protocol IdentityStore: Sendable {
    func identity(for dataSource: String) throws -> DeviceIdentity?
    func save(_ identity: DeviceIdentity, for dataSource: String) throws
    /// Smazání identity (`DEVICE_REVOKED`) je jedna operace.
    func delete(for dataSource: String) throws
    func dataSources() throws -> [String]
}

/// Identity v paměti — testy. `@unchecked Sendable`: stav chrání zámek.
public final class InMemoryIdentityStore: IdentityStore, @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [String: DeviceIdentity] = [:]

    public init() {}

    public func identity(for dataSource: String) -> DeviceIdentity? {
        lock.withLock { identities[dataSource] }
    }

    public func save(_ identity: DeviceIdentity, for dataSource: String) {
        lock.withLock { identities[dataSource] = identity }
    }

    public func delete(for dataSource: String) {
        lock.withLock { _ = identities.removeValue(forKey: dataSource) }
    }

    public func dataSources() -> [String] {
        lock.withLock { identities.keys.sorted() }
    }
}

public enum IdentityStoreError: Error, Equatable, CustomStringConvertible {
    case keychain(OSStatus)
    case corrupted

    public var description: String {
        switch self {
        case .keychain(let status):
            let text = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
            return "Keychain error \(status): \(text)"
        case .corrupted:
            return "Stored device identity cannot be read"
        }
    }
}

/// Identity v Keychainu: jedna položka pro každý zdroj dat
/// (`kSecClassGenericPassword`, služba `app.shipard.client.device`, účet =
/// adresa API zdroje dat) nese `deviceId`, druh a data klíče a stav ze
/// synchronizace. Jen pro toto zařízení, bez synchronizace přes iCloud.
///
/// Potřebuje podepsanou aplikaci (Team): Keychain chráněný daty se váže na
/// identitu aplikace. V sestavení bez Teamu operace končí chybou
/// (docs/troubleshooting.md).
public struct KeychainIdentityStore: IdentityStore {
    public static let service = "app.shipard.client.device"

    private let service: String

    public init(service: String = KeychainIdentityStore.service) {
        self.service = service
    }

    private func query(account: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecUseDataProtectionKeychain: true,
        ]
        if let account {
            query[kSecAttrAccount] = account
        }
        return query
    }

    public func identity(for dataSource: String) throws -> DeviceIdentity? {
        var query = query(account: dataSource)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw IdentityStoreError.keychain(status) }
        guard let data = item as? Data, let identity = try? JSONDecoder().decode(DeviceIdentity.self, from: data) else {
            throw IdentityStoreError.corrupted
        }
        return identity
    }

    public func save(_ identity: DeviceIdentity, for dataSource: String) throws {
        let data = try JSONEncoder().encode(identity)

        let update = SecItemUpdate(query(account: dataSource) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw IdentityStoreError.keychain(update) }

        var attributes = query(account: dataSource)
        attributes[kSecValueData] = data
        attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let add = SecItemAdd(attributes as CFDictionary, nil)
        guard add == errSecSuccess else { throw IdentityStoreError.keychain(add) }
    }

    public func delete(for dataSource: String) throws {
        let status = SecItemDelete(query(account: dataSource) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw IdentityStoreError.keychain(status)
        }
    }

    public func dataSources() throws -> [String] {
        var query = query(account: nil)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitAll

        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw IdentityStoreError.keychain(status) }
        let accounts = (items as? [[CFString: Any]] ?? []).compactMap { $0[kSecAttrAccount] as? String }
        return accounts.sorted()
    }
}
