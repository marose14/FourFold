import SwiftData
import SwiftUI

/// Opens the new expense for a receipt shared from another app (see `SharedReceipts`).
///
/// It is shown on top of whatever is open, with UIKit: a SwiftUI cover on the root view would not appear while
/// another page is open, and closing that page could lose something half finished.
///
/// The receipt stays in the shared folder until its page is closed, by saving or by you. If the app stops
/// before that, the receipt is opened again next time.
@MainActor
enum SharedReceiptScreen {
    /// Receipts that have been opened since the app started, so they aren't opened twice.
    private static var opened = Set<String>()
    /// Closed, but with an expense that isn't saved yet (see `UnsavedChanges`).
    private static var finished = Set<String>()
    /// How many times each waiting receipt was opened: its id → times. One that makes the app stop
    /// must not do so every time you open the app.
    private static let triesKey = "sharedReceiptTries"
    private static let maxTries = 3

    /// Shows the next receipt that is waiting, if there is one.
    static func showNext(in container: ModelContainer) {
        guard TopScreen.current != nil, let receipt = SharedReceipts.next(except: opened) else { return }
        opened.insert(receipt.id)
        guard tries(receipt.id) < maxTries else {
            remove(receipt.id)
            let notice = UIAlertController(title: "FourFold", message: L("FourFold closed several times with a shared receipt open, so the receipt was removed. Share it again if you still need it."), preferredStyle: .alert)
            notice.addAction(UIAlertAction(title: L("OK"), style: .cancel) { _ in showNext(in: container) })
            TopScreen.present(notice)
            return
        }

        let flow = AddTransactionFlow(sharedReceipt: receipt.files)
            .modelContainer(container)
            .environment(\.locale, LanguageSetting.shared.locale)
            .tint(Theme.slate)
            .preferredColorScheme(.light)
        let screen = Screen(rootView: AnyView(flow))
        screen.onClose = {
            finished.insert(receipt.id)
            if !UnsavedChanges.isWaiting { removeFinished() }
            showNext(in: container)
        }
        screen.modalPresentationStyle = .fullScreen
        screen.overrideUserInterfaceStyle = .light
        setTries(tries(receipt.id) + 1, for: receipt.id)
        TopScreen.present(screen) { isShown in
            guard !isShown else { return }
            // Something was in the way the whole time: it waits for the next time the app is opened.
            opened.remove(receipt.id)
            setTries(tries(receipt.id) - 1, for: receipt.id)
        }
    }

    /// Takes away the receipts whose page is closed. Called when their expenses are saved.
    static func removeFinished() {
        finished.forEach(remove)
        finished = []
    }

    private static func remove(_ id: String) {
        SharedReceipts.remove(id)
        setTries(nil, for: id)
    }

    private static func tries(_ id: String) -> Int {
        (UserDefaults.standard.dictionary(forKey: triesKey) as? [String: Int])?[id] ?? 0
    }

    private static func setTries(_ count: Int?, for id: String) {
        var all = UserDefaults.standard.dictionary(forKey: triesKey) as? [String: Int] ?? [:]
        all[id] = count
        UserDefaults.standard.set(all, forKey: triesKey)
    }

    private final class Screen: UIHostingController<AnyView> {
        var onClose: () -> Void = {}

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed { DispatchQueue.main.async { self.onClose() } }
        }
    }
}
