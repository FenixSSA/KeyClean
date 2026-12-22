import XCTest
import AppKit
import CoreGraphics

// This target compiles the shared sources directly, without launching the app.
// No system hook or synthetic input is used in any test.
final class FakeTap: EventTap {
    var isEnabled = false
    var canInstall = true
    var starts = 0
    var stops = 0
    var filter: ((CGEventType) -> Bool)?

    func install(filter: @escaping (CGEventType) -> Bool) -> Bool {
        starts += 1
        self.filter = filter
        isEnabled = canInstall
        return canInstall
    }

    func invalidate() {
        stops += 1
        isEnabled = false
        filter = nil
    }
}

final class KeyboardLockTests: XCTestCase {
    func testIdleFailureAndManualUnlock() throws {
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(tap.starts, 0)
        tap.canInstall = false
        XCTAssertFalse(lock.start())
        XCTAssertFalse(lock.isLocked)
        XCTAssertNil(tap.filter)
        tap.canInstall = true
        XCTAssertTrue(lock.start())
        let oldFilter = try XCTUnwrap(tap.filter)
        lock.stop()
        lock.stop()
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(tap.isEnabled)
        XCTAssertNil(tap.filter)
        XCTAssertFalse(oldFilter(.keyDown))
        XCTAssertEqual(tap.stops, 2)
        XCTAssertTrue(lock.start())
        XCTAssertFalse(oldFilter(.tapDisabledByTimeout))
        XCTAssertTrue(lock.isLocked)
        lock.stop()
    }

    func testExactMaskAndPassThrough() throws {
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        XCTAssertTrue(lock.start())
        defer { lock.stop() }
        XCTAssertEqual(SessionTap.mask, 0x5c00)
        let filter = try XCTUnwrap(tap.filter)
        for type: CGEventType in [.keyDown, .keyUp, .flagsChanged] {
            XCTAssertTrue(filter(type))
        }
        for type: CGEventType in [.leftMouseDown, .leftMouseUp, .rightMouseDown, .mouseMoved,
                                  .leftMouseDragged, .scrollWheel, .otherMouseUp, .null] {
            XCTAssertFalse(filter(type))
        }
    }

    func testDeadlineInCallbackEvenWithoutTimerAndNoExtension() throws {
        let tap = FakeTap()
        var now = ContinuousClock.now
        let lock = KeyboardLock(tap: tap, now: { now })
        XCTAssertTrue(lock.start())
        let filter = try XCTUnwrap(tap.filter)
        now += .milliseconds(119_999)
        XCTAssertTrue(filter(.keyDown))
        XCTAssertFalse(lock.start())
        XCTAssertEqual(tap.starts, 1)
        now += .milliseconds(1)
        XCTAssertFalse(filter(.keyUp))
        XCTAssertFalse(lock.isLocked)
        XCTAssertNil(tap.filter)
    }

    @MainActor
    func testWatchdogDuringMenuTrackingWithoutKeyEvents() {
        _ = NSApplication.shared // AppKit installs the menu-tracking run loop mode.
        let tap = FakeTap()
        var now = ContinuousClock.now
        let lock = KeyboardLock(tap: tap, now: { now })
        XCTAssertTrue(lock.start())
        now += .seconds(120)
        let end = Date(timeIntervalSinceNow: 1.5)
        while lock.isLocked && Date() < end {
            RunLoop.main.run(mode: .eventTracking, before: end)
        }
        XCTAssertFalse(lock.isLocked)
        XCTAssertNil(tap.filter)
    }

    func testDisabledTapDoesNotRearm() throws {
        for reason: CGEventType in [.tapDisabledByTimeout, .tapDisabledByUserInput] {
            let tap = FakeTap()
            let lock = KeyboardLock(tap: tap)
            XCTAssertTrue(lock.start())
            let filter = try XCTUnwrap(tap.filter)
            XCTAssertFalse(filter(reason))
            XCTAssertFalse(lock.isLocked)
            XCTAssertFalse(filter(.keyDown))
            XCTAssertEqual(tap.starts, 1)
            XCTAssertEqual(tap.stops, 1)
        }
    }

    func testSilentFailure() {
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        XCTAssertTrue(lock.start())
        tap.isEnabled = false
        let end = Date(timeIntervalSinceNow: 1.5)
        while lock.isLocked && Date() < end {
            RunLoop.main.run(mode: .default, before: end)
        }
        XCTAssertFalse(lock.isLocked)
        XCTAssertNil(tap.filter)
    }

