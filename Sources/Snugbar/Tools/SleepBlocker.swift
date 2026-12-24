import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import SnugbarCore
import notify

@MainActor
protocol SleepBlocking: AnyObject {
    /// Replaces what was held before.
    /// - Returns: false when macOS refused. Then nothing is held.
    func hold(keepsScreenOn: Bool, until end: Date?) -> Bool
    func release()
}

@MainActor
protocol PowerReading: AnyObject {
    /// Nil for a Mac without a battery.
    var battery: Battery? { get }
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stop()
}

/// macOS drops this by itself when Snugbar quits or crashes. It needs no permission.
final class SleepBlocker: SleepBlocking {
    /// macOS also ends it a little after the time, in case Snugbar hangs.
    private static let grace: TimeInterval = 30

    private var held: IOPMAssertionID?

    func hold(keepsScreenOn: Bool, until end: Date?) -> Bool {
        release()
        let type =
            keepsScreenOn ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        // 0 is no limit.
        let limit = end.map { max($0.timeIntervalSinceNow, 0) + Self.grace } ?? 0
        var id = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithDescription(
            type as CFString, "\(Strings.appName): \(Strings.keepAwake)" as CFString, nil, nil, nil, limit,
            kIOPMAssertionTimeoutActionRelease as CFString, &id)
        guard result == kIOReturnSuccess else { return false }
        held = id
        return true
    }

    func release() {
        if let held { IOPMAssertionRelease(held) }
        held = nil
    }
}

final class PowerReader: PowerReading {
    private var onChange: (@MainActor () -> Void)?
    private var token: Int32?

    var battery: Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for item in list {
            guard
                let values = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue()
                    as? [String: Any],
                values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = values[kIOPSCurrentCapacityKey] as? Int,
                let full = values[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            return Battery(
                percent: current * 100 / full,
                isPluggedIn: values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    /// Not `IOPSNotificationCreateRunLoopSource`: it leaves a port behind each time it is ended.
    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stop()
        self.onChange = onChange
        var token = NOTIFY_TOKEN_INVALID
        let result = notify_register_dispatch(kIOPSNotifyTimeRemaining, &token, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        if result == NOTIFY_STATUS_OK { self.token = token }
    }

    /// Must be called before letting go of this object, after `listen`.
    func stop() {
        if let token { notify_cancel(token) }
        token = nil
        onChange = nil
    }
}
