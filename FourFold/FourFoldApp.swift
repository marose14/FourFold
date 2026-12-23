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
    @AppStorage("hasSeededDefaults") private var hasSeededDefaults = false
    @State private var tab: AppTab = .home

    var body: some View {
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
        .environment(\.locale, LanguageSetting.shared.locale)   // the language chosen in the menu
        .tint(Theme.slate)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.light)   // the design is light-only for now
        .task {
            if !hasSeededDefaults {
                SeedData.insertDefaults(into: context)
                hasSeededDefaults = true
            }
            showSharedReceipt()
        }
        // The share extension opens the app when a receipt is waiting. If that failed, opening it yourself works too.
        .onOpenURL { _ in showSharedReceipt() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { showSharedReceipt() }
        }
    }
}

extension RootView {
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
