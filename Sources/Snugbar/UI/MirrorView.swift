import SnugbarCore
import SwiftUI

struct MirrorView: View {
    let mirror: Mirror
    @State private var isHovered = false

    private var settings: MirrorSettings { mirror.settings.settings.mirror }
    private var shape: AnyShape {
        settings.shape == .circle
            ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }

    var body: some View {
        ZStack {
            Theme.Palette.pad
            switch mirror.state {
            case .running, .starting:
                CameraPicture(layer: mirror.camera.layer).accessibilityLabel(Strings.mirror)
            case .refused:
                note(Strings.mirrorRefused) {
                    Button(Strings.openSettings) {
                        Permission.openCamera()
                        mirror.close()
                    }
                }
            case .noCamera: note(Strings.mirrorNoCamera) {}
            }
        }
        .overlay(alignment: .bottom) {
            // Also shown when the pointer can't rest here.
            if isHovered || mirror.isPinned || mirror.state != .running { buttons }
        }
        .clipShape(shape)
        .contentShape(shape)
        .onHover { isHovered = $0 }
    }

    private func note(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        VStack(spacing: Theme.Space.medium) {
            Text(text)
                .font(Theme.Typeface.note)
                .foregroundStyle(Theme.Palette.onPad)
                .multilineTextAlignment(.center)
            button()
        }
        .padding(Theme.Space.large)
    }

    private var buttons: some View {
        HStack(spacing: Theme.Space.small) {
            button(
                mirror.isPinned ? Strings.mirrorUnpin : Strings.mirrorPin,
                symbol: mirror.isPinned ? "pin.fill" : "pin"
            ) { mirror.isPinned.toggle() }
            button(Strings.close, symbol: "xmark") { mirror.close() }
        }
        .padding(Theme.Space.small)
    }

    private func button(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.Palette.onPad)
                .frame(width: Theme.Size.sidebarRow, height: Theme.Size.sidebarRow)
                .background(Theme.Palette.pad.opacity(0.8), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

private struct CameraPicture: NSViewRepresentable {
    let layer: CALayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
