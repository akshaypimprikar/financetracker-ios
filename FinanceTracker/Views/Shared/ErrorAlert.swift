import SwiftUI

extension View {
    /// The one way the app shows a failed action. Tapping OK clears `message`.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { isPresented in
                    if !isPresented { message.wrappedValue = nil }
                }
            ),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK") { }
        } message: { text in
            Text(text)
        }
    }
}
