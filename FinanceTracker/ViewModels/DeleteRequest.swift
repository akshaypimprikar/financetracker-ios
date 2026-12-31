import Foundation

/// A delete waiting for the user to confirm with `.deleteConfirmation`. The text is built
/// when the user taps Delete, so the alert never reads a model that is already gone.
struct DeleteRequest {
    let title: String
    let message: String
    let perform: () -> Void
}
