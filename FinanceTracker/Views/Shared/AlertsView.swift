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

extension View {
    /// The one delete confirmation: shows `request` and runs it only when the user taps Delete.
    func deleteConfirmation(_ request: Binding<DeleteRequest?>) -> some View {
        alert(
            request.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { request.wrappedValue != nil },
                set: { isPresented in
                    if !isPresented { request.wrappedValue = nil }
                }
            ),
            presenting: request.wrappedValue
        ) { pending in
            Button("Delete", role: .destructive) { pending.perform() }
                .accessibilityIdentifier("confirm-delete-button")
            Button("Cancel", role: .cancel) { }
        } message: { pending in
            Text(pending.message)
        }
    }
}

/// A list section whose rows delete with a swipe; `onDelete` asks for confirmation first.
/// Draws nothing when `items` is empty.
struct DeletableSection<Item, ID: Hashable, Row: View>: View {
    let title: String?
    let items: [Item]
    let id: KeyPath<Item, ID>
    let onDelete: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        if !items.isEmpty {
            Section {
                ForEach(items, id: id) { item in
                    row(item)
                        .swipeActions {
                            // No destructive role: that would remove the row before the user confirms.
                            Button("Delete", systemImage: "trash") { onDelete(item) }
                                .tint(Theme.Colors.destructive)
                        }
                }
            } header: {
                if let title { Text(title) }
            }
        }
    }
}

extension DeletableSection where Item: Identifiable, ID == Item.ID {
    init(_ title: String?, items: [Item], onDelete: @escaping (Item) -> Void,
         @ViewBuilder row: @escaping (Item) -> Row) {
        self.init(title: title, items: items, id: \.id, onDelete: onDelete, row: row)
    }
}
