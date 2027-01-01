import SwiftUI

struct AddAccountSheet: View {
    @Bindable var viewModel: AccountViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var type = AccountType.checking
    @State private var currency = "USD"
    @State private var openingBalanceText = ""
    @State private var colorHex = "#4A90D9"
    @State private var icon = "banknote"
    @State private var errorMessage: String?

    /// Nil when the text isn't an amount; an empty field means zero.
    private var enteredBalance: Decimal? {
        openingBalanceText.isEmpty ? 0 : AmountInput.decimal(from: openingBalanceText)
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && enteredBalance != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account Details") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("account-name-field")
                    Picker("Type", selection: $type) {
                        ForEach(AccountType.allCases, id: \.self) { t in
                            Text(t.displayName).tag(t)
                        }
                    }
                    .accessibilityIdentifier("account-type-picker")
                    TextField("Currency (e.g. USD)", text: $currency)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                }
                Section(type.isLiability ? "Amount Owed" : "Opening Balance") {
                    TextField("0.00", text: $openingBalanceText)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("account-opening-balance-field")
                }
            }
            .navigationTitle("New Account")
            .navigationBarTitleDisplayMode(.inline)
            .errorAlert($errorMessage)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let enteredBalance else { return }
                        do {
                            try viewModel.addAccount(
                                name: name, type: type, currency: currency,
                                colorHex: colorHex, icon: icon,
                                openingBalance: type.openingBalance(entered: enteredBalance)
                            )
                            dismiss()
                        } catch {
                            errorMessage = "Couldn't save the account. Try again."
                        }
                    }
                    .disabled(!canAdd)
                    .accessibilityIdentifier("add-account-confirm")
                }
            }
        }
    }
}
