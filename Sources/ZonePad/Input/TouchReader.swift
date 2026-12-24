import CMultitouch
import Foundation
import IOKit
import ZonePadCore

/// Reads finger positions from the built-in and Magic trackpads, only between `start` and `stop`.
///
/// Uses Apple's private MultitouchSupport framework, so every symbol is looked up at run time and a
/// missing one turns into `Failure` instead of a crash.
@MainActor
final class TouchReader {
    enum Failure: Error, Equatable {
        case frameworkUnavailable
        case noTrackpad
        case startFailed
    }

    private struct Driver {
        let createList: ZPCreateList
        let service: ZPGetService
        let size: ZPGetSize
        let register: ZPRegisterCallback
        let start: ZPStart
        let stop: ZPStop
    }

    private var driver: Driver?
    /// Every touch device macOS knows, by its number in the system's device registry.
    private var known: Set<UInt64> = []
    private var trackpads: [UInt64: ZPDevice] = [:]
    private var running: [ZPDevice] = []
    private var filter = DeviceFilter()
    private var notifications: IONotificationPortRef?
    /// Called shortly after a touch device was connected or removed.
    var onDevicesChanged: (() -> Void)?

    func start(onFrame: @escaping @MainActor ([Touch]) -> Void) throws(Failure) {
        guard running.isEmpty else { return }
        let driver: Driver
        if let loaded = self.driver { driver = loaded } else { driver = try load() }
        self.driver = driver
        watchDevices()
        findTrackpads(driver)
        guard !trackpads.isEmpty else { throw .noTrackpad }
        filter = DeviceFilter()
        // Frames already queued from an earlier session carry an old number and are dropped.
        let session = FrameRelay.shared.open { [weak self] session, device, touches in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, FrameRelay.shared.isCurrent(session),
                        self.filter.accepts(touches, from: device)
                    else { return }
                    onFrame(touches)
                }
            }
        }
        running = trackpads.values.filter { driver.start($0, 0) == 0 }
        guard !running.isEmpty else {
            FrameRelay.shared.close()
            known = []
            trackpads = [:]
            throw .startFailed
        }
        Log.input.debug("Touch session \(session) started")
    }

    func stop() {
        guard let driver, !running.isEmpty else { return }
        FrameRelay.shared.close()
        for device in running { _ = driver.stop(device) }
        running = []
    }

    /// Asks for devices only when one was connected or removed. A device already in use is kept as it is.
    private func findTrackpads(_ driver: Driver) {
        let present = Self.registryIDs()
        guard present != known || trackpads.isEmpty else { return }
        known = present
        trackpads = trackpads.filter { present.contains($0.key) }
        guard let list = driver.createList()?.takeRetainedValue() else { return }
        for index in 0..<CFArrayGetCount(list) {
            guard let pointer = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = ZPDevice(mutating: pointer)
            var id: UInt64 = 0
            var width: Int32 = 0
            var height: Int32 = 0
            guard IORegistryEntryGetRegistryEntryID(driver.service(device), &id) == KERN_SUCCESS,
                trackpads[id] == nil, driver.size(device, &width, &height) == 0,
                DeviceFilter.isTrackpad(width: Int(width), height: Int(height))
            else { continue }
            // Kept for as long as ZonePad runs: the driver may still use a trackpad that was just removed.
            _ = Unmanaged<CFTypeRef>.fromOpaque(pointer).retain()
            driver.register(device, receiveContacts)
            trackpads[id] = device
        }
    }

    private func watchDevices() {
        guard notifications == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        CFRunLoopAddSource(
            CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(
                port, event, IOServiceMatching("AppleMultitouchDevice"), touchDevicesChanged, context,
                &iterator)
            // Emptying the list is what arms the notification.
            emptyDeviceList(iterator)
        }
    }

    private static func registryIDs() -> Set<UInt64> {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var ids: Set<UInt64> = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS { ids.insert(id) }
            IOObjectRelease(service)
        }
        return ids
    }

    private func load() throws(Failure) -> Driver {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_NOW),
            let createList = dlsym(handle, "MTDeviceCreateList"),
            let service = dlsym(handle, "MTDeviceGetService"),
            let size = dlsym(handle, "MTDeviceGetSensorSurfaceDimensions"),
            let register = dlsym(handle, "MTRegisterContactFrameCallback"),
            let start = dlsym(handle, "MTDeviceStart"),
            let stop = dlsym(handle, "MTDeviceStop")
        else { throw .frameworkUnavailable }
        return Driver(
            createList: unsafeBitCast(createList, to: ZPCreateList.self),
            service: unsafeBitCast(service, to: ZPGetService.self),
            size: unsafeBitCast(size, to: ZPGetSize.self),
            register: unsafeBitCast(register, to: ZPRegisterCallback.self),
            start: unsafeBitCast(start, to: ZPStart.self),
            stop: unsafeBitCast(stop, to: ZPStop.self))
    }
}

/// Hands frames from the driver's own thread to the main thread.
final class FrameRelay: @unchecked Sendable {
    typealias Handler = @Sendable (_ session: Int, _ device: UInt64, _ touches: [Touch]) -> Void

    static let shared = FrameRelay()

    private let lock = NSLock()
    private var session = 0
    private var handler: Handler?

    func open(_ handler: @escaping Handler) -> Int {
        lock.withLock {
            session += 1
            self.handler = handler
            return session
        }
    }

    func close() {
        lock.withLock {
            session += 1
            handler = nil
        }
    }

    func isCurrent(_ session: Int) -> Bool {
        lock.withLock { self.session == session && handler != nil }
    }

    func send(_ touches: [Touch], from device: UInt64) {
        let (session, handler) = lock.withLock { (self.session, self.handler) }
        handler?(session, device, touches)
    }
}

private func emptyDeviceList(_ iterator: io_iterator_t) {
    while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
}

/// Runs on the main run loop. The reader lives as long as the app.
private func touchDevicesChanged(_ context: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    emptyDeviceList(iterator)
    guard let context else { return }
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated {
        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
        Unmanaged<TouchReader>.fromOpaque(pointer).takeUnretainedValue().onDevicesChanged?()
    }
}

private func receiveContacts(
    _ device: ZPDevice?, _ contacts: UnsafePointer<ZPContact>?, _ count: Int32, _ time: Double, _ frame: Int32
) -> Int32 {
    let raw = UnsafeBufferPointer(start: contacts, count: contacts == nil ? 0 : max(0, min(Int(count), 32)))
    FrameRelay.shared.send(
        raw.map {
            Touch(
                id: Int($0.identifier),
                phase: Touch.Phase(driverState: Int($0.state)),
                x: Double($0.normalized.position.x),
                y: Double($0.normalized.position.y))
        }, from: UInt64(UInt(bitPattern: device)))
    return 0
}
