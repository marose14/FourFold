# FourFold

A personal money tracker for iPhone, built with SwiftUI, SwiftData and Swift Charts.
Requires iOS 17 or later and Xcode 16 or later.

## Run it on your iPhone

1. **Open the project.** Double-click `FourFold.xcodeproj`.
2. **Sign in to Xcode with your Apple ID** (a free one works): *Xcode → Settings → Accounts → +*.
3. **Set up signing.** Click the blue *FourFold* project at the top of the left sidebar → target *FourFold* → *Signing & Capabilities*:
   - *Team*: choose your name (Personal Team).
   - *Bundle Identifier*: change `com.CHANGE-ME.spendly` to something unique, e.g. `no.yourname.fourfold`. (Already have the app on your phone? Keep the bundle identifier you used before, or it starts with an empty database.)
4. **Connect your iPhone** with a cable, unlock it and tap *Trust This Computer*.
5. **Turn on Developer Mode** on the iPhone (shows up after step 4): *Settings → Privacy & Security → Developer Mode → On*, then restart the phone.
6. **Run.** In the Xcode toolbar, pick your iPhone as the run destination and press **⌘R**.
7. **Trust the app the first time.** If the phone says "Untrusted Developer": *Settings → General → VPN & Device Management → your Apple ID → Trust*. Then open FourFold again.

Tip: first try it in the simulator (pick e.g. "iPhone 16" as destination, ⌘R). There, the ☰ menu → *Add sample data* fills 12 months of fake data so the charts come alive.

**Free Apple ID limits:** the app stops opening after 7 days. Connect the phone and press ⌘R again to renew it; your data stays as long as you don't delete the app. A paid Apple Developer Program membership gives 1-year installs and TestFlight.

After the first run you can also install over Wi-Fi: *Window → Devices and Simulators → your iPhone → Connect via network*.

## Export and import

☰ menu on the home screen:

- **Export full backup (JSON)**: every account, category, budget and transaction. Save it to Files / iCloud Drive or AirDrop it to your Mac.
- **Export transactions (CSV)**: for Numbers, Excel or Google Sheets.
- **Import backup…**: *Replace* (moving to a new phone) or *Merge* (records with the same id are updated, new ones added).

Export a backup before deleting the app or changing your bundle identifier, because that starts a fresh, empty database.

## Database (SwiftData)

| Model | What it holds |
|---|---|
| `Account` | name, type (everyday, savings, credit card, loan, cash, investment, other), currency, starting balance + date, bank, credit limit, interest rate, colour, archived, include in net worth |
| `MoneyCategory` | name, expense/income, icon, colour, optional parent (e.g. Food › Groceries), archived |
| `MoneyTransaction` | date, amount, kind (expense / income / transfer), account, to-account (transfers), category, payee, note, created/updated |
| `Budget` | category, amount, monthly/yearly, "show on home" |

Rules:

- Amounts are whole numbers in øre (kr 123,45 = `12345`), so there are no rounding errors. Transaction amounts are always positive; `kind` gives the direction.
- **Balances are calculated**, not stored: starting balance + income + transfers in − expenses − transfers out.
- **Transfers** (paying the credit card, saving, paying down a loan) move money between your accounts and are never counted as income or spending.
- **Loans and credit cards** have negative balances (what you owe). A credit card purchase is an expense on the card; paying the bill is a transfer from your everyday account to the card.
- Every record has a UUID, which is how backups find matching records.
- The schema is versioned (`SchemaV1` in `Models/Persistence.swift`). When you change the models later, add `SchemaV2` and a migration stage so existing data on the phone is kept.

## Project layout

```
FourFold/
  FourFoldApp.swift          app entry + root view with the tab bar
  Models/                   SwiftData models, schema version, seed/sample data
  Data/Backup.swift         JSON backup format, import/export, CSV
  Support/                  money formatting, statistics, theme colours
  Views/Home/               home screen pager (4 pages from the Figma)
  Views/Accounts/           accounts tab
  Views/Budgets/            budgets & categories tab
  Views/Transactions/       transactions tab + add/edit form
  Views/MenuView.swift      ☰ menu: export, import, sample data
```

New `.swift` files you add inside the `FourFold` folder are picked up by Xcode automatically.
