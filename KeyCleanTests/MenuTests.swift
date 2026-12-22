import AppKit
import XCTest

@MainActor
final class MenuTests: XCTestCase {
    func testCommandsAndIcons() throws {
        _ = NSApplication.shared // Hostless tests need an application to send menu actions.
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        var exited = false
        var images = [NSImage]()
        let status = StatusMenu(lock: lock, authorized: { true }, requestAccess: {
            XCTFail("Unexpected permission prompt")
        }, showFailure: { XCTFail("Unexpected error") }, quit: {
            XCTAssertFalse(tap.isEnabled)
            exited = true
        })
        status.present = { image, _ in images.append(image) }
        status.refresh()
        let menu = status.menu
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.title),
                       ["Заблокировать клавиатуру", "Разблокировать клавиатуру", "Проверить доступ…", "Выход"])
        XCTAssertTrue(menu.items[0].isEnabled)
        XCTAssertFalse(menu.items[1].isEnabled)
        menu.performActionForItem(at: 0)
        XCTAssertTrue(lock.isLocked)
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertTrue(menu.items[1].isEnabled)
        XCTAssertEqual(images.count, 2)
        XCTAssertTrue(images.allSatisfy { $0.isTemplate })
        XCTAssertNotEqual(try XCTUnwrap(images.first?.tiffRepresentation),
                          try XCTUnwrap(images.last?.tiffRepresentation))
        menu.performActionForItem(at: 1)
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(menu.items[1].isEnabled)
        menu.performActionForItem(at: 0)
        _ = tap.filter?(.tapDisabledByTimeout)
        XCTAssertTrue(menu.items[0].isEnabled)
        XCTAssertFalse(menu.items[1].isEnabled)
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: menu.numberOfItems - 1)
        XCTAssertTrue(exited)
    }

    func testAccessRequiresNewCommandAndFailedStartShowsIdle() {
        _ = NSApplication.shared // Hostless tests need an application to send menu actions.
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        var trusted = false
        var failed = false
        let status = StatusMenu(lock: lock, authorized: { trusted }, requestAccess: {
            trusted = true
        }, showFailure: { failed = true }, quit: {})
        XCTAssertFalse(trusted)
        status.menu.performActionForItem(at: 0)
        XCTAssertTrue(trusted)
        XCTAssertEqual(tap.starts, 0)
        tap.canInstall = false
        status.menu.performActionForItem(at: 0)
        XCTAssertTrue(failed)
        XCTAssertTrue(status.menu.items[0].isEnabled)
        XCTAssertFalse(status.menu.items[1].isEnabled)
        XCTAssertFalse(lock.isLocked)
    }

    func testSessionChangesClearMenuAndIconWithoutRelocking() throws {
        _ = NSApplication.shared
        let tap = FakeTap()
        let center = NotificationCenter()
        let lock = KeyboardLock(tap: tap, notifications: center)
        let status = StatusMenu(lock: lock, authorized: { true }, requestAccess: {},
                                showFailure: { XCTFail() }, quit: {})
        var image: NSImage?
        status.present = { value, _ in image = value }
        status.refresh()
        let idle = try XCTUnwrap(image)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            status.menu.performActionForItem(at: 0)
            XCTAssertTrue(lock.isLocked)
            XCTAssertFalse(image === idle)
            center.post(name: name, object: nil)
            XCTAssertFalse(lock.isLocked)
            XCTAssertTrue(image === idle)
            XCTAssertTrue(status.menu.items[0].isEnabled)
            XCTAssertFalse(status.menu.items[1].isEnabled)
            XCTAssertNil(tap.filter)
        }
    }

    func testCheckAccessAlwaysAvailableWhenIdleAndNeverStartsTap() throws {
        _ = NSApplication.shared
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        var requests = 0
        let status = StatusMenu(lock: lock, authorized: { true }, requestAccess: { requests += 1 },
                                showFailure: { XCTFail() }, quit: {})
        let index = status.menu.indexOfItem(withTitle: "Проверить доступ…")
        XCTAssertGreaterThan(index, 0)
        guard index > 0 else { return }
        status.menu.performActionForItem(at: index)
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(tap.starts, 0)
        status.menu.performActionForItem(at: 0)
        XCTAssertFalse(status.menu.items[index].isEnabled)
        status.menu.performActionForItem(at: 1)
        XCTAssertTrue(status.menu.items[index].isEnabled)
    }

    func testPermissionFlowOpensExactPanesEvenAfterDenial() {
        _ = NSApplication.shared
        var listen = false
        var control = false
        var opened = [String]()
        var requested = [AccessGuide.Step]()
        let guide = AccessGuide(check: { $0 == .listen ? listen : control },
                                request: { requested.append($0) },
                                open: { opened.append($0.absoluteString); return true })
        guide.openSettings(.listen)
        guide.refresh()
        XCTAssertEqual(opened.count, 1)
        XCTAssertTrue(opened[0].hasSuffix("?Privacy_ListenEvent"))
        listen = true
        guide.refresh()
        XCTAssertEqual(opened.count, 2)
        XCTAssertTrue(opened.last?.hasSuffix("?Privacy_Accessibility") == true)
        XCTAssertEqual(requested, [.listen, .control])
        guide.refresh()
        XCTAssertEqual(opened.count, 2)
        control = true
        guide.refresh()
        XCTAssertTrue(guide.ready)
        guide.openSettings(.control)
        XCTAssertEqual(requested.count, 2)
        XCTAssertEqual(opened.count, 3)
    }
}
