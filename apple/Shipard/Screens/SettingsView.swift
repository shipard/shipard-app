import ShipardKit
import SwiftUI

/// Nastavení (#177 U52). Vydané sestavení: O aplikaci. Vývojové navíc ruční
/// adresy vývojového serveru.
struct SettingsView: View {
    /// Načtení stránky znovu — na iPadu a iPhonu, kde není menu Zobrazení.
    var reload: (() -> Void)?
    var openAddress: (URL) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Section("O aplikaci") {
                LabeledContent("Verze", value: app.version.version)
                LabeledContent("Sestavení", value: app.version.build)
            }

            if let reload {
                Section {
                    Button("Načíst stránku znovu", systemImage: "arrow.clockwise", action: reload)
                }
            }

            #if DEBUG
            ManualAddressesSection(openAddress: openAddress)
            DeviceIdentitiesSection()
            #endif
        }
        .formStyle(.grouped)
    }
}

#if DEBUG
/// Ruční adresy vývojového serveru (#177 D37) — jen vývojové sestavení.
private struct ManualAddressesSection: View {
    let openAddress: (URL) -> Void

    @Environment(AppModel.self) private var app
    @State private var newAddress = ""
    @State private var failure: ManualAddress.Failure?

    var body: some View {
        Section {
            ForEach(app.manualAddresses, id: \.self) { address in
                HStack {
                    Text(verbatim: address.url.absoluteString)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Otevřít") { openAddress(address.url) }
                    Button("Odebrat", systemImage: "trash", role: .destructive) {
                        app.removeManualAddress(address)
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }

            HStack {
                TextField("Adresa", text: $newAddress, prompt: Text(verbatim: "http://10.0.0.5/test-test-test-test/app/"))
                    .autocorrectionDisabled()
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .onSubmit(add)
                Button("Přidat", action: add)
                    .disabled(newAddress.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let failure {
                Text(Self.message(for: failure))
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Vývojový server")
        } footer: {
            Text("Jen vývojové sestavení. Adresa https kdekoli, http jen na privátní adrese IPv4 a na localhostu. Připojuj se jen k volnému zdroji dat.")
        }
    }

    private func add() {
        switch app.addManualAddress(newAddress) {
        case .success:
            newAddress = ""
            failure = nil
        case .failure(let error):
            failure = error
        }
    }

    private static func message(for failure: ManualAddress.Failure) -> LocalizedStringKey {
        switch failure {
        case .invalidURL: "Tohle není adresa. Zadej ji i se schématem, například http://10.0.0.5/."
        case .unsupportedScheme: "Adresa musí začínat http:// nebo https://."
        case .credentialsNotAllowed: "Adresa nesmí obsahovat jméno ani heslo."
        case .insecureHost: "Přes http jde jen privátní adresa IPv4 nebo localhost; jinam použij https."
        }
    }
}

/// Přehled identit zařízení — pro každý zdroj dat adresa, `deviceId`, uložení
/// klíče a režim. Nikdy klíče.
private struct DeviceIdentitiesSection: View {
    @Environment(AppModel.self) private var app
    @State private var identities: [Row] = []

    private struct Row: Identifiable {
        let id: String
        let deviceId: String
        let keyStorage: String
        let mode: String
        let name: String?
    }

    var body: some View {
        Section {
            if identities.isEmpty {
                Text("Žádná identita. Vzniká při prvním načtení stránky zdroje dat.")
                    .foregroundStyle(.secondary)
            }
            ForEach(identities) { identity in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: identity.id)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(verbatim: identity.deviceId)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text(verbatim: [identity.mode, identity.keyStorage, identity.name].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            HStack {
                Text("Identity zařízení")
                Spacer()
                Button("Obnovit", systemImage: "arrow.clockwise") {
                    Task { await load() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
        .task { await load() }
    }

    private func load() async {
        identities = await app.devices.overview().map { entry in
            Row(
                id: entry.dataSource,
                deviceId: entry.state.deviceId,
                keyStorage: entry.state.hasKey ? entry.state.keyStorage.rawValue : "bez klíče",
                mode: entry.state.mode.rawValue,
                name: entry.name
            )
        }
    }
}
#endif
