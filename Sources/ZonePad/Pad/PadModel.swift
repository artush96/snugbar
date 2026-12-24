import Observation
import ZonePadCore

/// What the interface shows. Only `PadController` changes it.
@MainActor
@Observable
final class PadModel {
    enum Problem: Equatable {
        case needsPermission
        case trackpadUnavailable
        case pointerGuardUnavailable
        case action(ActionFailure, zone: String)
    }

    let layout: PadLayout
    var isEnabled = true
    var isPadVisible = false
    var highlighted: Int?
    var problem: Problem?

    init(layout: PadLayout) {
        self.layout = layout
    }
}
