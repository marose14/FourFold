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
                    let left = Giving.summary(transactions).left
                    VStack(spacing: Spacing.m) {
                        GiftBucket(fill: GiftBucketLevel.fill(left: left, givenThisYear: thisYear.given), height: 170)
                            .padding(.top, Spacing.l)
                        VStack(spacing: 2) {
                            Text(Money.format(left))
                                .font(AppFont.display)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("left to give")
                                .font(AppFont.body)
                                .foregroundStyle(Theme.ink.opacity(0.6))
                        }
                        HStack(spacing: Spacing.m) {
                            StatBox(label: L("In this year"), value: Money.format(thisYear.setAside), tint: Color(hex: "F3E2E6"))
                            StatBox(label: L("Given this year"), value: Money.format(thisYear.given), tint: Color(hex: "E9AFBA").opacity(0.55))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Theme.ink)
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
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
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
            ? L("\(TransactionEditor.percentString(t.givePercent)) % of \(t.isSplit ? t.categoryTitle : (t.category?.name ?? t.displayTitle))")
            : t.displayTitle
    }

    private var detail: String {
        [t.date.text(.dateTime.day().month(.abbreviated).year()), t.account?.name]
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
