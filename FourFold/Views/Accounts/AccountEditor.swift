import SwiftUI
import SwiftData

struct AccountEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAccounts: [Account]

    private let existing: Account?

    @State private var name: String
    @State private var type: AccountType
    @State private var institution: String
    @State private var currencyCode: String
    @State private var openingBalanceText: String
    @State private var openingDate: Date
    @State private var creditLimitText: String
    @State private var interestText: String
    @State private var colorHex: String
    @State private var includeInTotals: Bool
    @State private var isArchived: Bool
    @State private var isOwedToMe: Bool
    @State private var notes: String

    init(existing: Account? = nil) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _type = State(initialValue: existing?.type ?? .checking)
        _institution = State(initialValue: existing?.institution ?? "")
        _currencyCode = State(initialValue: existing?.currencyCode ?? "NOK")
        _openingBalanceText = State(initialValue: existing.map { Money.editableString($0.openingBalanceMinor) } ?? "")
        _openingDate = State(initialValue: existing?.openingDate ?? .now)
        _creditLimitText = State(initialValue: existing?.creditLimitMinor.map { Money.editableString($0) } ?? "")
        _interestText = State(initialValue: existing?.interestRate.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? "")
        _colorHex = State(initialValue: existing?.colorHex ?? Theme.palette[10])
        _includeInTotals = State(initialValue: existing?.includeInTotals ?? true)
        _isArchived = State(initialValue: existing?.isArchived ?? false)
        _isOwedToMe = State(initialValue: existing?.isOwedToMe ?? false)
        _notes = State(initialValue: existing?.notes ?? "")
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && (openingBalanceText.isEmpty || Money.parse(openingBalanceText) != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. DNB Brukskonto)", text: $name)
                    Picker("Type", selection: $type) {
                        ForEach(AccountType.allCases) { t in
                            Label(t.title, systemImage: t.symbol).tag(t)
                        }
                    }
                    TextField("Bank / lender (optional)", text: $institution)
                }

                Section {
                    CalculatorField(placeholder: L("Balance"), text: $openingBalanceText,
                                    currencySymbol: Money.symbol(for: currencyCode))
                    DatePicker("On date", selection: $openingDate, displayedComponents: .date)
                    TextField("Currency", text: $currencyCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    Text("Starting balance")
                } footer: {
                    Text(type.isLiability
                         ? "Enter what you owe as a negative number, e.g. -250000. Paying it down is a transfer into this account."
                         : "The balance on the date you start tracking. Everything after that is added as transactions.")
                }

                if !type.isLiability {
                    Section {
                        Toggle("For money others owe me", isOn: $isOwedToMe)
                    } footer: {
                        Text("When you add an expense, the part you get back can be put here, so it isn't counted as your own spending. The balance is what others owe you.")
                    }
                }

                if type == .creditCard {
                    Section("Credit card") {
                        CalculatorField(placeholder: L("Credit limit"), text: $creditLimitText,
                                        currencySymbol: Money.symbol(for: currencyCode))
                    }
                }

                if type == .loan || type == .savings || type == .creditCard {
                    Section("Interest") {
                        TextField("Annual interest rate (%)", text: $interestText)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("Colour") {
                    ColorSwatchPicker(selection: $colorHex)
                }

                Section {
                    Toggle("Include in net worth", isOn: $includeInTotals)
                    Toggle("Archived", isOn: $isArchived)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                } footer: {
                    Text("Archived accounts are hidden but their history is kept. To delete an account, press and hold it on the Accounts page.")
                }
            }
            .navigationTitle(existing == nil ? "New account" : "Edit account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                }
            }
        }
    }

    private func save() {
        let account: Account
        if let existing {
            account = existing
        } else {
            account = Account(name: "", type: type, sortOrder: (allAccounts.map(\.sortOrder).max() ?? -1) + 1)
            context.insert(account)
        }
        account.name = name.trimmingCharacters(in: .whitespaces)
        account.type = type
        account.institution = institution.trimmingCharacters(in: .whitespaces)
        account.currencyCode = Money.code(for: currencyCode)
        account.openingBalanceMinor = Money.parse(openingBalanceText) ?? 0
        account.openingDate = openingDate
        account.creditLimitMinor = type == .creditCard ? Money.parse(creditLimitText) : nil
        account.interestRate = Double(interestText.replacingOccurrences(of: ",", with: "."))
        account.colorHex = colorHex
        account.includeInTotals = includeInTotals
        account.isArchived = isArchived
        account.isOwedToMe = isOwedToMe && !type.isLiability
        account.notes = notes
        context.saveOrWarn()
        dismiss()
    }
}

#Preview {
    AccountEditor()
        .modelContainer(Persistence.preview)
}
