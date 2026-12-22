import IOKit
import IOKit.hidsystem

protocol CapsLockDevice: AnyObject {
    func read() -> Bool?
    func set(_ state: Bool) -> Bool
}

/// Public HID parameter connection, not an input queue or a device grab.
/// The caller holds it only while the session event tap is active.
final class SystemCapsLock: CapsLockDevice {
    private let handle: io_connect_t
    private let selector = Int32(kIOHIDCapsLockState)

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var connection = io_connect_t()
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType),
                            &connection) == KERN_SUCCESS else { return nil }
        handle = connection
    }

    func read() -> Bool? {
        var value = false
        guard IOHIDGetModifierLockState(handle, selector, &value) == KERN_SUCCESS else { return nil }
        return value
    }

    func set(_ state: Bool) -> Bool {
        IOHIDSetModifierLockState(handle, selector, state) == KERN_SUCCESS
    }

    deinit { IOServiceClose(handle) }
}

/// Preserve the initial state (including an already lit LED). If the system
/// declines a read or write, leave the hardware alone for the rest of this lock.
final class CapsLockHold {
    private let device: CapsLockDevice
    private let initial: Bool
    private var usable = true

    init?(_ device: CapsLockDevice?) {
        guard let device, let initial = device.read() else { return nil }
        self.device = device
        self.initial = initial
    }

    func restoreIfNeeded() {
        guard usable else { return }
        guard let current = device.read() else { usable = false; return }
        if current != initial { usable = device.set(initial) }
    }
}
