import Foundation
import SwiftData
import UIKit

extension ModelContext {
    /// Saves what was changed. If that fails (nearly always because the iPhone is full), you are told, and the
    /// change is kept and tried again: with "Try again", with the next change, and when the app is opened again.
    ///
    /// It is not undone, because `rollback()` on iOS 17 leaves changed records on the screen as they were typed,
    /// so the app would go on showing something that isn't saved. For the same reason pages can close as usual:
    /// what was entered is still there, and SAVE a second time would add it twice.
    /// - Returns: false when it isn't saved yet.
    @MainActor @discardableResult
    func saveOrWarn() -> Bool {
        do {
            try save()
            UnsavedChanges.saved()
            return true
        } catch {
            UnsavedChanges.failed(error, in: self)
            return false
        }
    }
}

/// Keeps track of changes that could not be saved, and tells about them.
@MainActor
enum UnsavedChanges {
    /// Something is only in memory, and lost if the app closes.
    private(set) static var isWaiting = false
    private weak static var warning: UIAlertController?

    /// When the app is opened again: there may be room now.
    static func retry(in context: ModelContext) {
        if isWaiting { context.saveOrWarn() }
    }

    /// When the app is left: iOS can close it from now on. Nothing can be shown, so no warning.
    static func retryQuietly(in context: ModelContext) {
        if isWaiting { try? context.save() }
    }

    fileprivate static func saved() {
        guard isWaiting else { return }
        isWaiting = false
        SharedReceiptScreen.removeFinished()
        let notice = UIAlertController(title: L("Saved"), message: L("Everything is saved now."), preferredStyle: .alert)
        notice.addAction(UIAlertAction(title: L("OK"), style: .cancel))
        TopScreen.present(notice, after: 0.7)
    }

    fileprivate static func failed(_ error: Error, in context: ModelContext) {
        isWaiting = true
        guard warning == nil else { return }
        let alert = UIAlertController(title: L("Not saved yet"), message: isFull(error)
            ? L("Your iPhone is full, so your last change could not be saved. Free up some space and tap Try again. The change is lost if FourFold is closed first.")
            : L("Your last change could not be saved. Tap Try again. The change is lost if FourFold is closed first. If it keeps happening, export a backup from the menu before you close the app."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Later"), style: .cancel))
        let again = UIAlertAction(title: L("Try again"), style: .default) { _ in
            warning = nil
            context.saveOrWarn()
        }
        alert.addAction(again)
        alert.preferredAction = again
        warning = alert
        // The page that saved is often on its way out, and would take the warning with it.
        TopScreen.present(alert, after: 0.7)
    }

    /// Why saving failed, for pages that tell it themselves.
    static func reason(_ error: Error) -> String {
        isFull(error) ? L("Your iPhone is full. Free up some space and try again.")
            : L("Could not save: \(error.localizedDescription)")
    }

    private static func isFull(_ error: Error) -> Bool {
        let error = error as NSError
        switch (error.domain, error.code) {
        case ("NSSQLiteErrorDomain", 13),   // SQLITE_FULL
             (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError),
             (NSPOSIXErrorDomain, Int(ENOSPC)): return true
        default: return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(isFull) ?? false
        }
    }
}

/// Shows something on top of whatever is open, with UIKit.
@MainActor
enum TopScreen {
    static var current: UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// Another page may be on its way in or out, and then nothing can be shown until it is done: tries for a few
    /// seconds. `done` gets whether it is shown.
    static func present(_ screen: UIViewController, after delay: TimeInterval = 0, triesLeft: Int = 10,
                        done: @escaping (Bool) -> Void = { _ in }) {
        guard delay == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { present(screen, triesLeft: triesLeft, done: done) }
            return
        }
        current?.present(screen, animated: true)
        if screen.presentingViewController != nil { return done(true) }
        guard triesLeft > 0 else { return done(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { present(screen, triesLeft: triesLeft - 1, done: done) }
    }
}
