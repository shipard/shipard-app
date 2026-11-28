import Foundation

/// Dialog JavaScriptu (`alert`, `confirm`, `prompt`) nebo hlášení aplikace.
/// WebKit vyžaduje odpověď právě jednou — `resolve` je proto idempotentní
/// a zavření dialogu bez volby odpoví zrušením.
@MainActor
final class WebDialog: Identifiable {
    enum Kind {
        case alert
        case confirm
        case prompt(defaultText: String)
    }

    enum Answer {
        case confirmed(text: String?)
        case cancelled
    }

    let id = UUID()
    let kind: Kind
    let message: String
    private var onAnswer: ((Answer) -> Void)?

    init(kind: Kind, message: String, onAnswer: @escaping (Answer) -> Void = { _ in }) {
        self.kind = kind
        self.message = message
        self.onAnswer = onAnswer
    }

    func resolve(_ answer: Answer) {
        let handler = onAnswer
        onAnswer = nil
        handler?(answer)
    }

    func cancel() {
        resolve(.cancelled)
    }
}
