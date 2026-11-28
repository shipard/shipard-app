import Foundation
import os

/// Co o zařízení v jednom zdroji dat říká `info` (kontrakt §3.1).
public struct DeviceState: Equatable, Sendable {
    public let deviceId: String
    public let keyStorage: KeyStorage
    public let mode: DeviceMode
    /// Má zařízení v tomto zdroji dat klíč (už podepisovalo)?
    public let hasKey: Bool
}

/// Výsledek `device.register` (kontrakt §3.2).
public struct DeviceRegistration: Equatable, Sendable {
    public let deviceId: String
    public let publicKey: String
    public let signature: String
}

/// Identita zařízení a podepsaná volání pro každý zdroj dat zvlášť (#177 D39,
/// U46). Chyby vrací jako chyby mostu — mapuje je stejně jako simulace
/// (`shipard:frontend/src/native/mock/install.js`).
public actor DeviceService {
    /// Kde vznikne nový klíč; hlásí se v `info.keyStorage` i mimo zdroj dat.
    public nonisolated let preferredKeyStorage: KeyStorage

    private let store: any IdentityStore
    private let keys: any DeviceKeyFactory
    private let client: DeviceClient
    private let logger = Logger(subsystem: "app.shipard.client", category: "device")

    /// `deviceId` pro tento běh, když ho úložiště nepřijme (sestavení bez
    /// Teamu nemá Keychain) — `info` tak funguje dál, registrace ne.
    private var unsavedIdentities: [String: DeviceIdentity] = [:]
    private var runningSyncs: [String: Task<Void, any Error>] = [:]
    private var autoSynced: Set<String> = []
    private var catalogs: [String: JSONValue] = [:]

    public init(store: any IdentityStore, keys: any DeviceKeyFactory, client: DeviceClient) {
        self.store = store
        self.keys = keys
        self.client = client
        self.preferredKeyStorage = keys.preferredStorage
    }

    // MARK: - Identita

    /// Stav pro `info`. Při první práci se zdrojem dat tu vzniká `deviceId`.
    public func state(for dataSource: String) -> DeviceState {
        let identity = identity(for: dataSource)
        return DeviceState(
            deviceId: identity.deviceId,
            keyStorage: identity.key?.storage ?? keys.preferredStorage,
            mode: identity.mode,
            hasKey: identity.key != nil
        )
    }

    private func identity(for dataSource: String) -> DeviceIdentity {
        do {
            if let stored = try store.identity(for: dataSource) {
                return stored
            }
            let identity = unsavedIdentities[dataSource] ?? .new()
            try store.save(identity, for: dataSource)
            unsavedIdentities[dataSource] = nil
            return identity
        } catch {
            logger.error("Identity store failed: \(String(describing: error), privacy: .public)")
            if let identity = unsavedIdentities[dataSource] {
                return identity
            }
            let identity = DeviceIdentity.new()
            unsavedIdentities[dataSource] = identity
            return identity
        }
    }

    /// Uloží identitu; bez úložiště nejde podepisovat trvale → `INTERNAL_ERROR`.
    private func save(_ identity: DeviceIdentity, for dataSource: String) throws {
        do {
            try store.save(identity, for: dataSource)
            unsavedIdentities[dataSource] = nil
        } catch {
            throw BridgeError(
                .internalError,
                "Device identity cannot be stored (\(error)). The app must be signed with a development team to use the Keychain."
            )
        }
    }

    /// Zdroje dat s identitou a jejich stav — přehled v Nastavení vývojového
    /// sestavení. Nikdy klíče.
    public func overview() -> [(dataSource: String, state: DeviceState, name: String?)] {
        let dataSources = (try? store.dataSources()) ?? []
        return dataSources.compactMap { dataSource in
            guard let identity = try? store.identity(for: dataSource) else { return nil }
            let state = DeviceState(
                deviceId: identity.deviceId,
                keyStorage: identity.key?.storage ?? keys.preferredStorage,
                mode: identity.mode,
                hasKey: identity.key != nil
            )
            return (dataSource, state, identity.name)
        }
    }

    /// Katalog profilů tiskáren z poslední synchronizace (pro 5b).
    public func printerProfiles(for dataSource: String) -> JSONValue? {
        catalogs[dataSource]
    }

    // MARK: - device.register (§3.2)

    /// Podepíše výzvu serveru. Klíč vzniká tady, při první registraci ve
    /// zdroji dat. Server se nevolá a stav se nemění — ten přinese `sync`.
    public func register(challenge: String, dataSource: String) throws -> DeviceRegistration {
        var identity = identity(for: dataSource)

        let key: any DeviceSigningKey
        do {
            if let stored = identity.key {
                key = try keys.restore(stored)
            } else {
                key = try keys.generate()
            }
        } catch {
            throw BridgeError(.internalError, "Device key is not available: \(error.localizedDescription)")
        }

        if identity.key == nil {
            identity.key = key.stored
            // Podpis klíčem, který by aplikace neudržela, by registroval zařízení,
            // které se už nikdy neověří — proto nejdřív uložit.
            try save(identity, for: dataSource)
        }

        do {
            return DeviceRegistration(
                deviceId: identity.deviceId,
                publicKey: DeviceSigner.publicKey(of: key),
                signature: try DeviceSigner.sign(
                    purpose: .register,
                    deviceId: identity.deviceId,
                    challenge: challenge,
                    with: key
                )
            )
        } catch {
            throw BridgeError(.internalError, "Signing failed: \(error.localizedDescription)")
        }
    }

    // MARK: - device.sync (§3.3)

    /// Synchronizace se serverem. Souběžná volání pro tentýž zdroj dat se
    /// nespouštějí dvakrát — další počkají na výsledek prvního.
    public func sync(dataSource: String) async throws {
        if let running = runningSyncs[dataSource] {
            return try await running.value
        }
        let task = Task { try await self.performSync(dataSource: dataSource) }
        runningSyncs[dataSource] = task
        defer { runningSyncs[dataSource] = nil }
        try await task.value
    }

    /// Aplikace synchronizuje sama jednou po startu: při prvním načtení
    /// stránky zdroje dat, pro který má uložený klíč. Chyba se jen zaznamená.
    public func autoSyncIfNeeded(dataSource: String) async {
        guard autoSynced.insert(dataSource).inserted else { return }
        guard let identity = try? store.identity(for: dataSource), identity.key != nil else { return }
        do {
            try await sync(dataSource: dataSource)
        } catch {
            logger.notice("Automatic sync failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func performSync(dataSource: String) async throws {
        // Bez klíče zařízení v tomto zdroji dat ještě nepodepisovalo — server
        // ho nezná a není se na co ptát.
        guard let identity = try? store.identity(for: dataSource), let stored = identity.key else {
            throw BridgeError(.notRegistered, "The device is not registered in this data source")
        }
        let key: any DeviceSigningKey
        do {
            key = try keys.restore(stored)
        } catch {
            throw BridgeError(.internalError, "Device key is not available: \(error.localizedDescription)")
        }

        // 1. stav registrace
        let state = try await call("GET", "/_devices/self", .selfState, nil, dataSource, identity.deviceId, key)
        var updated = identity
        if let mode = state["mode"]?.stringValue.flatMap(DeviceMode.init(rawValue:)), mode != .unregistered {
            updated.mode = mode
        }
        if let name = state["name"]?.stringValue {
            updated.name = name
        }
        if updated != identity {
            try save(updated, for: dataSource)
        }

        // 2. periferie — v 5a aplikace žádné nemá; seznam je vždy úplný.
        _ = try await call(
            "PUT", "/_devices/self/peripherals", .peripherals, ["peripherals": []], dataSource, identity.deviceId, key
        )

        // 3. katalog profilů tiskáren — pro 5b; jeho selhání synchronizaci neshodí.
        do {
            let catalog = try await call(
                "GET", "/_devices/printer-profiles", .printerProfiles, nil, dataSource, identity.deviceId, key
            )
            if let profiles = catalog["profiles"], profiles.arrayValue != nil {
                catalogs[dataSource] = profiles
            }
        } catch {
            logger.notice("Printer profile catalog was not loaded: \(String(describing: error), privacy: .public)")
        }
    }

    /// Podepsané volání s chybami převedenými na chyby mostu.
    private func call(
        _ method: String,
        _ path: String,
        _ purpose: DevicePurpose,
        _ body: JSONValue?,
        _ dataSource: String,
        _ deviceId: String,
        _ key: any DeviceSigningKey
    ) async throws -> JSONValue {
        do {
            return try await client.signedCall(
                method, path, purpose: purpose, body: body, dataSource: dataSource, deviceId: deviceId, key: key
            )
        } catch let error as DeviceClientError {
            throw bridgeError(for: error, dataSource: dataSource)
        }
    }

    private func bridgeError(for error: DeviceClientError, dataSource: String) -> BridgeError {
        switch error {
        case .network(let message):
            return BridgeError(.networkError, "Server is not reachable: \(message)")

        case .server(_, "DEVICE_UNKNOWN"):
            // Server zařízení nezná: identita i klíč zůstávají (registrovat jde
            // znovu), ale režim z dřívější synchronizace už neplatí.
            if var identity = try? store.identity(for: dataSource), identity.mode != .unregistered {
                identity.mode = .unregistered
                identity.name = nil
                try? store.save(identity, for: dataSource)
            }
            return BridgeError(.notRegistered, "The device is not registered in this data source")

        case .server(_, "DEVICE_REVOKED"):
            // Zneplatnění je konečné: pryč jde identita jen tohoto zdroje dat (D33).
            try? store.delete(for: dataSource)
            unsavedIdentities[dataSource] = nil
            catalogs[dataSource] = nil
            return BridgeError(.deviceRevoked, "The server revoked the device")

        case .server(let status, let code):
            return BridgeError(
                .serverError,
                "Server responded with \(status)\(code.map { " \($0)" } ?? "")",
                details: ["status": .number(Double(status)), "code": code.map(JSONValue.string) ?? .null]
            )
        }
    }
}
