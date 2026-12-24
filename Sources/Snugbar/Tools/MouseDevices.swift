import AppKit
import IOKit
import IOKit.hid
import SnugbarCore

@MainActor
protocol MouseFinding: AnyObject {
    var isConnected: Bool { get }
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stop()
}

/// Notices mice that come and go. It reads only what macOS lists about them, never what they do.
final class MouseDevices: MouseFinding {
    private var onChange: (@MainActor () -> Void)?
    private var port: IONotificationPortRef?
    private var lists: [io_iterator_t] = []

    private static var matching: CFDictionary? {
        guard let found = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary? else { return nil }
        found[kIOHIDDeviceUsagePairsKey] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse]
        ]
        return found
    }

    var isConnected: Bool {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, Self.matching, &list) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(list) }
        var isFound = false
        while case let device = IOIteratorNext(list), device != 0 {
            func value(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(device, key as CFString, nil, 0)?.takeRetainedValue()
            }
            if Self.isMouse(
                name: value(kIOHIDProductKey) as? String, isBuiltIn: value("Built-In") as? Bool == true)
            {
                isFound = true
            }
            IOObjectRelease(device)
        }
        return isFound
    }

    /// Trackpads also call themselves a mouse.
    static func isMouse(name: String?, isBuiltIn: Bool) -> Bool {
        !isBuiltIn && name?.localizedCaseInsensitiveContains("trackpad") != true
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stop()
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.onChange = onChange
        self.port = port
        let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var list: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, kind, Self.matching,
                { context, list in
                    drain(list)
                    guard let context else { return }
                    MainActor.assumeIsolated {
                        Unmanaged<MouseDevices>.fromOpaque(context).takeUnretainedValue().onChange?()
                    }
                }, Unmanaged.passUnretained(self).toOpaque(), &list)
            guard result == KERN_SUCCESS else { continue }
            // macOS tells about the next one only after this list was read.
            drain(list)
            lists.append(list)
        }
    }

    /// Must be called before letting go of this object, after `listen`.
    func stop() {
        for list in lists { IOObjectRelease(list) }
        lists = []
        if let port { IONotificationPortDestroy(port) }
        port = nil
        onChange = nil
    }
}

private func drain(_ list: io_iterator_t) {
    while case let device = IOIteratorNext(list), device != 0 { IOObjectRelease(device) }
}
