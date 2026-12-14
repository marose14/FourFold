import SwiftUI
import SwiftData

@main
struct SpendlyApp: App {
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
    @AppStorage("hasSeededDefaults") private var hasSeededDefaults = false
    @State private var tab: AppTab = .home

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .home: HomeView()
                case .accounts: AccountsView()
                case .budgets: BudgetsView()
                case .transactions: TransactionsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            CustomTabBar(selection: $tab)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.light)   // the design is light-only for now
        .task {
            if !hasSeededDefaults {
                SeedData.insertDefaults(into: context)
                hasSeededDefaults = true
            }
        }
    }
}

#Preview {
    RootView()
        .modelContainer(Persistence.preview)
}
