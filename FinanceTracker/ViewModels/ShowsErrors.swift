import Foundation

/// How a screen's view model reports a failed action: the screen shows `errorMessage`
/// with `.errorAlert`, which clears it when the user taps OK.
protocol ShowsErrors: AnyObject {
    var errorMessage: String? { get set }
}

extension ShowsErrors {
    /// Runs `work`. If it throws, shows `message` instead of dropping the error.
    func attempt(_ message: String, _ work: () throws -> Void) {
        do {
            try work()
        } catch {
            errorMessage = message
        }
    }
}

/// A delete waiting for the user to confirm with `.deleteConfirmation`. The text is built
/// when the user taps Delete, so the alert never reads a model that is already gone.
struct DeleteRequest {
    let title: String
    let message: String
    let perform: () -> Void
}