    @MainActor
    func testSystemDefinedMediaKeysAndRepeatWithoutPosting() throws {
        _ = NSApplication.shared
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap)
        XCTAssertTrue(lock.start())
        defer { lock.stop() }
        let filter = try XCTUnwrap(tap.filter)
        for key in [0, 1, 2, 3, 4, 7, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23] {
            for phase in [0x0a00, 0x0a01, 0x0b00] {
                let event = try systemEvent(subtype: 8, key: key, phase: phase)
                let result = try XCTUnwrap(SessionTap.keyboardType(event.type, event))
                XCTAssertEqual(result, phase == 0x0b00 ? .keyUp : .keyDown)
                XCTAssertTrue(filter(result))
            }
        }
    }

    @MainActor
    func testSystemMousePowerAndUnknownEventsPassThrough() throws {
        _ = NSApplication.shared
        for subtype: Int16 in [1, 7, 10, 11, 12, 13, 16, 17, 100] {
            let event = try systemEvent(subtype: subtype, key: 0)
            XCTAssertNil(SessionTap.keyboardType(event.type, event))
        }
        for key in [6, 24, 0xffff] {
            let event = try systemEvent(subtype: 8, key: key)
            XCTAssertNil(SessionTap.keyboardType(event.type, event))
        }
        let malformed = try systemEvent(subtype: 8, key: 3, phase: 0x0000)
        XCTAssertNil(SessionTap.keyboardType(malformed.type, malformed))
    }

    private func systemEvent(subtype: Int16, key: Int, phase: Int = 0x0a00) throws -> CGEvent {
        let event = try XCTUnwrap(NSEvent.otherEvent(with: .systemDefined, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: subtype,
            data1: (key << 16) | phase, data2: -1)?.cgEvent)
        XCTAssertEqual(event.type.rawValue, 14)
        return event
    }

    func testSessionBecomesUnavailable() {
        let tap = FakeTap()
        var active = false
        let lock = KeyboardLock(tap: tap, sessionAvailable: { active })
        XCTAssertFalse(lock.start())
        XCTAssertEqual(tap.starts, 0)
        active = true
        XCTAssertTrue(lock.start())
        active = false
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.45))
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(tap.isEnabled)
    }
}

private final class FakeCaps: CapsLockDevice {
    var value: Bool?
    var writes = [Bool]()
    var reads = 0
    init(_ value: Bool?) { self.value = value }
    func read() -> Bool? { reads += 1; return value }
    func set(_ state: Bool) -> Bool {
        writes.append(state)
        value = state
        return true
    }
}

final class CapsLockTests: XCTestCase {
    func testRestoresBothInitialStatesAndLeavesUnlockedInputAlone() throws {
        for initial in [false, true] {
            let device = FakeCaps(initial)
            let tap = FakeTap()
            let lock = KeyboardLock(tap: tap, makeCaps: { device })
            XCTAssertEqual(device.reads, 0)
            XCTAssertTrue(lock.start())
            let filter = try XCTUnwrap(tap.filter)
            device.value = !initial
            XCTAssertTrue(filter(.flagsChanged))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
            XCTAssertEqual(device.writes, [initial])
            XCTAssertTrue(filter(.flagsChanged))
            lock.stop()
            device.value = !initial
            let reads = device.reads
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
            XCTAssertEqual(device.reads, reads)
            XCTAssertEqual(device.value, !initial)
            XCTAssertEqual(device.writes, [initial])
        }
    }

    func testMissedIndicatorUpdateAndManualStop() {
        let device = FakeCaps(false)
        let lock = KeyboardLock(tap: FakeTap(), makeCaps: { device })
        XCTAssertTrue(lock.start())
        device.value = true
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        XCTAssertEqual(device.value, false)
        device.value = true
        lock.stop()
        XCTAssertEqual(device.writes, [false, false])
    }

    func testNeverWritesDuringSecureInputOrWithUnknownInitialState() {
        var active = true
        let device = FakeCaps(true)
        let tap = FakeTap()
        let lock = KeyboardLock(tap: tap, sessionAvailable: { active }, makeCaps: { device })
        XCTAssertTrue(lock.start())
        device.value = false
        active = false
        _ = tap.filter?(.flagsChanged)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        XCTAssertFalse(lock.isLocked)
        XCTAssertTrue(device.writes.isEmpty)
        active = true
        device.value = nil
        XCTAssertTrue(lock.start())
        device.value = true
        lock.stop()
        XCTAssertTrue(device.writes.isEmpty)
    }
}
