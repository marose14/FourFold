import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// The hamburger menu: export / import and data tools.
struct MenuView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query private var accounts: [Account]
    @Query private var categories: [MoneyCategory]
    @Query private var transactions: [MoneyTransaction]
    @Query private var budgets: [Budget]

    @State private var exportDocument: ExportDocument?
    @State private var exportType: UTType = .json
    @State private var exportName = ""
    @State private var isExporting = false

    @State private var isImporting = false
    @State private var pendingBackup: BackupFile?
    @State private var showImportChoice = false
    @State private var confirmDeleteAll = false
    @State private var message: String?
    /// Asks whether the app's own categories should be renamed too, after changing the language.
    @State private var askRename = false
    /// Whether the home pages count giving (see `Stats.totals`).
    @AppStorage(Preferences.homeIncludesGivingKey) private var includeGiving = true

    /// The usual share of a new income to give.
    @AppStorage(Preferences.defaultGivePercentKey) private var givePercent = Preferences.defaultGivePercent
    @State private var editingGivePercent = false
    @State private var givePercentText = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        InsightsView()
                    } label: {
                        Label("Insights", systemImage: "chart.bar.xaxis")
                    }
                } footer: {
                    Text("The big picture: every year's income and expenses, where the money went and your net worth over time.")
                }

                Section {
                    NavigationLink {
                        BillsView()
                    } label: {
                        Label("Recurring bills", systemImage: "calendar.badge.clock")
                    }
                } footer: {
                    Text("Rent, subscriptions, salary: things that come again and again. You get a warning on the home screen when one is due.")
                }

                Section {
                    NavigationLink {
                        WorkTimeView()
                    } label: {
                        Label("Work time tracking", systemImage: "clock")
                    }
                } footer: {
                    Text("Works out what you earn for each shift. Nothing is added to your accounts until you add a month's pay as an income.")
                }

                Section {
                    Toggle(isOn: $includeGiving) {
                        Label("Include giving", systemImage: "heart")
                    }
                    .tint(Theme.slate)
                } footer: {
                    Text("For the home screen's graphs, the This month gauge and the pie. Off: incomes count without the share set aside for giving, and gifts don't count as expenses.")
                }

                Section {
                    Button {
                        givePercentText = TransactionEditor.percentString(givePercent)
                        editingGivePercent = true
                    } label: {
                        LabeledContent {
                            Text(verbatim: "\(TransactionEditor.percentString(givePercent))%")
                        } label: {
                            Label("Give away", systemImage: "gift")
                        }
                    }
                } footer: {
                    Text("The share of each new income to set aside for giving. You can still change it for each income.")
                }

                Section {
                    Picker(selection: language) {
                        ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                }

                Section {
                    Button {
                        exportBackup()
                    } label: {
                        Label("Export full backup (JSON)", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        exportCSV()
                    } label: {
                        Label("Export transactions (CSV)", systemImage: "tablecells")
                    }
                    Button {
                        isImporting = true
                    } label: {
                        Label("Import backup…", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("A backup contains everything: accounts, categories, budgets, recurring bills, transactions, receipts and work shifts. Save it to Files, iCloud Drive or send it to your Mac. The CSV opens in Numbers, Excel or Google Sheets.")
                }

                Section {
                    Button {
                        guard SeedData.insertSampleData(into: context) else { return }
                        message = L("Added 12 months of sample data. Delete all data when you're ready to start for real.")
                    } label: {
                        Label("Add sample data", systemImage: "wand.and.stars")
                    }
                } header: {
                    Text("Try it out")
                }

                Section {
                    Button(role: .destructive) {
                        confirmDeleteAll = true
                    } label: {
                        Label("Delete all data", systemImage: "trash")
                    }
                } footer: {
                    Text("\(transactions.count) transactions · \(accounts.count) accounts · \(categories.count) categories · \(budgets.count) budgets")
                }
            }
            .navigationTitle("Menu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(isPresented: $isExporting,
                          document: exportDocument,
                          contentType: exportType,
                          defaultFilename: exportName) { result in
                switch result {
                case .success: message = L("Export saved.")
                case .failure(let error): message = L("Export failed: \(error.localizedDescription)")
                }
            }
            .confirmationDialog(L("Import backup"), isPresented: $showImportChoice, titleVisibility: .visible) {
                Button(L("Merge with my current data")) { restore(mode: .merge) }
                Button(L("Replace all my data"), role: .destructive) { restore(mode: .replace) }
                Button(L("Cancel"), role: .cancel) { pendingBackup = nil }
            } message: {
                if let backup = pendingBackup {
                    Text(L("This backup has \(backup.transactions.count) transactions and \(backup.accounts.count) accounts. Use “Replace” when moving to a new phone; “Merge” updates matching records and adds new ones."))
                }
            }
            .confirmationDialog(L("Delete all data?"), isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button(L("Delete everything"), role: .destructive) { deleteAll() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("This cannot be undone. Export a backup first if you want to keep anything. Then you start again from the welcome screen."))
            }
            .alert(L("Give away"), isPresented: $editingGivePercent) {
                TextField(L("Percent"), text: $givePercentText)
                    .keyboardType(.decimalPad)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Save")) {
                    if let value = Double(givePercentText.replacingOccurrences(of: ",", with: ".")) {
                        Preferences.setGivePercent(value)
                    }
                }
            } message: {
                Text(L("How many percent of each new income to set aside for giving. Incomes you have already saved are not changed."))
            }
            .alert(L("Rename categories too?"), isPresented: $askRename) {
                Button(L("Rename")) { SeedData.renameDefaults(in: context) }
                Button(L("Keep the names"), role: .cancel) {}
            } message: {
                Text(L("Some categories or accounts have a standard name from FourFold. They can get their name in the new language. Names you have made up yourself are not changed."))
            }
            .alert("FourFold", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
        // Kept on a different view than .fileExporter: two file panels on one view can conflict.
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
    }

    private var language: Binding<AppLanguage> {
        Binding(get: { LanguageSetting.shared.current }, set: { chosen in
            guard chosen != LanguageSetting.shared.current else { return }
            LanguageSetting.shared.choose(chosen)
            askRename = SeedData.defaultsToRename(in: context) > 0
        })
    }

    private var dateStamp: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: .now)
    }

    private func exportBackup() {
        do {
            let data = try BackupService.encode(try BackupService.makeBackup(from: context))
            exportDocument = ExportDocument(data: data)
            exportType = .json
            exportName = "FourFold-backup-\(dateStamp).json"
            isExporting = true
        } catch {
            message = L("Could not create backup: \(error.localizedDescription)")
        }
    }

    private func exportCSV() {
        do {
            exportDocument = ExportDocument(data: try BackupService.transactionsCSV(from: context))
            exportType = .commaSeparatedText
            exportName = "FourFold-transactions-\(dateStamp).csv"
            isExporting = true
        } catch {
            message = L("Could not create CSV: \(error.localizedDescription)")
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            message = L("Could not open file: \(error.localizedDescription)")
        case .success(let url):
            do {
                pendingBackup = try BackupService.read(url)
                showImportChoice = true
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func restore(mode: BackupService.ImportMode) {
        guard let backup = pendingBackup else { return }
        pendingBackup = nil
        do {
            let summary = try BackupService.restore(backup, into: context, mode: mode)
            if context.saveOrWarn() { message = summary.description }
        } catch {
            message = L("Import failed: \(error.localizedDescription)")
        }
    }

    private func deleteAll() {
        do {
            try SeedData.deleteEverything(in: context)
            guard context.saveOrWarn() else { return }
            UserDefaults.standard.removeObject(forKey: Preferences.itemCategoriesKey)
            UserDefaults.standard.removeObject(forKey: Preferences.giftCategoriesKey)
            UserDefaults.standard.removeObject(forKey: Preferences.travelCategoriesKey)
            UserDefaults.standard.removeObject(forKey: Preferences.nonGivingIncomeKey)
            UserDefaults.standard.removeObject(forKey: Preferences.defaultGivePercentKey)
            UserDefaults.standard.removeObject(forKey: Preferences.lastTransactionDateKey)
            // Closes the menu and starts over with the welcome.
            dismiss()
            UserDefaults.standard.set(false, forKey: Preferences.hasStartedKey)
        } catch {
            message = L("Could not delete: \(error.localizedDescription)")
        }
    }
}
