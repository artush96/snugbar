import Foundation
import Observation
import ZonePadCore

/// What the pad shows. Only `PadController` changes it.
@MainActor
@Observable
final class PadModel {
    enum Problem: Equatable {
        case needsPermission
        case trackpadUnavailable
        case pointerGuardUnavailable
        case action(ActionFailure, zone: String)
    }

    let store: ConfigStore
    var layoutID: UUID?
    /// 1 when the last change went forward, -1 when it went back.
    var lastStep = 1
    var isEnabled = true
    var isPadVisible = false
    var highlighted: Int?
    /// The edge a finger is sliding along.
    var slidingEdge: PadEdge?
    /// How loud and bright the Mac is, for the sliders of a control pad.
    var levels: [EdgeSlider: Double] = [:]
    /// The control pad works without the key right now.
    var isAlwaysOn = false
    var problem: Problem?

    init(store: ConfigStore) {
        self.store = store
    }

    /// Falls back to the first layout when the current one was deleted.
    var layoutIndex: Int { store.configuration.index(of: layoutID) ?? 0 }
    var layouts: [PadLayout] { store.configuration.layouts }
    var layout: PadLayout { layouts[layoutIndex] }
}
