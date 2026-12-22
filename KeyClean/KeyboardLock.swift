import AppKit
import CoreGraphics
import Foundation

protocol EventTap: AnyObject {
    var isEnabled: Bool { get }
    func install(filter: @escaping (CGEventType) -> Bool) -> Bool
    func invalidate()
}

/// All state and the Quartz callback live on the main run loop.
final class KeyboardLock {
    private static let limit: Duration = .seconds(120)
    private let tap: EventTap
    private let now: () -> ContinuousClock.Instant
    private var session: (id: UUID, deadline: ContinuousClock.Instant)?
    private let sessionAvailable: () -> Bool
    private let notifications: NotificationCenter?
    private let makeCaps: () -> CapsLockDevice?
    private var caps: CapsLockHold?
    private var watchdog: Timer?
    var onChange: ((Bool) -> Void)?
    var isLocked: Bool { session != nil }

    init(tap: EventTap, now: @escaping () -> ContinuousClock.Instant = { .now },
         sessionAvailable: @escaping () -> Bool = { true }, notifications: NotificationCenter? = nil,
         makeCaps: @escaping () -> CapsLockDevice? = { nil }) {
        self.tap = tap
        self.makeCaps = makeCaps
        self.now = now
        self.sessionAvailable = sessionAvailable
        self.notifications = notifications
        // Clear both on departure and return, in case the departure went unseen.
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            notifications?.addObserver(self, selector: #selector(endSession(_:)), name: event, object: nil)
        }
    }

    @objc private func endSession(_ notification: Notification) { finish(restoreCaps: false) }

    func start() -> Bool {
        guard !isLocked, sessionAvailable() else { return false }
        let hold = CapsLockHold(makeCaps())
        let id = UUID()
        let deadline = now() + Self.limit
        let installed = tap.install { [weak self] type in
            guard let self, let session = self.session, session.id == id else { return false }
            // Check the deadline here too, even if a timer fire was delayed.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
                || self.now() >= session.deadline {
                self.stop()
                return false
            }
            if type == .flagsChanged, self.caps != nil {
                // HID can toggle Caps Lock before Quartz receives flagsChanged.
                // Keep IOKit calls off the synchronous event-tap callback.
                RunLoop.main.perform(inModes: [.common]) { [weak self] in
                    guard let self, self.session?.id == id, self.sessionAvailable() else { return }
                    self.caps?.restoreIfNeeded()
                }
            }
            return type == .keyDown || type == .keyUp || type == .flagsChanged
        }
        guard installed, tap.isEnabled, now() < deadline else {
            tap.invalidate()
            return false
        }

        caps = hold
        session = (id, deadline)
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.session?.id == id else { return }
            guard self.sessionAvailable() else { self.finish(restoreCaps: false); return }
            if self.now() >= deadline || !self.tap.isEnabled { self.stop(); return }
            self.caps?.restoreIfNeeded()
        }
        watchdog = timer
        RunLoop.main.add(timer, forMode: .common)
        onChange?(true)
        return true
    }

    func stop() { finish(restoreCaps: true) }

    private func finish(restoreCaps: Bool) {
        guard isLocked else { return }
        session = nil
        watchdog?.invalidate()
        watchdog = nil
        tap.invalidate()
        if restoreCaps && sessionAvailable() { caps?.restoreIfNeeded() }
        caps = nil
        onChange?(false)
    }

    deinit {
        notifications?.removeObserver(self)
        stop()
    }
}
