import SwiftUI

/// Apple's Liquid Glass where macOS has it, and the older blurred material where it doesn't.
struct Glass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    var isInteractive = false
    /// Only for the older material. Liquid Glass brings its own.
    var hasShadow = true

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.hasSolidGlass) private var isSolid

    func body(content: Content) -> some View {
        if reduceTransparency || isSolid {
            content
                .background(Theme.Palette.glassSolid, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.3)))
        } else if #available(macOS 26, *) {
            content.glassEffect(
                .regular.tint(Theme.Palette.glassTint).interactive(isInteractive), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.25)))
                .shadow(
                    color: .black.opacity(hasShadow ? 0.25 : 0), radius: Theme.Space.large,
                    y: Theme.Space.small)
        }
    }
}

extension EnvironmentValues {
    /// Glass can't be drawn into a picture. Pictures of the tests show the look for Reduce Transparency instead.
    @Entry var hasSolidGlass = false
}

/// Lets neighbouring pieces of glass be drawn together.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}
