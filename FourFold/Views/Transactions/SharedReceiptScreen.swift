import SwiftData
import SwiftUI

/// Opens the new expense for a receipt shared from another app (see `SharedReceipts`).
///
/// It is shown on top of whatever is open, with UIKit: a SwiftUI cover on the root view would not appear while
/// another page is open, and closing that page could lose something half finished.
@MainActor
enum SharedReceiptScreen {
    /// Shows the next receipt that is waiting, if there is one.
    static func showNext(in container: ModelContainer) {
        guard topScreen != nil, let files = SharedReceipts.takeNext() else { return }
        let flow = AddTransactionFlow(sharedReceipt: files)
            .modelContainer(container)
            .environment(\.locale, LanguageSetting.shared.locale)
            .tint(Theme.slate)
            .preferredColorScheme(.light)
        let screen = Screen(rootView: AnyView(flow))
        screen.onClose = { showNext(in: container) }
        screen.modalPresentationStyle = .fullScreen
        screen.overrideUserInterfaceStyle = .light
        present(screen, triesLeft: 10)
    }

    /// Another page may be on its way in or out, and then nothing can be shown until it is done.
    private static func present(_ screen: Screen, triesLeft: Int) {
        topScreen?.present(screen, animated: true)
        guard screen.presentingViewController == nil, triesLeft > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { present(screen, triesLeft: triesLeft - 1) }
    }

    private static var topScreen: UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    private final class Screen: UIHostingController<AnyView> {
        var onClose: () -> Void = {}

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed { DispatchQueue.main.async { self.onClose() } }
        }
    }
}
