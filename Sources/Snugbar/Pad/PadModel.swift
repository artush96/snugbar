import Foundation
import Observation
import SnugbarCore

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

    enum SlideCancel { case offered, holding, done }

    let store: ConfigStore
    var layoutID: UUID?
    /// 1 when the last change went forward, -1 when it went back.
    var lastStep = 1
    var isEnabled = true
    var isPadVisible = false
    var highlighted: Int?
    /// The part in use, for showing only that.
    let touch = TouchShow()
    /// The edge a finger is sliding along.
    var slidingEdge: PadEdge?
    /// Whether the middle offers to cancel the slide.
    var slideCancel: SlideCancel?
    /// How loud and bright the Mac is, for the sliders of a control pad.
    var levels: [EdgeSlider: Double] = [:]
    /// Where the media is, or where it will jump to while a finger slides. Nil when nothing plays.
    var media: MediaTime?
    /// What the buttons that paste copies show. Nil while the history is off or not read yet.
    var copies: [Clip]?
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

    /// A control pad brings its own sliders. A grid uses the ones from the settings.
    func slider(on edge: PadEdge) -> EdgeSlider {
        layout.style == .controls ? layout.controls.slider(on: edge) : store.settings.slider(on: edge)
    }
}
