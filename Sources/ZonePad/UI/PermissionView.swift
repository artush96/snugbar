import SwiftUI

struct PermissionView: View {
    let era: Permission.Era
    let openSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: Theme.Space.large) {
                Text(Strings.permissionTitle).font(Theme.Typeface.title)
                Text(Strings.permissionReason)
                VStack(alignment: .leading, spacing: Theme.Space.small) {
                    Text("1. \(Strings.stepOpen)")
                    Text("2. \(Strings.stepChoose(era))")
                    Text("3. \(Strings.stepAllow(era))")
                }
                Text(Strings.permissionPrivacy)
                    .font(Theme.Typeface.note)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                HStack(spacing: Theme.Space.medium) {
                    FilledButton(title: Strings.openSettings, kind: .primary, action: openSettings)
                    FilledButton(title: Strings.notNow, kind: .plain, action: dismiss)
                }
            }
            .font(Theme.Typeface.body)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Theme.Space.extraLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Theme.Size.permissionWidth)
        .foregroundStyle(Theme.Palette.onWindow)
        .background(Theme.Palette.window)
    }

    /// A finger choosing one zone of the pad.
    private var picture: some View {
        ZStack(alignment: .top) {
            Theme.Palette.accent
            PadView(layout: .everyday, layouts: [], highlighted: 2)
                .padding(Theme.Space.medium)
                .frame(width: Theme.Size.pad.width * 0.75, height: Theme.Size.pad.height * 0.75)
                .background(Theme.Palette.pad, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
                .padding(.top, Theme.Space.large)
            Capsule()
                .fill(Theme.Palette.finger)
                .overlay(alignment: .top) {
                    Capsule().fill(Theme.Palette.fingernail).padding(Theme.Space.small).frame(height: 52)
                }
                .frame(width: 46, height: 240)
                .offset(x: 58, y: 82)
        }
        .frame(height: Theme.Size.permissionPicture, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }
}
