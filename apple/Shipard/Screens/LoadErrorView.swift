import SwiftUI

/// Stránka se nenačetla (server nedostupný, bez sítě). Aplikace funguje jen
/// online — nabízí se jen nový pokus.
struct LoadErrorView: View {
    let failure: LoadFailure
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Stránku se nepodařilo načíst", systemImage: "wifi.exclamationmark")
        } description: {
            VStack(spacing: 6) {
                Text(verbatim: failure.message)
                if let host = failure.url?.host() {
                    Text(verbatim: host)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
            }
        } actions: {
            Button("Zkusit znovu", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
