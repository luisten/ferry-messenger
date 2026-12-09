import SwiftUI

// MARK: - The ring (design v4 A)

extension View {
    /// A story's ring around a round picture of `size` points, drawn outside its frame (so nothing moves when a
    /// story goes up): solid ink for new, thin grey for seen, and for close friends the new ring with a green star
    /// on a disc of the surface's colour at the top right, where it mirrors the account's mark.
    func storyRing(_ ring: Story.Ring?, size: CGFloat) -> some View { modifier(StoryRing(ring: ring, size: size)) }
}

private struct StoryRing: ViewModifier {
    @Environment(\.markRing) private var surface
    let ring: Story.Ring?
    let size: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            if let ring {
                let metrics = Story.Metrics(size: size)
                let line = ring == .seen ? metrics.seenLine : metrics.line
                Circle().strokeBorder(ring == .seen ? Color.inkSecondary : Color.primary, lineWidth: line).padding(-(metrics.gap + line))
                if ring == .closeFriends {
                    Image(systemName: "star.fill").resizable().scaledToFit()
                        .foregroundStyle(StoryColor.closeFriends)
                        .frame(width: metrics.star * 0.78, height: metrics.star * 0.78)
                        .frame(width: metrics.star, height: metrics.star)
                        .background(surface, in: .circle)
                        .position(x: size * 0.84, y: size * 0.16)
                }
            }
        }
        .accessibilityHidden(true)  // said in words by whatever carries the picture
    }
}

// MARK: - The tap (design v4 B)

/// Whose story the nearest `storyHost` shows: setting `target` opens the viewer. An object, so the views that open
/// stories don't re-render when one opens.
@Observable
final class StoryPresenter {
    nonisolated deinit {}  // not isolated: iOS 18 can abort in an isolated one (CLAUDE.md, "isolated deinit")
    var target: Story.Target?
}

extension View {
    /// Presents the story viewer over this view for everything inside it that opens a story.
    func storyHost() -> some View { modifier(StoryHost()) }
}

private struct StoryHost: ViewModifier {
    @State private var presenter = StoryPresenter()

    func body(content: Content) -> some View {
        @Bindable var presenter = presenter
        content
            .environment(presenter)
            .fullScreenCover(item: $presenter.target) { StoryViewer(target: $0) }
    }
}

/// A ringed picture as a button that opens the story: only the picture dims while pressed, and sliding off before
/// lifting opens nothing. `label` is the picture with its ring.
struct StoryButton<Label: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(StoryPresenter.self) private var presenter: StoryPresenter?
    let target: Story.Target
    let ring: Story.Ring
    /// Whose story.
    let name: String
    @ViewBuilder var label: Label

    var body: some View {
        Button { presenter?.target = target } label: { label }
            .buttonStyle(Press())
            .accessibilityLabel("\(name)'s story, \(ring.state)")
            .accessibilityHint(Story.openHint(name: name, account: model.storyAccount(of: model.room(target.room))?.name))
            .accessibilityIdentifier("story.open")
    }

    private struct Press: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.45 : 1).contentShape(.circle)
        }
    }
}
