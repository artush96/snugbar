import AppKit
import Observation
import SnugbarCore

enum ReleaseAnswer: Equatable, Sendable {
    case latest(String)
    /// Nothing was released yet.
    case nothing
    case failed
}

/// The only code that connects to the internet. It asks GitHub for the number of the latest release and sends nothing about the user
/// or this Mac.
enum GitHubReleases {
    static let page = URL(string: "https://github.com/artush96/snugbar/releases/latest")!
    private static let address = URL(string: "https://api.github.com/repos/artush96/snugbar/releases/latest")!
    private static let longestWait: TimeInterval = 15

    static var request: URLRequest {
        var request = URLRequest(url: address, timeoutInterval: longestWait)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // GitHub wants a name. The usual one would tell the versions of Snugbar and macOS.
        request.setValue("Snugbar", forHTTPHeaderField: "User-Agent")
        // The usual value tells the languages of the user.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    static func ask() async -> ReleaseAnswer {
        // Keeps no cookies and no files.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request) else { return .failed }
        return read(data, status: (response as? HTTPURLResponse)?.statusCode)
    }

    static func read(_ data: Data, status: Int?) -> ReleaseAnswer {
        struct Release: Decodable {
            let tag: String
            enum CodingKeys: String, CodingKey { case tag = "tag_name" }
        }
        if status == 404 { return .nothing }
        guard status == 200, let release = try? JSONDecoder().decode(Release.self, from: data) else {
            return .failed
        }
        return .latest(release.tag)
    }
}

/// Knows whether there is a newer Snugbar. Asks once a day while its switch is on, and when the user clicks.
@MainActor
@Observable
final class NewVersions {
    enum State: Equatable { case unknown, asking, newest, nothing, failed }

    static let pause: TimeInterval = 24 * 60 * 60
    /// After it failed, for example without a connection.
    static let shortPause: TimeInterval = 60 * 60
    private static let askedKey = "askedForUpdates"
    private static let foundKey = "foundUpdate"

    private(set) var state = State.unknown
    /// Only when it is newer than this one.
    private(set) var found: ReleaseVersion?

    @ObservationIgnored private let settings: ConfigStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let current: ReleaseVersion?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let ask: @Sendable () async -> ReleaseAnswer
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var wasOn = false

    /// - Parameter ask: tests replace it, so they never use the network.
    init(
        settings: ConfigStore, defaults: UserDefaults = .standard, current: String = AppVersion.current,
        now: @escaping () -> Date = { .now },
        ask: @escaping @Sendable () async -> ReleaseAnswer = GitHubReleases.ask
    ) {
        self.settings = settings
        self.defaults = defaults
        self.current = ReleaseVersion(current)
        self.now = now
        self.ask = ask
    }

    /// When it asks by itself the next time, or nil while the switch is off.
    var next: Date? { timer?.fireDate }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        // Found before a restart. It may be the one that runs now.
        if settings.settings.looksForUpdates { take(defaults.string(forKey: Self.foundKey)) }
        follow()
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    private func follow() {
        guard isRunning else { return }
        let isOn = withObservationTracking {
            settings.settings.looksForUpdates
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        guard isOn != wasOn else { return }
        wasOn = isOn
        if isOn {
            let last = defaults.object(forKey: Self.askedKey) as? Date
            // A time in the future comes from a clock that was changed.
            let isRecent = last.map { $0 <= now() && now().timeIntervalSince($0) < Self.pause } == true
            plan(at: isRecent ? last!.addingTimeInterval(Self.pause) : now())
        } else {
            timer?.invalidate()
            timer = nil
            for key in [Self.askedKey, Self.foundKey] { defaults.removeObject(forKey: key) }
            found = nil
            state = .unknown
        }
    }

    private func plan(at date: Date) {
        timer?.invalidate()
        let timer = Timer(timeInterval: max(date.timeIntervalSince(now()), 0), repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.checkByItself() } }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The switch can go off between the timer and this.
    private func checkByItself() async {
        guard isRunning, settings.settings.looksForUpdates else { return }
        await check()
    }

    func check() async {
        guard state != .asking else { return }
        state = .asking
        let answer = await ask()
        switch answer {
        case .latest(let tag) where ReleaseVersion(tag) != nil:
            take(tag)
            state = .newest
        case .nothing:
            found = nil
            state = .nothing
        case .latest, .failed: state = .failed
        }
        // The switch can have changed while GitHub answered.
        guard isRunning, settings.settings.looksForUpdates else { return }
        if state != .failed {
            defaults.set(now(), forKey: Self.askedKey)
            if let found {
                defaults.set(found.description, forKey: Self.foundKey)
            } else {
                defaults.removeObject(forKey: Self.foundKey)
            }
        }
        plan(at: now().addingTimeInterval(state == .failed ? Self.shortPause : Self.pause))
    }

    private func take(_ text: String?) {
        guard let version = text.flatMap(ReleaseVersion.init), let current, version > current else {
            found = nil
            return
        }
        found = version
    }

    func openPage() { NSWorkspace.shared.open(GitHubReleases.page) }
}
