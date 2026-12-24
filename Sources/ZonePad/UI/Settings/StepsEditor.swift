import SwiftUI
import ZonePadCore

/// The steps of a button that does several things, in the order they run.
struct StepsEditor: View {
    let steps: [ZoneAction]
    let layouts: [PadLayout]
    let layoutID: UUID
    let setSuspended: @MainActor (Bool) -> Void
    let change: ([ZoneAction]) -> Void

    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            if !steps.isEmpty {
                VStack(spacing: 0) { ForEach(steps.indices, id: \.self) { row($0) } }
                    .background(Theme.Palette.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            }
            Text(steps.isEmpty ? Strings.stepsEmpty : Strings.stepsNote)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
            FilledButton(title: Strings.addStep, kind: .primary, fillsWidth: true) { isAdding = true }
                .disabled(steps.count >= ZoneAction.maxSteps)
                .opacity(steps.count < ZoneAction.maxSteps ? 1 : 0.4)
        }
        .sheet(isPresented: $isAdding) {
            StepPicker(layouts: layouts, layoutID: layoutID, setSuspended: setSuspended) {
                change(steps + [$0])
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let zone = Zone(action: steps[index])
        let title = zone.automaticTitle(in: layouts)
        return HStack(spacing: Theme.Space.medium) {
            ZoneIcon(zone: zone, size: 16).frame(width: Theme.Size.rowIcon)
            Text(title).font(Theme.Typeface.body).lineLimit(1)
            Spacer(minLength: 0)
            Menu {
                if index > 0 { Button(Strings.moveUp) { swap(index, index - 1) } }
                if index < steps.count - 1 { Button(Strings.moveDown) { swap(index, index + 1) } }
                Button(Strings.remove) {
                    var next = steps
                    next.remove(at: index)
                    change(next)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Theme.Size.hitTarget, height: Theme.Size.hitTarget)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Strings.optionsFor(title))
        }
        .padding(.leading, Theme.Space.medium)
        .frame(minHeight: Theme.Size.hitTarget)
    }

    private func swap(_ first: Int, _ second: Int) {
        var next = steps
        next.swapAt(first, second)
        change(next)
    }
}

private struct StepPicker: View {
    let layouts: [PadLayout]
    let layoutID: UUID
    let setSuspended: @MainActor (Bool) -> Void
    let add: (ZoneAction) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var chosen: ZoneAction?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                ActionPicker(
                    layouts: layouts, layoutID: layoutID, action: chosen, kinds: ActionKind.steps,
                    setSuspended: setSuspended, set: { chosen = $0.action },
                    adjust: { action, _ in chosen = action }
                )
                .padding(Theme.Space.large)
            }
            HStack {
                FilledButton(title: Strings.cancel, kind: .plain) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                FilledButton(title: Strings.addStep, kind: .primary) {
                    if let chosen { add(chosen) }
                    dismiss()
                }
                .disabled(chosen == nil)
                .opacity(chosen == nil ? 0.4 : 1)
            }
            .padding(Theme.Space.large)
        }
        .foregroundStyle(Theme.Palette.onWindow)
        .frame(width: Theme.Size.stepPicker.width, height: Theme.Size.stepPicker.height)
        .background(Theme.Palette.sidebar)
    }
}
