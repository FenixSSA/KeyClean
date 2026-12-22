import AppKit
import CoreGraphics

/// A transient setup panel. It does not create, test or enable an event tap.
@MainActor
final class AccessGuide: NSObject, NSWindowDelegate {
    enum Step: Int, CaseIterable {
        case listen, control

        var title: String {
            if self == .listen { return "Мониторинг ввода" }
            if #available(macOS 27.3, *) { return "System & App Protection Override" }
            if #available(macOS 27.0, *) { return "Управление устройством и доступ к данным" }
            return "Универсальный доступ"
        }

        var url: URL {
            let anchor = self == .listen ? "Privacy_ListenEvent" : "Privacy_Accessibility"
            return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")!
        }
    }

    private let check: (Step) -> Bool
    private let request: (Step) -> Void
    private let open: (URL) -> Bool
    private var timer: Timer?
    private let resumeKey = "AccessGuide.continueUntil"
    private let defaults: UserDefaults?
    private var advanceAfterGrant = false {
        didSet {
            if advanceAfterGrant {
                defaults?.set(Date(timeIntervalSinceNow: 180), forKey: resumeKey)
            } else {
                defaults?.removeObject(forKey: resumeKey)
            }
        }
    }
    private var openFailed = false
    private(set) var ready = false

    private var panel: NSPanel?
    private var indicators = [NSTextField]()
    private var buttons = [NSButton]()
    private let message = NSTextField(wrappingLabelWithString: "")

    init(defaults: UserDefaults? = nil, check: @escaping (Step) -> Bool = {
        $0 == .listen ? CGPreflightListenEventAccess() : CGPreflightPostEventAccess()
    }, request: @escaping (Step) -> Void = {
        if $0 == .listen { _ = CGRequestListenEventAccess() }
        else { _ = CGRequestPostEventAccess() }
    }, open: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.defaults = defaults
        self.check = check
        self.request = request
        self.open = open
    }

    // macOS may relaunch us after granting Input Monitoring. Resume only a
    // just-requested setup step, never a keyboard lock or an ordinary launch.
    func resumeIfNeeded() {
        guard let until = defaults?.object(forKey: resumeKey) as? Date else { return }
        defaults?.removeObject(forKey: resumeKey)
        guard until > Date(), check(.listen), !check(.control) else { return }
        show()
        openSettings(.control)
    }

    func show() {
        if panel == nil { makePanel() }
        openFailed = false
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(timeInterval: 1, target: self,
                                     selector: #selector(poll), userInfo: nil, repeats: true)
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        advanceAfterGrant = false
    }

    @objc private func revealApplication() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    @objc func close() { panel?.close() }
    @objc private func poll() { refresh() }

    @objc private func selectStep(_ sender: NSButton) {
        if let step = Step(rawValue: sender.tag) { openSettings(step) }
    }

    func openSettings(_ step: Step) {
        let granted = check(step)
        advanceAfterGrant = step == .listen && !granted
        if !granted { request(step) }
        // The request API may return silently after a previous decision.
        // Always open the actual pane as well, even if the toggle looks enabled.
        openFailed = !open(step.url)
        if openFailed {
            message.stringValue = "Откройте «Системные настройки» → «Конфиденциальность и безопасность» → «\(step.title)»."
        }
    }

    func refresh() {
        let listen = check(.listen)
        let control = check(.control)
        ready = control
        let advance = advanceAfterGrant && listen
        if advance { advanceAfterGrant = false }
        for (index, granted) in [listen, control].enumerated() where index < indicators.count {
            indicators[index].stringValue = granted ? "✓  Доступ есть" : "Доступ не подтверждён"
            indicators[index].textColor = granted ? .systemGreen : .secondaryLabelColor
            buttons[index].title = granted ? "Открыть" : "Разрешить…"
            buttons[index].keyEquivalent = !granted && (index == 0 || listen) ? "\r" : ""
        }
        if !openFailed {
            if control {
                message.stringValue = "Блокировка доступна. Закройте это окно и выберите «Заблокировать клавиатуру» в меню KeyClean."
            } else {
                message.stringValue = """
                Если KeyClean нет в списке, нажмите «+» и выберите
                \(Bundle.main.bundlePath)
                Старую запись без доступа можно удалить кнопкой «−».
                """
            }
        }
        if advance && !control { openSettings(.control) }
    }

    private func makePanel() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 432, height: 368),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        self.panel = panel
        panel.title = "KeyClean"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        guard let view = panel.contentView else { return }

        func label(_ title: String, _ frame: NSRect, _ font: NSFont,
                   color: NSColor = .labelColor) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: title)
            field.frame = frame
            field.font = font
            field.textColor = color
            view.addSubview(field)
            return field
        }
        _ = label("Проверка доступа", NSRect(x: 22, y: 320, width: 385, height: 29),
                  .systemFont(ofSize: 21, weight: .semibold))
        _ = label("Для блокировки клавиш во всех приложениях нужен системный доступ. KeyClean не записывает ввод.",
                  NSRect(x: 22, y: 277, width: 388, height: 40), .systemFont(ofSize: 13), color: .secondaryLabelColor)

        for step in Step.allCases {
            let i = step.rawValue
            let y = 207 - 80 * i
            let line = NSBox(frame: NSRect(x: 22, y: y+64, width: 388, height: 1))
            line.boxType = .separator
            view.addSubview(line)
            _ = label("\(i + 1). \(step.title)", NSRect(x: 22, y: y+19, width: 265, height: i == 0 ? 29 : 38),
                      .systemFont(ofSize: 13, weight: .semibold))
            let status = label("", NSRect(x: 22, y: i == 0 ? y+6 : y-2, width: 265, height: 20), .systemFont(ofSize: 12))
            indicators.append(status)
            let button = NSButton(title: "Разрешить…", target: self, action: #selector(selectStep(_:)))
            button.tag = i
            button.frame = NSRect(x: 293, y: y+10, width: 120, height: 32)
            button.setAccessibilityLabel("Открыть настройки «\(step.title)»")
            view.addSubview(button)
            buttons.append(button)
        }
        message.frame = NSRect(x: 22, y: 49, width: 388, height: 64)
        message.font = .systemFont(ofSize: 12)
        message.textColor = .secondaryLabelColor
        view.addSubview(message)
        let reveal = NSButton(title: "Показать в Finder", target: self, action: #selector(revealApplication))
        reveal.frame = NSRect(x: 17, y: 12, width: 164, height: 32)
        view.addSubview(reveal)
        let close = NSButton(title: "Закрыть", target: self, action: #selector(close))
        close.frame = NSRect(x: 307, y: 12, width: 108, height: 32)
        close.keyEquivalent = "\u{1b}"
        view.addSubview(close)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 16, y: screen.maxY - 16))
        }
    }
}
