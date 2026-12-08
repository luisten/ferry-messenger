import SwiftUI

// iOS 26's Liquid Glass where it exists, iOS 18's stock look before it (the app runs on iOS 18 and later, the
// user's call 2026-12-08: plain frosted, nothing drawn to imitate glass). On iOS 26 each helper is exactly the call it
// stands for; before that it's the system's regular material for a surface, `.bordered` / `.borderedProminent` for a
// button, and a `safeAreaInset` on the bar material for a bar. Use these, never the iOS 26 calls directly: the
// compiler only stops an iOS 26 call that isn't behind `#available`, and no simulator here runs iOS 18 to see it.

extension View {
    /// `glassEffect(.regular, in:)`, interactive or not.
    @ViewBuilder func glassSurface(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// `.buttonStyle(.glassProminent)`; like `.borderedProminent` it draws the label white: add `labelOnTint()`.
    @ViewBuilder func glassProminentButtonStyle() -> some View {
        if #available(iOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    /// `.buttonStyle(.glass)`.
    @ViewBuilder func glassButtonStyle() -> some View {
        if #available(iOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }

    /// `safeAreaBar(edge:)`: what scrolls under it gets the scroll edge effect. Before iOS 26 the bar material
    /// sits behind it instead, as its own layer: `.background(.bar)` makes the content vibrant, and the inbox's
    /// selected chip (filled `.primary`) came out grey under white text on iOS 18.6 (2026-12-08).
    @ViewBuilder func glassBar(edge: VerticalEdge, @ViewBuilder content: () -> some View) -> some View {
        let content = content()
        if #available(iOS 26, *) {
            safeAreaBar(edge: edge) { content }
        } else {
            safeAreaInset(edge: edge) { content.background { Rectangle().fill(.bar).ignoresSafeArea() } }
        }
    }

    /// `scrollEdgeEffectStyle(.hard, for:)`. Before iOS 26 the navigation bar's own material does it.
    @ViewBuilder func hardScrollEdge(for edges: Edge.Set) -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.hard, for: edges) } else { self }
    }

    /// `navigationSubtitle(_:)`. iOS 18's navigation bar has none, so there it's left out: the title and the scope
    /// chips still say where you are.
    @ViewBuilder func navigationSubtitleIfSupported(_ subtitle: String) -> some View {
        if #available(iOS 26, *) { navigationSubtitle(subtitle) } else { self }
    }
}

extension ToolbarContent {
    /// `sharedBackgroundVisibility(.hidden)`, for an item that draws its own glass. Before iOS 26 toolbar items
    /// have no shared background to hide.
    @ToolbarContentBuilder func ownBackground() -> some ToolbarContent {
        if #available(iOS 26, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}
