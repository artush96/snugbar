import SnugbarCore
import SwiftUI

/// Shows everything a file of layouts would do before it is added.
struct ImportReview: View {
    let layouts: [PadLayout]
    let add: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(Strings.importTitle(layouts.count)).font(Theme.Typeface.heading)
            Text(Strings.importNote)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onWindowMuted)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.large) {
                    ForEach(layouts) { section($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Space.medium)
            }
            .background(Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            HStack {
                FilledButton(title: Strings.cancel, kind: .plain) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                FilledButton(title: Strings.addImported(layouts.count), kind: .primary) {
                    add()
                    dismiss()
                }
            }
        }
        .foregroundStyle(Theme.Palette.onWindow)
        .padding(Theme.Space.large)
        .frame(width: Theme.Size.stepPicker.width, height: Theme.Size.stepPicker.height)
        .background(Theme.Palette.window)
    }

    private func section(_ layout: PadLayout) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(layout.name).font(Theme.Typeface.label)
            if !layout.apps.isEmpty {
                Text(Strings.opensIn(layout.apps.map(\.name))).font(Theme.Typeface.note)
            }
            ForEach(layout.zones.indices, id: \.self) { index in
                if let action = layout.zones[index].action {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(layout.zones[index].title(in: layouts)).font(Theme.Typeface.body)
                        ForEach(Array(action.explanation(in: layouts).enumerated()), id: \.offset) {
                            _, line in
                            Text(line)
                                .font(Theme.Typeface.note)
                                .foregroundStyle(Theme.Palette.onWindowMuted)
                        }
                    }
                }
            }
        }
    }
}

extension ZoneAction {
    /// What the action really does, one line per step. A name in the file could say something else.
    @MainActor func explanation(in layouts: [PadLayout]) -> [String] {
        let detail: String
        switch self {
        case .sequence(let steps): return steps.flatMap { $0.explanation(in: layouts) }
        case .openApp(let bundleID, _): detail = bundleID
        case .openFile(let path): detail = path
        case .openLink(let url): detail = url.absoluteString
        case .runShortcut(let id, _): detail = id
        case .shortcut, .media, .system, .goToLayout, .openClipboard, .pasteCopy, .tool:
            detail = Zone(action: self).automaticTitle(in: layouts)
        }
        return ["\(ActionKind(self).title): \(detail)"]
    }
}
