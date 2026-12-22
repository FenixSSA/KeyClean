import AppKit

@MainActor
final class StatusMenu: NSObject {
    let menu = NSMenu(title: "KeyClean")
    private let lock: KeyboardLock
    private let authorized: () -> Bool
    private let requestAccess: () -> Void
    private let showFailure: () -> Void
    private let quit: () -> Void
    private let unlockedIcon = KeyboardIcon.image(locked: false)
    private let lockedIcon = KeyboardIcon.image(locked: true)
    var present: ((NSImage, String) -> Void)?

    init(lock: KeyboardLock, authorized: @escaping () -> Bool, requestAccess: @escaping () -> Void,
         showFailure: @escaping () -> Void, quit: @escaping () -> Void) {
        self.lock = lock
        self.authorized = authorized
        self.requestAccess = requestAccess
        self.showFailure = showFailure
        self.quit = quit
        super.init()
        menu.autoenablesItems = false
        add("Заблокировать клавиатуру", #selector(start))
        add("Разблокировать клавиатуру", #selector(stop))
        menu.addItem(.separator())
        add("Проверить доступ…", #selector(checkAccess))
        add("Выход", #selector(exitApp))
        lock.onChange = { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func add(_ title: String, _ action: Selector) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }

    func refresh() {
        let active = lock.isLocked
        menu.items[0].isEnabled = !active
        menu.items[1].isEnabled = active
        menu.items[3].isEnabled = !active
        let label = active
            ? "KeyClean — клавиатура заблокирована. Нажмите для разблокировки через меню."
            : "KeyClean — заблокировать клавиатуру на 2 минуты"
        present?(active ? lockedIcon : unlockedIcon, label)
    }

    @objc private func start() {
        guard !lock.isLocked else { return }
        guard authorized() else {
            requestAccess()
            return // Granting access must never itself start a lock.
        }
        if !lock.start() { showFailure() }
    }

    @objc private func checkAccess() {
        if !lock.isLocked { requestAccess() }
    }

    @objc private func stop() { lock.stop() }

    @objc private func exitApp() {
        lock.stop()
        quit()
    }
}
