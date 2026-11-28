import Foundation

/// Co s navigací hlavního rámce (#177 D38).
public enum NavigationDecision: Equatable, Sendable {
    /// Zobrazit ve WebView.
    case allow
    /// Adresa mimo povolené originy — otevře ji systémový prohlížeč.
    case openInBrowser(URL)
    /// `mailto:` a `tel:` — předat systému.
    case openBySystem(URL)
    /// Zahodit.
    case cancel
}

/// Co s požadavkem na nové okno (`window.open`, `target=_blank`).
public enum NewWindowDecision: Equatable, Sendable {
    /// Nové okno nebo list aplikace — s mostem.
    case open
    case openInBrowser(URL)
    case cancel
}

public enum NavigationPolicy {
    /// Navigace: hlavní rámec jen na povolené originy, podrámce bez omezení
    /// (most v nich není).
    public static func decide(url: URL?, isMainFrame: Bool, policy: OriginPolicy) -> NavigationDecision {
        guard isMainFrame else { return .allow }
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }

        switch scheme {
        case "http", "https":
            return policy.isAllowed(url) ? .allow : .openInBrowser(url)
        case "about":
            // `about:blank` nového okna — obsah a origin dodá stránka, která ho otevřela.
            return .allow
        case "blob":
            return isAllowedBlob(url, policy: policy) ? .allow : .cancel
        case "mailto", "tel":
            return .openBySystem(url)
        default:
            return .cancel
        }
    }

    /// Nové okno: povolený origin dostane okno aplikace, jiná webová adresa
    /// systémový prohlížeč.
    public static func decideNewWindow(url: URL?, policy: OriginPolicy) -> NewWindowDecision {
        // `window.open()` bez adresy: stránka okno naplní sama; další navigaci
        // v něm hlídá `decide`.
        guard let url, !url.absoluteString.isEmpty, let scheme = url.scheme?.lowercased() else { return .open }

        switch scheme {
        case "http", "https":
            return policy.isAllowed(url) ? .open : .openInBrowser(url)
        case "about":
            return .open
        case "blob":
            return isAllowedBlob(url, policy: policy) ? .open : .cancel
        default:
            return .cancel
        }
    }

    /// `blob:https://firma.example.com/<uuid>` — origin nese vnitřní adresa.
    private static func isAllowedBlob(_ url: URL, policy: OriginPolicy) -> Bool {
        let text = url.absoluteString
        guard text.lowercased().hasPrefix("blob:"), let inner = URL(string: String(text.dropFirst(5))) else {
            return false
        }
        return policy.isAllowed(inner)
    }
}
