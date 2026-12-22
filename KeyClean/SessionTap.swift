import AppKit
import CoreGraphics
import IOKit.hidsystem

/// The tap exists only while locked. Ordinary keys are handled solely by type.
/// Only auxiliary system events need decoding, and no event data is retained.
final class SessionTap: EventTap {
    static let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(
        CGEventMask(NSEvent.EventTypeMask.systemDefined.rawValue)
    ) { $0 | (CGEventMask(1) << $1.rawValue) }

    /// NX_SYSDEFINED also carries mouse buttons, power and OS notifications.
    /// Forward only recognized auxiliary keyboard phases to the lock.
    static func keyboardType(_ type: CGEventType, _ event: CGEvent) -> CGEventType? {
        guard type.rawValue == NSEvent.EventType.systemDefined.rawValue else { return type }
        guard let system = NSEvent(cgEvent: event), system.type == .systemDefined,
              system.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return nil }
        // IOKit packs the control in bits 31...16, phase in 15...8 and repeat in 7...0.
        let data = UInt32(truncatingIfNeeded: system.data1)
        switch Int32(data >> 16) {
        case NX_KEYTYPE_CAPS_LOCK, NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN, NX_KEYTYPE_MUTE,
             NX_KEYTYPE_BRIGHTNESS_UP, NX_KEYTYPE_BRIGHTNESS_DOWN,
             NX_KEYTYPE_CONTRAST_UP, NX_KEYTYPE_CONTRAST_DOWN,
             NX_KEYTYPE_LAUNCH_PANEL, NX_KEYTYPE_EJECT, NX_KEYTYPE_VIDMIRROR,
             NX_KEYTYPE_PLAY, NX_KEYTYPE_NEXT, NX_KEYTYPE_PREVIOUS,
             NX_KEYTYPE_FAST, NX_KEYTYPE_REWIND, NX_KEYTYPE_ILLUMINATION_UP,
             NX_KEYTYPE_ILLUMINATION_DOWN, NX_KEYTYPE_ILLUMINATION_TOGGLE:
            let phase = CGEventType(rawValue: (data >> 8) & 0xff)
            return phase == .keyDown || phase == .keyUp ? phase : nil
        default:
            return nil // Includes NX_POWER_KEY.
        }
    }

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var filter: ((CGEventType) -> Bool)?

    var isEnabled: Bool {
        guard let port, let source else { return false }
        return CFMachPortIsValid(port) && CFRunLoopSourceIsValid(source)
            && CGEvent.tapIsEnabled(tap: port)
    }

    func install(filter: @escaping (CGEventType) -> Bool) -> Bool {
        precondition(Thread.isMainThread)
        guard port == nil else { return false }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: Self.mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<SessionTap>.fromOpaque(context).takeUnretainedValue()
                if let key = SessionTap.keyboardType(type, event), owner.filter?(key) == true { return nil }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        port = tap
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            invalidate()
            return false
        }
        self.filter = filter
        self.source = source
        // New event taps are enabled by Quartz. Never re-enable a disabled tap.
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return isEnabled
    }

    func invalidate() {
        filter = nil
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
    }

    deinit { invalidate() }
}
