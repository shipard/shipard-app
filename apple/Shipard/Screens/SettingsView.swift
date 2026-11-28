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
#endif
