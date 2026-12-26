import SwiftData
import SwiftUI

/// The very first screens, also shown after all data is deleted: a welcome, the language, what is in each account,
/// how much to give away, and the student loan. Or a backup, which skips the rest. Nothing is saved before the last step, so closing the app halfway just starts it again.
struct WelcomeFlow: View {
    /// Called when the categories and accounts are in place, with a message to show if they came from a backup.
    var onDone: (String?) -> Void

    private enum Step: Int, CaseIterable { case welcome, language, amounts, giving, studentLoan }

    @Environment(\.modelContext) private var context
    @State private var step = Step.welcome
    @State private var movingForward = true
    /// What was typed for each account.
    @State private var amounts: [AccountType: String] = [:]
    @State private var hasStudentLoan: Bool?
    @State private var loanText = ""
    @State private var loanFocused = false
    @State private var giveText = TransactionEditor.percentString(Preferences.defaultGivePercent)
    @State private var giveFocused = false
    @State private var isImporting = false
    @State private var problem: String?

    var body: some View {
        ZStack {
            page
                .id(step)
                .transition(.asymmetric(
                    insertion: .move(edge: movingForward ? .trailing : .leading),
                    removal: .move(edge: movingForward ? .leading : .trailing)))
        }
        .background(Theme.background.ignoresSafeArea())
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json], onCompletion: restore)
        .alert("FourFold", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome: welcome
        case .language: language
        case .amounts: amountsPage
        case .giving: giving
        case .studentLoan: studentLoan
        }
    }

    private func go(_ change: Int) {
        guard let next = Step(rawValue: step.rawValue + change) else { return }
        movingForward = change > 0
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }

    private var progress: Double { Double(step.rawValue) / Double(Step.allCases.count - 1) }

    // MARK: Welcome

    private var welcome: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            circles
                .padding(.bottom, Spacing.l)
            Text(L("Take control of your money"))
                .font(AppFont.welcome)
                .accessibilityAddTraits(.isHeader)
            Text(L("Know where it goes."))
                .font(AppFont.title)
                .foregroundStyle(Theme.ink.opacity(0.65))
            Spacer()
            Spacer()
            BigButton(title: L("Get started"), tint: Theme.green) { go(1) }
                .padding(.horizontal, Spacing.xl - Spacing.screen)
            BigButton(title: L("I have a backup")) { isImporting = true }
                .padding(.horizontal, Spacing.xl - Spacing.screen)
                .padding(.bottom, Spacing.l)
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Four circles, like the categories in the app.
    private var circles: some View {
        Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
            GridRow {
                SymbolBadge(symbol: "house.fill", colorHex: "8A9EA8", size: 92)
                SymbolBadge(symbol: "cart.fill", colorHex: "9BAA92", size: 92)
            }
            GridRow {
                SymbolBadge(symbol: "heart.fill", colorHex: "CDB4B8", size: 92)
                SymbolBadge(symbol: "airplane", colorHex: "C9C08F", size: 92)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Language

    private var language: some View {
        StepScreen(title: L("Choose language"), progress: progress, bottomAction: StepAction { go(1) }, onBack: { go(-1) }) {
            VStack(spacing: Spacing.l) {
                ForEach(AppLanguage.allCases) { language in
                    BigButton(title: language.title, tint: language == .english ? Theme.beige : Theme.green,
                              height: Size.choiceButtonHeight, isSelected: LanguageSetting.shared.current == language) {
                        LanguageSetting.shared.choose(language)
                    }
                }
            }
            .padding(.horizontal, Spacing.xl)
        }
    }

    // MARK: Amounts

    private var amountsPage: some View {
        StepScreen(title: L("Your accounts"), progress: progress,
                   bottomAction: StepAction(isEnabled: amounts.values.allSatisfy(isAmount)) { go(1) },
                   onBack: { go(-1) }) {
            ScrollView {
                VStack(spacing: Spacing.s) {
                    ForEach(SeedData.defaultAccounts.filter { $0.type != .loan }, id: \.type) { account in
                        amountRow(account.type, name: SeedData.name(account.name))
                    }
                    hint(L("Enter what is in each account today. You can skip any of them, and change it all later."))
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.m)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func amountRow(_ type: AccountType, name: String) -> some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: type.symbol)
                .font(AppFont.icon(20, weight: .regular))
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(name)
                .font(AppFont.body)
                .lineLimit(1)
                .layoutPriority(1)
            CalculatorField(text: Binding(get: { amounts[type] ?? "" }, set: { amounts[type] = $0 }),
                            font: AppFont.uiFont(size: 20), alignment: .right, shrinksToFit: true)
                .accessibilityLabel(name)
            Text(Money.symbol(for: "NOK"))
                .font(AppFont.body)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Spacing.m)
        .frame(minHeight: 54)   // so that all of them fit above the calculator
        .background(.white, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    // MARK: Giving

    private var giving: some View {
        StepScreen(title: L("How much do you want to give away?"), progress: progress,
                   bottomAction: StepAction(isEnabled: givePercent != nil) { go(1) },
                   onBack: { go(-1) }) {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    HStack(spacing: Spacing.xs) {
                        ForEach([0.0, 5, 10, 20], id: \.self) { percent in
                            BigButton(title: "\(TransactionEditor.percentString(percent))%", isSelected: givePercent == percent) {
                                giveFocused = false
                                giveText = TransactionEditor.percentString(percent)
                            }
                        }
                    }
                    AmountField(text: $giveText, currencySymbol: "%", focused: $giveFocused)
                    hint(L("This share of each income is set aside in your gift bucket. The money stays in your account until you give it. You can change it for each income, and in the menu."))
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.top, Spacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// nil when what is typed isn't a share of an income. An empty field is nothing.
    private var givePercent: Double? {
        guard !giveText.isEmpty else { return 0 }
        guard let hundredths = Money.parse(giveText), (0...100_00).contains(hundredths) else { return nil }
        return Double(hundredths) / 100
    }

    // MARK: Student loan

    private var studentLoan: some View {
        StepScreen(title: L("Do you have a student loan?"), progress: progress,
                   bottomAction: StepAction(title: L("Start"), tint: Theme.green,
                                            isEnabled: hasStudentLoan != nil && (hasStudentLoan == false || isAmount(loanText)),
                                            action: finish),
                   onBack: { go(-1) }) {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    HStack(spacing: Spacing.s) {
                        BigButton(title: L("Yes"), isSelected: hasStudentLoan == true) { answer(true) }
                        BigButton(title: L("No"), isSelected: hasStudentLoan == false) { answer(false) }
                    }
                    if hasStudentLoan == true {
                        VStack(spacing: Spacing.m) {
                            Text(L("How much do you owe?"))
                                .font(AppFont.title)
                                .foregroundStyle(Theme.ink)
                            AmountField(text: $loanText, currencySymbol: Money.symbol(for: "NOK"), focused: $loanFocused)
                            hint(L("You can follow the loan on the Loans page. Leave it empty if you don't know the amount right now."))
                        }
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.top, Spacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func answer(_ yes: Bool) {
        loanFocused = false
        withAnimation(.easeInOut(duration: 0.2)) { hasStudentLoan = yes }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.ink.opacity(0.6))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Spacing.xs)
    }

    // MARK: Saving

    private func isAmount(_ text: String) -> Bool { text.isEmpty || Money.parse(text) != nil }

    private func finish() {
        var balances = amounts.compactMapValues(Money.parse)
        // Typed as what you owe, kept as less than nothing.
        if let owed = Money.parse(loanText) { balances[.loan] = -abs(owed) }
        SeedData.insertDefaults(into: context, balances: balances, hasStudentLoan: hasStudentLoan == true)
        do {
            try context.save()
        } catch {
            // Only new records, so nothing is left of them, and it can be tried again.
            context.rollback()
            problem = UnsavedChanges.reason(error)
            return
        }
        Preferences.setGivePercent(givePercent ?? Preferences.defaultGivePercent)
        onDone(nil)
    }

    /// Everything comes from the backup, so the other steps are skipped.
    private func restore(_ result: Result<URL, Error>) {
        let backup: BackupFile
        do {
            backup = try BackupService.read(result.get())
        } catch {
            problem = L("Could not open file: \(error.localizedDescription)")
            return
        }
        do {
            let summary = try BackupService.restore(backup, into: context, mode: .replace)
            try context.save()
            onDone(summary.description)
        } catch {
            context.rollback()
            problem = L("Import failed: \(error.localizedDescription)")
        }
    }
}

#Preview {
    WelcomeFlow { _ in }
        .modelContainer(Persistence.preview)
}
