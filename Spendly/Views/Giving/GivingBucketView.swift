import SwiftUI
import SwiftData

/// The giving bucket: how much is left to give, and every change to it, with the balance after each.
/// Read-only: the bucket only changes through transactions (incomes and expenses in a giving category),
/// so every gift is paid from a real account.
struct GivingBucketView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyTransaction.date) private var transactions: [MoneyTransaction]

    var body: some View {
        let movements = Giving.movements(transactions)
        let thisYear = Giving.summary(transactions, in: Stats.year(containing: .now))

        NavigationStack {
            List {
                Section {
                    HeadlineValue(label: "Left to give", value: Money.format(Giving.summary(transactions).left))
                    HStack(spacing: Spacing.m) {
                        StatBox(label: "In this year", value: Money.format(thisYear.setAside))
                        StatBox(label: "Given this year", value: Money.format(thisYear.given))
                    }
                } footer: {
                    Text("Each income puts its give-away share in the bucket; the whole income still goes into its account. An expense in the Giving category is taken from the bucket and from the account you pay with.")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: Spacing.xs, leading: 0, bottom: Spacing.xs, trailing: 0))

                Section("History") {
                    if movements.isEmpty {
                        Text("Nothing yet. Add an income or a gift to fill the bucket.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(movements) { movement in
                        MovementRow(movement: movement)
                    }
                }
            }
            .navigationTitle("Gift bucket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// "+ kr 100 · 10 % of Salary · Everyday account", with the bucket balance after it.
private struct MovementRow: View {
    let movement: Giving.Movement

    private var t: MoneyTransaction { movement.transaction }

    private var title: String {
        t.kind == .income
            ? "\(TransactionEditor.percentString(t.givePercent)) % of \(t.isSplit ? t.categoryTitle : (t.category?.name ?? t.displayTitle))"
            : t.displayTitle
    }

    private var detail: String {
        [t.date.formatted(date: .abbreviated, time: .omitted), t.account?.name]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(movement.amount, showSign: true))
                    .foregroundStyle(movement.amount > 0 ? Theme.incomeText : Theme.expenseText)
                Text("Left \(Money.format(movement.balanceAfter))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    GivingBucketView()
        .modelContainer(Persistence.preview)
}
