import AVFoundation
import SwiftUI

/// Design v4 C: one person's story, full screen, then back to where it was opened. The player's sibling (black, the
/// same glass buttons, close at the top left, swipe down or up to leave), with one bar per item on top and a reply
/// field and a heart at the bottom. There is no next person and no tray.
///
/// What Instagram is asked: one read when it opens (after the notice, the first time ever), nothing by itself after
/// a failure, "seen" for an item as soon as it shows, as in Instagram's app, and what the heart and the field send. All of it goes through the engine's rules (`AppModel.loadStory` and its neighbours).
struct StoryViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    let target: Story.Target

    /// "View Story" has been said once (ever): until then the notice shows and nothing is fetched.
    @State private var noticed = Story.noticeShown
    /// Each "Try Again" is one more read.
    @State private var attempt = 0
    @State private var load: Story.Load?
    @State private var index = 0
    /// Items that count as seen: Instagram's when the story was read, then each one shown, liked or replied to. Their
    /// bars fill; one skipped before it loaded stays dim.
    @State private var counted: Set<String> = []
    @State private var liked: [String: Bool] = [:]
    @State private var media: [String: Media] = [:]
    @State private var fetches: [String: Task<Void, Never>] = [:]
    /// How long the photo on screen has shown (seconds).
    @State private var elapsed: Double = 0
    @State private var playback = StoryPlayback()
    @State private var userPaused = false
    @State private var holding = false
    @State private var dragging = false
    @State private var drag: CGFloat = 0
    @State private var holdTimer: Task<Void, Never>?
    @GestureState private var touching = false
    @State private var draft = ""
    @FocusState private var replying: Bool
    @State private var reply: Reply?
    @State private var hearts = 0
    @AccessibilityFocusState private var noticeFocused: Bool

    private enum Media {
        case loading
        case photo(UIImage)
        case video(URL)
        case failed
    }

    private struct Reply: Equatable {
        enum State { case sending, sent, failed }
        var id = UUID()
        var text: String
        var item: Story.Item
        var state = State.sending
    }

    private static let dismissDistance: CGFloat = 120

    private var room: Room? { model.room(target.room) }
    private var name: String { room?.displayName(of: target.user, profile: model.profiles[target.user]) ?? "" }
    private var first: String { Story.firstName(name) }
    private var identity: AccountIdentity? { room?.bridge?.receiver.flatMap { model.identities[$0] } }
    private var login: BridgeAPI.Login? { room?.bridge?.receiver.flatMap { id in model.accounts.first { $0.id == id } } }
    /// The account, named only when there's another to tell it from.
    private var account: AccountIdentity? { model.storyAccount(of: room) }

    private var reel: Story.Reel? { if case .reel(let reel) = load { reel } else { nil } }
    private var item: Story.Item? { reel.flatMap { $0.items.indices.contains(index) ? $0.items[index] : nil } }
    private var isLiked: Bool { item.map { liked[$0.id] ?? $0.liked } ?? false }
    /// Nothing moves on by itself for someone who can't race it.
    private var assisted: Bool { voiceOver || switchControl }
    private var isReady: Bool {
        guard let item else { return false }
        switch media[item.id] {
        case .photo: return true
        case .video: return !playback.failed
        default: return false
        }
    }
    private var isPaused: Bool { userPaused || holding || dragging || replying || scenePhase != .active }

    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(abs(drag) / 500, 0.6)).ignoresSafeArea()
            Group {
                stage
                if !noticed {
                    notice
                } else if let failure = load.flatMap({ Story.failure($0, name: name) }) {
                    message(failure.title, failure.body) {
                        if failure.retry { Button { attempt += 1 } label: { Label("Try Again", systemImage: "arrow.clockwise").storyCapsule() } }
                        Button { close() } label: { Text("Close").storyCapsule() }
                    }
                } else if load == nil {
                    ProgressView().controlSize(.large).tint(.white).accessibilityLabel("Opening \(first)'s story")
                } else if let item, case .failed = media[item.id] ?? .loading {
                    cantPlay(item)
                } else if let item, playback.failed {
                    cantPlay(item)
                } else if item != nil, !isReady {
                    ProgressView().controlSize(.large).tint(.white)
                }
                chrome.opacity(holding ? 0 : 1).animation(.easeOut(duration: 0.15), value: holding)
            }
            .offset(y: drag)
            shortcuts
        }
        .foregroundStyle(.white)
        .tint(.white)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .presentationBackground(.clear)  // what's under it shows through while dragging
        .sensoryFeedback(.impact(weight: .light), trigger: hearts)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: abs(drag) > Self.dismissDistance) { _, past in past }
        .task(id: "\(noticed) \(attempt)") { await open() }
        .task(id: item?.id) { await show() }
        .task(id: "\(item?.id ?? "") \(isReady) \(scenePhase == .active)") { await countWhenShown() }
        .task { await tick() }
        .onChange(of: isPaused) { _, paused in playback.setPaused(paused) }
        // A touch the system took never ends the gesture: nothing stays held. A turn later, after `onEnded` has read
        // what the touch was.
        .onChange(of: touching) { _, down in if !down { Task { touchEnded() } } }
        .onDisappear { playback.stop() }
    }

    // MARK: The story

    /// The photo or video, edge to edge, under everything; it takes the touches that aren't a control's.
    private var stage: some View {
        GeometryReader { geometry in
            ZStack {
                if let item {
                    switch media[item.id] {
                    case .photo(let image):
                        Image(uiImage: image).resizable().scaledToFit()
                    case .video:
                        PlayerLayer(player: playback.player)
                    default:
                        if let preview = item.preview { MXCThumbnail(mxc: preview, pixels: 720, placeholder: .black).scaledToFit() }
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(.rect)
            .gesture(touch(width: geometry.size.width))
            .accessibilityElement()
            .accessibilityLabel(item.map { Story.spokenItem(name: name, item: $0, index: index, count: reel?.items.count ?? 0, now: .now) }
                                ?? "\(name)'s story")
            .accessibilityAddTraits(.isImage)
            .accessibilityAction(named: "Next") { next() }
            .accessibilityAction(named: "Previous") { previous() }
            .accessibilityAction(.magicTap) { userPaused.toggle() }
            .accessibilityAction(.escape) { close() }
            .accessibilityIdentifier("story.item")
        }
        .ignoresSafeArea()
    }

    /// Bars, who and when on top; the reply field and the heart at the bottom. Hidden while a finger holds the story.
    private var chrome: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                bars
                header
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .background(LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false))
            Spacer(minLength: 0)
            if assisted, reel != nil, noticed { stepButtons.padding(.bottom, 14) }
            bottom
                .padding(.horizontal, 12)
                .padding(.top, 30)
                .padding(.bottom, 8)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false))
        }
    }

    /// One bar per item (one dim bar until the story arrives). Under Reduce Motion the running bar is drawn full.
    private var bars: some View {
        let items = reel?.items ?? []
        let progress = reduceMotion ? 1 : item?.isVideo == true ? playback.progress : elapsed / Story.photoSeconds
        return HStack(spacing: 4) {
            ForEach(0..<max(items.count, 1), id: \.self) { i in
                let fill = items.isEmpty ? 0 : Story.barFill(index: i, current: index, progress: progress, counted: counted.contains(items[i].id))
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.38))
                        Capsule().fill(.white).frame(width: geometry.size.width * fill)
                    }
                }
                .frame(height: 2.5)
            }
        }
        .accessibilityHidden(true)  // the item's own label says "2 of 4"
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button("Close", systemImage: "xmark") { close() }
                .labelStyle(.iconOnly).font(.title3.weight(.semibold))
                .frame(width: 44, height: 44).mediaGlass(in: .circle, interactive: true)
                .accessibilityIdentifier("story.close")
            HStack(spacing: 8) {
                MXCImage(mxc: room?.avatarURL(of: target.user, profile: model.profiles[target.user]), size: 32, initial: name)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let item {
                    Text("· \(Story.age(item.ts, now: .now))\(replying ? " · Paused" : "")").font(.subheadline).foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1).layoutPriority(1)
                    if item.closeFriends {  // only the star: no words, nothing on the bars
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(StoryColor.closeFriendsOnBlack)
                            .frame(width: 17, height: 17).background(.black, in: .circle)
                    }
                }
            }
            .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
            .accessibilityHidden(true)  // the item says who and when
            Spacer(minLength: 0)
            if item?.isVideo == true {
                Button(playback.isMuted ? "Unmute" : "Mute", systemImage: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                    playback.isMuted.toggle()
                }
                .labelStyle(.iconOnly).font(.body.weight(.semibold))
                .frame(width: 44, height: 44).mediaGlass(in: .circle, interactive: true)
            }
        }
    }

    /// Previous, Pause, Next as real buttons, for VoiceOver and Switch Control (design v4 S4).
    private var stepButtons: some View {
        HStack(spacing: 18) {
            Button("Previous", systemImage: "chevron.left") { previous() }
            Button(userPaused ? "Play" : "Pause", systemImage: userPaused ? "play.fill" : "pause.fill") { userPaused.toggle() }
            Button("Next", systemImage: "chevron.right") { next() }
        }
        .labelStyle(.iconOnly).font(.body.weight(.semibold))
        .buttonStyle(StepButton())
    }

    private struct StepButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.frame(width: 48, height: 48).mediaGlass(in: .circle, interactive: true)
        }
    }

    /// The arrow keys, space and Escape, for a keyboard. Not drawn.
    private var shortcuts: some View {
        Group {
            Button("Previous") { previous() }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { next() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Pause") { userPaused.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("Close") { close() }.keyboardShortcut(.cancelAction)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Reply and like

    @ViewBuilder private var bottom: some View {
        let canReply = item?.canReply == true && reel?.replyRoom != nil
        VStack(alignment: .leading, spacing: 8) {
            if let reply { sent(reply).frame(maxWidth: .infinity, alignment: .trailing) }
            if replying, let account {
                HStack(spacing: 6) {
                    AccountMark(identity: account, size: 16)
                    Text("Replying as \(Text(account.name).fontWeight(.semibold))").font(.footnote)
                }
                .padding(.leading, 7).padding(.trailing, 12).frame(height: 30)
                .mediaGlass(in: .capsule)
                .accessibilityHidden(true)  // the field's label says it
            }
            HStack(spacing: 10) {
                if noticed, canReply {
                    field
                } else if noticed, account != nil || repliesOff {
                    viewingAs
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
                if reel != nil, noticed, !replying { heart }
            }
        }
    }

    /// With two or more accounts the field is also the account's cue: its picture, mark and name are in it at all
    /// times. With one account nothing names it.
    private var field: some View {
        HStack(spacing: 9) {
            if account != nil {
                AccountAvatar(identity: identity, avatarURL: login?.profile?.avatar, initial: login?.displayName ?? "", size: 28)
                    .environment(\.markRing, .white)
            }
            TextField("", text: $draft, prompt: prompt)
                .focused($replying)
                .submitLabel(.send)
                .onSubmit(send)
                .accessibilityLabel("Reply to \(first)'s story" + (account.map { ", sending as \($0.name)" } ?? ""))
                .accessibilityIdentifier("story.reply")
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(identity?.color.fill ?? Color(.systemGray), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send reply" + (account.map { " as \($0.name)" } ?? ""))
                .accessibilityIdentifier("story.send")
            }
        }
        .padding(.leading, account == nil ? 18 : 10)
        .padding(.trailing, 8)
        .frame(minHeight: 48)
        .mediaGlass(in: .capsule)
    }

    private var prompt: Text {
        let text = account.map { Text("Reply as \(Text($0.name).fontWeight(.semibold).foregroundStyle(.white))") } ?? Text("Reply to \(first)…")
        return text.foregroundStyle(.white.opacity(0.82))
    }

    private var repliesOff: Bool { item.map { !$0.canReply } ?? false }

    /// Where there's no field: the account (two or more), and why when replies are off. Not shown when there's
    /// nothing to say (one account, and replies aren't off).
    private var viewingAs: some View {
        let note = repliesOff ? "\(first) turned off replies" : nil
        return HStack(spacing: 9) {
            if account != nil {
                AccountAvatar(identity: identity, avatarURL: login?.profile?.avatar, initial: login?.displayName ?? "", size: 28)
                    .environment(\.markRing, .white)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let account { Text("Viewing as \(Text(account.name).fontWeight(.semibold))").font(.subheadline) }
                if let note { Text(note).font(account == nil ? .subheadline : .caption).foregroundStyle(.white.opacity(account == nil ? 1 : 0.78)) }
            }
            .lineLimit(1)
        }
        .padding(.leading, account == nil ? 18 : 10)
        .padding(.trailing, 16)
        .frame(minHeight: 48)
        .mediaGlass(in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("story.viewingAs")
    }

    /// Plain ink: a white outline on dark glass, or a black heart on a white disc. Two differences, neither a colour.
    private var heart: some View {
        let on = isLiked
        return Button { like(!on) } label: {
            Image(systemName: on ? "heart.fill" : "heart").font(.system(size: 23, weight: .medium))
                .foregroundStyle(on ? .black : .white)
                .frame(width: 48, height: 48)
                .background { if on { Circle().fill(.white).overlay(Circle().strokeBorder(.black.opacity(0.28), lineWidth: 1)) } }
                .mediaGlass(in: .circle, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Liked" : "Like")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Double-tap to remove your like." : "\(first) will see that \(account?.name ?? "you") liked this.")
        .accessibilityIdentifier("story.like")
    }

    /// Our reply for a moment, as our bubble: at 60% while it's on its way, gone two seconds after it's sent.
    private func sent(_ reply: Reply) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(reply.text).lineLimit(3)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(identity?.color.fill ?? Color(.systemGray), in: .rect(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                .opacity(reply.state == .sending ? 0.6 : 1)
            Group {
                switch reply.state {
                case .sending: Text("Sending…")
                case .sent: Label("Sent · it's in your chat with \(first)", systemImage: "checkmark")
                case .failed: Button { resend(reply) } label: { Label("Not sent. Tap to retry.", systemImage: "exclamationmark.circle.fill") }
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10).frame(minHeight: reply.state == .failed ? 44 : 26)
            .background(.black.opacity(0.66), in: .capsule)
            .accessibilityElement(children: .combine)  // one line for VoiceOver: the label and its glyph were two
            .accessibilityIdentifier("story.replyState")
        }
        .transition(.opacity)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let item else { return }
        draft = ""
        replying = false
        deliver(Reply(text: text, item: item))
    }

    private func resend(_ reply: Reply) { deliver(Reply(text: reply.text, item: reply.item)) }

    private func deliver(_ new: Reply) {
        guard let reel else { return }
        withAnimation(reduceMotion ? nil : .snappy) { reply = new }
        count(new.item)  // a reply means you looked, whatever the clock says
        Task {
            let ok = await model.replyToStory(new.text, item: new.item, reel: reel, of: target)
            guard reply?.id == new.id else { return }
            reply?.state = ok ? .sent : .failed
            AccessibilityNotification.Announcement(ok ? "Reply sent to \(first)." : "Reply not sent.").post()
            guard ok else { return }
            try? await Task.sleep(for: .seconds(2))
            if reply?.id == new.id { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { reply = nil } }
        }
    }

    /// The heart turns at once; if Instagram doesn't take it, it turns back.
    private func like(_ on: Bool) {
        guard let item else { return }
        liked[item.id] = on
        hearts += 1
        if on { count(item) }
        Task {
            if await !model.setStoryLiked(on, item: item, of: target) { liked[item.id] = !on }
        }
    }

    // MARK: The notice, and when it can't show

    /// Once ever, before anything is fetched: watching is visible, and as which account. "Not Now" doesn't use it up.
    private var notice: some View {
        let words = Story.notice(name: name, account: account.map { ($0.name, login?.profile?.username) })
        return VStack(spacing: 0) {
            AccountAvatar(identity: identity, avatarURL: login?.profile?.avatar, initial: login?.displayName ?? "", size: 64, showsMark: account != nil)
                .environment(\.markRing, Color(UIColor(rgb: 0x2C2C30)))
            Text(words.title).font(.title3.bold()).padding(.top, 16).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($noticeFocused)
            Text(Self.emphasizing(account?.name, in: words.body)).font(.subheadline).foregroundStyle(.white.opacity(0.78)).padding(.top, 8)
            VStack(spacing: 10) {
                Button {
                    Story.noticeShown = true
                    noticed = true
                } label: {
                    Text("View Story").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .background(identity?.color.fill ?? Color(.systemGray), in: .capsule)
                }
                .accessibilityIdentifier("story.view")
                Button { close() } label: {
                    Text("Not Now").font(.headline).frame(maxWidth: .infinity, minHeight: 48).background(.white.opacity(0.16), in: .capsule)
                }
                .accessibilityIdentifier("story.notNow")
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
            Text("You'll see this once.").font(.caption).foregroundStyle(.white.opacity(0.7)).padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 18)
        .background(Color(UIColor(rgb: 0x2C2C30)).opacity(0.94), in: .rect(cornerRadius: 32))
        .padding(.horizontal, 20)
        .frame(maxWidth: 440)
        .onAppear { noticeFocused = true }
        .accessibilityElement(children: .contain)  // or its identifier replaces the buttons' (CLAUDE.md)
        .accessibilityIdentifier("story.notice")
    }

    /// The account's name stands out in the notice: it's what the notice is there to say.
    private static func emphasizing(_ name: String?, in text: String) -> AttributedString {
        var out = AttributedString(text)
        if let name, let range = out.range(of: name) {
            out[range].font = .subheadline.weight(.semibold)
            out[range].foregroundColor = .white
        }
        return out
    }

    private func message(_ title: String, _ body: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.headline)
            Text(body).font(.footnote).foregroundStyle(.white.opacity(0.78)).frame(maxWidth: 280)
            HStack(spacing: 10) { buttons() }.buttonStyle(.plain).padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("story.message")
    }

    /// One item fails (a video that won't play): the others still work.
    private func cantPlay(_ item: Story.Item) -> some View {
        message("Couldn't play this one", "The rest of \(first)'s story still works.") {
            Button { Task { await retry(item) } } label: { Label("Try Again", systemImage: "arrow.clockwise").storyCapsule() }
            Button { next() } label: { Text("Skip").storyCapsule() }
        }
    }

    // MARK: What happens, in order

    /// Opening asks Instagram once (after the notice, the first time). It starts on the first item Instagram doesn't
    /// have as seen, or on the first one if it has them all.
    private func open() async {
        guard noticed else { return }
        load = nil
        let result = await model.loadStory(target)
        guard !Task.isCancelled else { return }
        if case .reel(let reel) = result {
            index = min(max(reel.start, 0), max(reel.items.count - 1, 0))
            counted = Set(reel.items.filter(\.seen).map(\.id))
        }
        load = result
    }

    /// The item on screen: its file (downloaded once, then from the cache), and the next one's ahead of time unless
    /// Low Power Mode is on.
    private func show() async {
        elapsed = 0
        userPaused = false
        playback.stop()
        guard let item else { return }
        await fetch(item)
        guard !Task.isCancelled, self.item?.id == item.id else { return }
        if case .video(let file) = media[item.id] {
            playback.play(file, paused: isPaused, restsAtEnd: reduceMotion || assisted) { next() }
        }
        if let reel, reel.items.indices.contains(index + 1), !ProcessInfo.processInfo.isLowPowerModeEnabled {
            await fetch(reel.items[index + 1])
        }
    }

    /// One download per item, whoever asks (the item itself, or the one before it fetching ahead): a second caller
    /// waits for the first, so a video fetched ahead still starts when its turn comes.
    private func fetch(_ item: Story.Item) async {
        if let running = fetches[item.id] { return await running.value }
        switch media[item.id] {
        case .photo, .video: return
        default: break
        }
        media[item.id] = .loading
        let task = Task {
            guard let file = try? await model.media.file(item.url, mimetype: item.mimetype) else { return media[item.id] = .failed }
            if item.isVideo {
                media[item.id] = .video(file)
            } else if let image = UIImage(contentsOfFile: file.path()) {
                media[item.id] = .photo(image)
            } else {
                media[item.id] = .failed
            }
        }
        fetches[item.id] = task
        await task.value
        fetches[item.id] = nil
    }

    private func retry(_ item: Story.Item) async {
        media[item.id] = nil
        playback.stop()
        await fetch(item)
        if self.item?.id == item.id, case .video(let file) = media[item.id] {
            playback.play(file, paused: isPaused, restsAtEnd: reduceMotion || assisted) { next() }
        }
    }

    /// Seen as soon as the item shows, loaded (Instagram's app counts a view at once: a second's wait left a quick skip
    /// past the newest item new on both sides, 2026-12-11). Fetched ahead, behind the notice or a failure isn't shown.
    private func countWhenShown() async {
        guard noticed, isReady, scenePhase == .active, let item else { return }
        count(item)
    }

    private func count(_ item: Story.Item) {
        guard counted.insert(item.id).inserted else { return }
        model.storySeen(item, of: target, last: item.id == reel?.items.last?.id)
    }

    /// A photo's five seconds, then the next item. Under Reduce Motion, VoiceOver or Switch Control a photo waits for
    /// a tap; in Low Power Mode the bar steps a few times a second.
    private func tick() async {
        var last = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: ProcessInfo.processInfo.isLowPowerModeEnabled ? .milliseconds(250) : .milliseconds(33))
            let now = ContinuousClock.now
            let step = Double((now - last).components.attoseconds) / 1e18 + Double((now - last).components.seconds)
            last = now
            guard let item, !item.isVideo, isReady, !isPaused, !reduceMotion, !assisted else { continue }
            elapsed += step
            if elapsed >= Story.photoSeconds { next() }
        }
    }

    /// After the last item the viewer closes back to where it was opened. It never moves on to another person.
    private func next() {
        guard let reel else { return }
        if index + 1 < reel.items.count { index += 1 } else { close() }
    }

    /// On the first item: starts it again.
    private func previous() {
        if index > 0 { index -= 1 } else {
            elapsed = 0
            playback.restart()
        }
    }

    private func close(direction: CGFloat = 1) {
        replying = false
        guard !reduceMotion else { return dismiss() }
        withAnimation(.easeOut(duration: 0.2)) { drag = direction * 1000 } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dismiss() }
        }
    }

    // MARK: Touch (design v4 S3)

    /// Left third: previous. Right two thirds: next. Hold: pause, and everything but the story hides. Swipe down or
    /// up: close. No double-tap: two quick taps are two skips. One gesture, so none of them waits for another.
    private func touch(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { value in
                if holdTimer == nil, !holding, !dragging {
                    holdTimer = Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        if !Task.isCancelled, !dragging { holding = true }
                    }
                }
                let moved = value.translation
                if !holding, !dragging, abs(moved.height) > 20, abs(moved.height) > abs(moved.width) {
                    dragging = true
                    holdTimer?.cancel()
                }
                if dragging { drag = moved.height }
            }
            .onEnded { value in
                let (wasHolding, wasDragging) = (holding, dragging)
                touchEnded()
                if wasDragging {
                    let moved = abs(value.predictedEndTranslation.height) > 400 ? value.predictedEndTranslation.height : value.translation.height
                    if abs(moved) > Self.dismissDistance { close(direction: moved > 0 ? 1 : -1) } else { withAnimation(.snappy) { drag = 0 } }
                } else if !wasHolding, abs(value.translation.width) < 20, abs(value.translation.height) < 20 {
                    if replying { replying = false } else if !noticed || reel == nil { return } else if value.startLocation.x < width / 3 { previous() } else { next() }
                }
            }
    }

    private func touchEnded() {
        holdTimer?.cancel()
        holdTimer = nil
        holding = false
        if dragging, abs(drag) <= Self.dismissDistance { withAnimation(.snappy) { drag = 0 } }
        dragging = false
    }
}

private extension View {
    /// The viewer's buttons on black: glass capsules, 44 pt tall.
    func storyCapsule() -> some View {
        font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44).mediaGlass(in: .capsule, interactive: true)
    }
}

