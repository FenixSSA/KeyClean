import AppKit
import CoreGraphics
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lock = KeyboardLock(tap: SessionTap(), sessionAvailable: {
        // Never request control of secure input. Only query documented session flags.
        guard !IsSecureEventInputEnabled(),
              let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session[kCGSessionOnConsoleKey as String] as? Bool == true
            && session[kCGSessionLoginDoneKey as String] as? Bool == true
    }, notifications: NSWorkspace.shared.notificationCenter, makeCaps: { SystemCapsLock() })
    private var item: NSStatusItem?
    private let guide = AccessGuide(defaults: .standard)
    private lazy var controls = StatusMenu(
        lock: lock, authorized: { CGPreflightPostEventAccess() },
        requestAccess: { [weak self] in self?.guide.show() },
        showFailure: { [weak self] in self?.showFailure() },
        quit: { NSApp.terminate(nil) }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        item.menu = controls.menu
        controls.present = { [weak item, weak self] image, label in
            if self?.lock.isLocked == true { self?.guide.close() }
            item?.button?.image = image
            item?.button?.toolTip = label
            item?.button?.setAccessibilityLabel(label)
        }
        controls.refresh()
        guide.resumeIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        lock.stop()
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }

    private func showFailure() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Клавиатура осталась разблокированной"
        alert.informativeText = "Фильтр недоступен. Выйдите из поля защищённого ввода и проверьте доступ для KeyClean."
        alert.addButton(withTitle: "Проверить доступ…")
        alert.addButton(withTitle: "Закрыть").keyEquivalent = "\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn { guide.show() }
    }
}
