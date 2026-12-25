import Foundation
import IOKit
import Security
import ServiceManagement
import SnugbarCore

enum LidStatus: Equatable { case off, needsApproval, ready, unavailable }

/// Asks the helper to keep the Mac awake with the lid closed.
@MainActor
protocol LidHolding: AnyObject {
    /// Nil for a Mac without a lid.
    var isClosed: Bool? { get }
    var status: LidStatus { get }
    /// macOS then asks the user to allow it in System Settings.
    func register()
    func unregister()
    func hold(isAtDesk: Bool, _ answer: @escaping @MainActor (Bool) -> Void)
    func release()
    /// Also locks the Mac, if the user chose that for a dark screen.
    func darken()
}

final class LidHelper: LidHolding {
    private static var program: String { Bundle.main.bundleIdentifier ?? "" }
    private static var name: String { program + ".lid" }
    private var service: SMAppService { .daemon(plistName: Self.name + ".plist") }
    private var connection: NSXPCConnection?
    private var hasFailed = false

    var isClosed: Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(
            root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }

    var status: LidStatus {
        switch service.status {
        case .enabled: .ready
        case .requiresApproval: .needsApproval
        case .notRegistered: hasFailed ? .unavailable : .off
        case .notFound: hasFailed ? .unavailable : .off
        @unknown default: .unavailable
        }
    }

    func register() {
        do {
            try service.register()
            hasFailed = false
        } catch {
            // It also throws when only the user's yes is missing.
            hasFailed = service.status != .requiresApproval
        }
    }

    func unregister() {
        release()
        hasFailed = false
        try? service.unregister()
    }

    func hold(isAtDesk: Bool, _ answer: @escaping @MainActor (Bool) -> Void) {
        guard let connection = connection ?? connect() else { return answer(false) }
        let helper = connection.remoteObjectProxyWithErrorHandler { _ in
            Task { @MainActor in answer(false) }
        }
        guard let helper = helper as? any LidHelping else { return answer(false) }
        helper.hold(isAtDesk: isAtDesk) { isHeld in Task { @MainActor in answer(isHeld) } }
    }

    func release() {
        guard let connection else { return }
        self.connection = nil
        // Closing a connection is safe from every thread.
        nonisolated(unsafe) let ending = connection
        // The helper gives sleep back when the connection ends, too.
        guard
            let helper = ending.remoteObjectProxyWithErrorHandler({ _ in ending.invalidate() })
                as? any LidHelping
        else { return ending.invalidate() }
        helper.release { ending.invalidate() }
    }

    func darken() {
        Task.detached {
            _ = await CommandTool.run(
                URL(filePath: "/usr/bin/pmset"), ["displaysleepnow"], timeout: .seconds(10))
        }
    }

    private func connect() -> NSXPCConnection? {
        guard let team = Self.team, let requirement = LidRules.requirement(program: Self.name, team: team)
        else { return nil }
        let connection = NSXPCConnection(machServiceName: Self.name, options: .privileged)
        connection.setCodeSigningRequirement(requirement)
        connection.remoteObjectInterface = NSXPCInterface(with: LidHelping.self)
        connection.invalidationHandler = { [weak self, weak connection] in
            Task { @MainActor in if self?.connection === connection { self?.connection = nil } }
        }
        connection.resume()
        self.connection = connection
        return connection
    }

    private static let team: String? = {
        var file: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &file) == errSecSuccess,
            let file,
            SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }()
}
