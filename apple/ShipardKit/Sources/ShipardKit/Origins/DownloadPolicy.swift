import Foundation

/// Kdy se odpověď serveru stahuje místo zobrazení (#177 D38).
public enum DownloadPolicy {
    /// Odpověď s `Content-Disposition: attachment`, nebo s typem, který
    /// WebView zobrazit neumí.
    public static func shouldDownload(contentDisposition: String?, canShowMIMEType: Bool) -> Bool {
        if let contentDisposition, isAttachment(contentDisposition) {
            return true
        }
        return !canShowMIMEType
    }

    static func isAttachment(_ contentDisposition: String) -> Bool {
        let type = contentDisposition.split(separator: ";", maxSplits: 1).first ?? ""
        return type.trimmingCharacters(in: .whitespaces).lowercased() == "attachment"
    }

    /// Název souboru bez cesty; prázdný nebo nebezpečný název nahradí `download`.
    public static func safeFilename(_ suggested: String) -> String {
        let name = (suggested as NSString).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "." || name == ".." || name == "/" {
            return "download"
        }
        return name
    }
}
