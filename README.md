# FourFold

A personal money tracker for iPhone, built with SwiftUI, SwiftData and Swift Charts.
Requires iOS 17 or later and Xcode 16 or later.

## Run it on your iPhone

1. **Open the project.** Double-click `FourFold.xcodeproj`.
2. **Sign in to Xcode with your Apple ID** (a free one works): *Xcode → Settings → Accounts → +*.
3. **Set up signing.** Click the blue *FourFold* project at the top of the left sidebar → target *FourFold* → *Signing & Capabilities*:
   - *Team*: choose your name (Personal Team).
   - *Bundle Identifier*: change `com.CHANGE-ME.spendly` to something unique, e.g. `no.yourname.fourfold`. (Already have the app on your phone? Keep the bundle identifier you used before, or it starts with an empty database.)
   - The target *FourFoldShare* (FourFold in the share menu) needs the same team, and the same identifier with `.share` at the end. If you change the identifier, also change `group.com.marose.fourfold` in both `.entitlements` files and in `Shared/SharedReceipts.swift`.
4. **Connect your iPhone** with a cable, unlock it and tap *Trust This Computer*.
5. **Turn on Developer Mode** on the iPhone (shows up after step 4): *Settings → Privacy & Security → Developer Mode → On*, then restart the phone.
6. **Run.** In the Xcode toolbar, pick your iPhone as the run destination and press **⌘R**.
7. **Trust the app the first time.** If the phone says "Untrusted Developer": *Settings → General → VPN & Device Management → your Apple ID → Trust*. Then open FourFold again.

Tip: first try it in the simulator (pick e.g. "iPhone 16" as destination, ⌘R). There, the ☰ menu → *Add sample data* fills 12 months of fake data so the charts come alive.

**Free Apple ID limits:** the app stops opening after 7 days. Connect the phone and press ⌘R again to renew it; your data stays as long as you don't delete the app. A paid Apple Developer Program membership gives 1-year installs and TestFlight.

After the first run you can also install over Wi-Fi: *Window → Devices and Simulators → your iPhone → Connect via network*.

## Export and import

☰ menu on the home screen:

- **Export full backup (JSON)**: every account, category, budget and transaction, with receipts (each picture adds roughly half a megabyte). Save it to Files / iCloud Drive or AirDrop it to your Mac.
- **Export transactions (CSV)**: for Numbers, Excel or Google Sheets.
- **Import backup…**: *Replace* (moving to a new phone) or *Merge* (records with the same id are updated, new ones added).

Export a backup before deleting the app or changing your bundle identifier, because that starts a fresh, empty database.

## Money you get back

When you pay for others, tap *I get some of this back* under the price of an expense and type how much. That part goes to the account *Owed to me*, and only your own share is counted as spending. The account is the jar below the gift bucket on the Accounts page; it empties as you are paid back.

When you get the money, open that account (or the expense) and tap *I got paid back*: tick what it was for, choose the account the money came into, and save. If you only got some of it, change the amount, and the rest stays owed to you.

Any account can be used for this: switch on *For money others owe me* when you edit it. It works for single expenses, not for recurring bills yet.

On a scanned receipt you can choose it item by item: in *Check the items*, put what you bought for others on *Owed to me* like you would in a category.

## Receipts

- **Add a receipt** to an expense: *Scan receipt* when you add one, or *Add receipt* on the summary and when editing. Take a picture (several pages for a long receipt), choose a photo, or choose a picture or PDF from Files.
- **Share a receipt from another app**: choose *FourFold* in the share menu for a picture or PDF, and the app opens with it scanned. Several pictures shared together are the pages of one receipt. (Not there? Tap *More* at the end of the row of apps.) A receipt that is only text or a link can't be shared this way; take a screenshot of it.
- Scanning fills in the shop, total, date and category, so you only check and save. A receipt in another currency is kept, but you type the amount yourself.
- **The category** is the one you usually pick for that shop. For a new shop it uses a list of known chains and words (`ReceiptShop.swift`), then Apple Intelligence on phones that have it. If nothing fits, you choose.
- **The items** are sorted one by one, and the expense is divided by them: the soap goes to Household and the rest to Groceries, if you have a Household category. *Check the items* on the summary shows what went where, and opens by itself when you pick other categories for the expense; drag items between the categories, or tap an item to move it, and it goes there next time too (remembered on the phone, not in the backup). The total can be corrected there as well, and items can be added, changed, split in two or removed: when the items added up to the total it follows along, otherwise the total stays and the difference is shown. Nothing is remembered for *Giving* categories, or ones with *Gift category* switched on. Words it knows are in `ReceiptItemWords.swift`. Items it doesn't know go in the shop's category, or under *Not sorted* for you to place when the shop is unknown too. If you picked a category first, or it is a restaurant or the like, the items are listed together in that one category.
- Everything happens on the phone; receipts are not sent anywhere.
- Try *Take picture* on a real iPhone; in the simulator, use a photo or a file.

## Work time tracking

☰ menu → *Work time tracking*: a calendar of your shifts that works out what you earn. Nothing is added to your accounts until you add a month's pay as an income.