/// A story's video: it plays once, with sound, for its length, then the next item (or it rests on its last frame when
/// nothing should move on by itself). From the downloaded file, like the player.
@Observable
final class StoryPlayback {
    nonisolated deinit {}  // not isolated: iOS 18 can abort in an isolated one (CLAUDE.md, "isolated deinit")
    let player = AVPlayer()
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var failed = false
    var isMuted = false { didSet { player.isMuted = isMuted } }
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var finished = false

    var progress: Double { duration > 0 ? min(elapsed / duration, 1) : 0 }

    func play(_ file: URL, paused: Bool, restsAtEnd: Bool, onEnd: @escaping @MainActor () -> Void) {
        stop()
        #if DEBUG
        if DebugFixtures.playerFails {
            failed = true
            return
        }
        #endif
        VoicePlayback.activateAudioSession()
        let item = AVPlayerItem(url: file)
        player.replaceCurrentItem(with: item)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let length = self.player.currentItem?.duration, length.isNumeric { self.duration = length.seconds }
                self.elapsed = time.seconds
            }
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.finished = true
                    if !restsAtEnd { onEnd() }
                }
            },
            // AVFoundation drops an item it can't render (the simulator without an audio output) with no error on the
            // player: this is the only signal (CLAUDE.md).
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stop()
                    self?.failed = true
                }
            },
        ]
        self.paused = paused
        if !paused { player.play() }
        Task {
            if (try? await AVURLAsset(url: file).load(.isPlayable)) != true, player.currentItem === item { failed = true }
        }
    }

    func setPaused(_ paused: Bool) {
        self.paused = paused
        guard player.currentItem != nil, !finished else { return }
        if paused { player.pause() } else { player.play() }
    }

    func restart() {
        guard player.currentItem != nil else { return }
        finished = false
        elapsed = 0
        player.seek(to: .zero)
        if !paused { player.play() }
    }

    func stop() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        observers.forEach(NotificationCenter.default.removeObserver)
        (timeObserver, observers) = (nil, [])
        player.replaceCurrentItem(with: nil)
        (elapsed, duration, failed, finished) = (0, 0, false, false)
    }
}
