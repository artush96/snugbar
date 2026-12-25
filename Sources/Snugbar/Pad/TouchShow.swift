import Observation
import SnugbarCore

/// The one part of the pad that was touched last, for showing only that. It stays for a moment after a tap, also when
/// the key is already up, and keeps what it shows because the layout may have changed by then.
@MainActor
@Observable
final class TouchShow {
    enum Part: Equatable {
        case button(Zone)
        case slider(EdgeSlider)
        case skip(seconds: Int, forward: Bool)
        case layout(PadLayout)
    }

    /// Kept while hidden, so the picture doesn't turn empty just before it goes.
    private(set) var part: Part?
    private(set) var isVisible = false
    @ObservationIgnored private var fade: Task<Void, Never>?
    @ObservationIgnored private let time: Duration

    /// Ends before the note about a cancelled slide does, so the slider doesn't come back for a moment.
    init(time: Duration = .milliseconds(850)) { self.time = time }

    /// - Parameter isDone: nothing more follows, so it goes after a moment.
    func show(_ part: Part, isDone: Bool = false) {
        fade?.cancel()
        fade = nil
        if self.part != part { self.part = part }
        if !isVisible { isVisible = true }
        if isDone { hideSoon() }
    }

    /// The finger is gone. A button that didn't run goes at once, so it never looks as if it did.
    func settle() {
        guard isVisible, fade == nil else { return }
        if case .button = part { hide() } else { hideSoon() }
    }

    func hide() {
        fade?.cancel()
        fade = nil
        if isVisible { isVisible = false }
    }

    private func hideSoon() {
        fade = Task { [weak self, time] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }
}
