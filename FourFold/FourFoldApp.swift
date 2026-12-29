import SwiftUI
import SwiftData

@main
struct FourFoldApp: App {
    let container = Persistence.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    /// False until the welcome is done.
    @AppStorage(Preferences.hasStartedKey) private var hasSeededDefaults = false
    @State private var tab: AppTab = .home
    /// What was imported, when the welcome ended with a backup.
    @State private var imported: String?

    var body: some View {
        Group {
            if hasSeededDefaults {
                tabs
            } else {
                // The first time, and after all data is deleted.
                WelcomeFlow { message in
                    tab = .home
                    withAnimation { hasSeededDefaults = true }
                    imported = message
                    if message == nil { showSharedReceipt() }
                }
            }
        }
        .alert("FourFold", isPresented: Binding(get: { imported != nil }, set: { if !$0 { imported = nil } })) {
            Button("OK", role: .cancel) { showSharedReceipt() }
        } message: {
            Text(imported ?? "")
        }
        .environment(\.locale, LanguageSetting.shared.locale)   // the language chosen in the menu
        .tint(Theme.slate)
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.light)   // the design is light-only for now
        .task {
            context.clearLeftovers()
            addOwedAccount()
            showSharedReceipt()
        }
        .onChange(of: hasSeededDefaults) { addOwedAccount() }
        // The share extension opens the app when a receipt is waiting. If that failed, opening it yourself works too.
        .onOpenURL { _ in showSharedReceipt() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                UnsavedChanges.retry(in: context)
                showSharedReceipt()
            case .background: UnsavedChanges.retryQuietly(in: context)
            default: break
            }
        }
    }
}

extension RootView {
    private var tabs: some View {
        // Apple's own tab bar: on iOS 26 and later it floats over the page as Liquid Glass.
        TabView(selection: $tab) {
            ForEach(AppTab.allCases) { item in
                page(for: item)
                    // Each tab draws the app's soft background itself (the tab view would be white).
                    .background(Theme.background.ignoresSafeArea())
                    .tabItem { Label(item.shortTitle, systemImage: item.symbol) }
                    .tag(item)
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// For those who had the app before this account was one of the first ones, or started from a backup without it.
    private func addOwedAccount() {
        guard hasSeededDefaults else { return }
        if SeedData.addOwedAccountOnce(in: context) { context.saveOrWarn() }
    }

    private func showSharedReceipt() {
        // The very first time, the categories have to be there to sort the receipt into.
        guard hasSeededDefaults else { return }
        SharedReceiptScreen.showNext(in: context.container)
    }

    @ViewBuilder
    private func page(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .accounts: AccountsView()
        case .mortgages: MortgagesView()
        case .budgets: BudgetsView()
        case .transactions: TransactionsView()
        }
    }
}

#Preview {
    RootView()
        .modelContainer(Persistence.preview)
}