- **The first time** you fill in your hourly pay, the closing addition and overtime: what is added for each hour of overtime, and how many hours into a shift it starts. Change it later with the gear at the top.
- **A shift** is a day, a start and an end. An end before the start is the next day (16:00 – 01:30). The hours past the limit get the overtime addition *on top of* the hourly pay (12 hours at kr 200, with kr 300 extra after 10 hours, is 12 × 200 + 2 × 300 = kr 3 000), and the closing addition is added when it is switched on.
- **Adding a shift** goes step by step, like an expense or income: tap a shift type above the calendar, choose when it started, then when it ended. The summary shows the day, the hours and what you earn, and you can tap the type, date and times to change them. *See details* shows the parts of the pay, and there you can switch the closing addition on or off. Tap a saved shift to open its summary again; the ⋯ menu there deletes it.
- **Shift types** are the kinds of shift you work. You make all of them yourself, with their own icon, colour, hourly pay and closing addition, so you only add the hours. A new shift starts with the hours of the last one of its type. Hold one to change or delete it, or hold and drag it to change the order. With more than fit, swipe the row sideways. Shifts whose type is deleted stay, and are just called *Shift*.
- **Times** go in steps of 15 minutes. Turn off *Round work time to 15 minutes* behind the gear to add them to the minute.
- **A shift keeps the pay it was saved with**, so a raise doesn't change the ones before it. Open an old shift and choose *Use today's pay* to update it.
- **Add the pay as an income:** tap what you earned in the month. The summary of a new income opens with the amount, the Salary category and the 12th of the next month filled in. Without a Salary category, you choose one first.
- Unpaid breaks are not taken off.

The backup has the shifts too. All the code is in the `WorkTime` folder; it only borrows the calendar, the forms and the look from the rest of the app.

## Languages

The app is in English and Norwegian. Choose under *Language* in the menu; it changes at once. What iOS shows itself (the photo picker, for example) follows the next time the app starts. Your own names for categories and accounts are not translated, but the app offers to rename the ones that still have a standard name.

The texts are in `Shared/Localizable.xcstrings`; open it in Xcode to change a translation. New text written directly in a view, like `Text("Save")`, is added there by itself when you build in Xcode. Other text needs `L("Save")`, and dates `date.text(…)` (both in `Shared/Language.swift`).

## Database (SwiftData)

| Model | What it holds |
|---|---|
| `Account` | name, type (debit, cash, credit card, savings, loan, investment, other), currency, starting balance + date, bank, credit limit, interest rate, colour, archived, include in net worth, whether it is for money others owe you |
| `MoneyCategory` | name, expense/income, icon, colour, optional parent (e.g. Food › Groceries), archived. With sub-categories, new money goes in those; what was in the category from before is shown as *Other* |
| `MoneyTransaction` | date, amount, kind (expense / income / transfer), account, to-account (transfers, and the part of an expense you get back), that part's amount, what a repayment was for, category, payee, note, created/updated |
| `Receipt` | the picture (JPEG) or PDF of a transaction's receipt |
| `Budget` | category, amount, monthly/yearly, "show on home" |
| `WorkPay`, `ShiftType`, `WorkShift` | work time tracking: what you are paid, ready-made shifts, and the shifts. Not connected to the others |

Rules:

- Amounts are whole numbers in øre (kr 123,45 = `12345`), so there are no rounding errors. `kind` gives a transaction's direction, so amounts are positive, with one exception: an **expense may be negative**. That is money back (a refund, a friend paying their share): it goes into the account and lowers what was spent in its category, and is never counted as income.
- **Balances are calculated**, not stored: starting balance + income + transfers in + what you get back of expenses − expenses − transfers out.
- **Transfers** (paying the credit card, saving, paying down a loan) move money between your accounts and are never counted as income or spending.
- **An expense you get some of back** is still one transaction: the whole amount leaves the account, `owedMinor` of it goes into the to-account, and only the rest is counted as spending (its category parts add up to the rest). Being paid back is an ordinary transfer out of that account, with `repaysRaw` saying which expenses it was for. What is still owed is calculated from that (`Support/Owed.swift`).
- **Loans and credit cards** have negative balances (what you owe). A credit card purchase is an expense on the card; paying the bill is a transfer from your debit account to the card.
- Every record has a UUID, which is how backups find matching records.
- The schema is versioned (see `Models/Persistence.swift`). When you change the models later, follow the steps described there so existing data on the phone is kept.

## Project layout

```
FourFold/
  FourFoldApp.swift          app entry + root view with the tab bar
  Models/                   SwiftData models, schema version, seed/sample data
  Data/Backup.swift         JSON backup format, import/export, CSV
  Support/                  money formatting, statistics, category lists, theme colours
  Support/Receipts/         reading receipts: text recognition, finding the total, shop, items and categories
  Views/Welcome/            first start: language, starting amounts, giving, student loan, or a backup
  Views/Home/               home screen pager (4 pages from the Figma)
  Views/Accounts/           accounts tab + loans tab (called mortgages in the code)
  Views/Budgets/            budgets & categories tab
  Views/Transactions/       transactions tab + add/edit form (AddTransactionFlow is divided by topic: +Steps, +Summary, …)
  WorkTime/                 work time tracking: its models, calculation, pages and part of the backup
  Views/MenuView.swift      ☰ menu: export, import, sample data
ShareExtension/             FourFold in the share menu of other apps
Shared/                     used by both: the shared receipt, the language and the translations
FourFoldTests/              automatic checks of the calculations
```

New `.swift` files you add inside the `FourFold` folder are picked up by Xcode automatically.

## Tests

Press **⌘U** in Xcode, with a simulator chosen, to run the tests. They check bills, balances, net worth, budgets, giving, loans, receipts, work time and backups. They run without opening the app and with made-up data, so they never touch your own. It is a good idea to run them before you commit.

The folder `Receipt samples` is for your own receipts, with what should be read from each in `Answers.txt`; the tests check them too. The folder is private and not in git, and without it those tests are skipped.
