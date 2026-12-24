import CMultitouch
import Foundation
import ZonePadCore

/// Reads finger positions from the built-in trackpad, only between `start` and `stop`.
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
        let device: ZPDevice
        let start: ZPStart
        let stop: ZPStop
    }

    private var driver: Driver?
    private var isRunning = false

    /// The device is created once and reused: only starting and stopping it repeats.
    func start(onFrame: @escaping @MainActor ([Touch]) -> Void) throws(Failure) {
        guard !isRunning else { return }
        let driver: Driver
        if let known = self.driver { driver = known } else { driver = try connect() }
        self.driver = driver
        // Frames already queued from an earlier session carry an old number and are dropped.
        let session = FrameRelay.shared.open { session, touches in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard FrameRelay.shared.isCurrent(session) else { return }
                    onFrame(touches)
                }
            }
        }
        guard driver.start(driver.device, 0) == 0 else {
            FrameRelay.shared.close()
            self.driver = nil
            throw .startFailed
        }
        isRunning = true
        Log.input.debug("Touch session \(session) started")
    }

    func stop() {
        guard isRunning, let driver else { return }
        isRunning = false
        FrameRelay.shared.close()
        _ = driver.stop(driver.device)
    }

    private func connect() throws(Failure) -> Driver {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_NOW),
            let create = dlsym(handle, "MTDeviceCreateDefault"),
            let register = dlsym(handle, "MTRegisterContactFrameCallback"),
            let start = dlsym(handle, "MTDeviceStart"),
            let stop = dlsym(handle, "MTDeviceStop")
        else { throw .frameworkUnavailable }

        guard let device = unsafeBitCast(create, to: ZPCreateDefault.self)() else { throw .noTrackpad }
        unsafeBitCast(register, to: ZPRegisterCallback.self)(device, receiveContacts)
        return Driver(
            device: device,
            start: unsafeBitCast(start, to: ZPStart.self),
            stop: unsafeBitCast(stop, to: ZPStop.self))
    }
}

/// Hands frames from the driver's own thread to the main thread.
final class FrameRelay: @unchecked Sendable {
    typealias Handler = @Sendable (_ session: Int, _ touches: [Touch]) -> Void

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

    func send(_ touches: [Touch]) {
        let (session, handler) = lock.withLock { (self.session, self.handler) }
        handler?(session, touches)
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
        })
    return 0
}
