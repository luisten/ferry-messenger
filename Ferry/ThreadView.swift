import PhotosUI
import SwiftUI

/// T1 Thread (DESIGN §5 T1, §6): one chat, locked to the account it belongs to. The timeline is
/// `Timeline.reduce(room)`; actions go through `AppModel` and come back through /sync.
struct ThreadView: View {
    @Environment(AppModel.self) private var model
    @Environment(StoryPresenter.self) private var presenter: StoryPresenter?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let roomID: String
    @Binding var path: [InboxRoute]

    /// The composer's state lives in `AppModel.composers`, so leaving the chat keeps it (and a photo still being
    /// prepared lands there after the chat is gone).
    private var composer: ComposerDraft {
        get { model.composers[roomID] ?? ComposerDraft() }
        nonmutating set {
            var draft = newValue
            if draft.preview != composer.preview { draft.changed = Int64(Date.now.timeIntervalSince1970 * 1000) }
            model.composers[roomID] = draft.isEmpty ? nil : draft
        }
    }
    private var draft: String {
        get { composer.text }
        nonmutating set { composer.text = newValue }
    }
    private var replyingTo: Message? {
        get { composer.replyingTo }
        nonmutating set { composer.replyingTo = newValue }
    }
    private var editing: Message? {
        get { composer.editing }
        nonmutating set { composer.editing = newValue }
    }
    @State private var unsending: Message?
    @State private var highlighted: String?
    @State private var viewer: MediaViewerItem?
    @State private var sharing: SharedFiles?
    /// T2 "Reply instead": the composer replaces the request bar, with the "replying accepts" note.
    private var replyingInstead: Bool {
        get { composer.replyingInstead }
        nonmutating set { composer.replyingInstead = newValue }
    }
    @State private var confirmingDelete = false
    @State private var relogin: ReloginTarget?
    @State private var accepted = 0
    /// Haptic triggers (DESIGN §10): a message sent, a reaction sent.
    @State private var sent = 0
    @State private var reacted = 0
    @State private var menuOpened = 0
    /// What a `MessageSheet` row does once the sheet is gone (Reply focuses the composer, Unsend confirms).
    @State private var afterSheet: (() -> Void)?
    /// The composer's `+`: what the picker returned, then the photo or video being prepared or ready to send.
    @State private var photoItems: [PhotosPickerItem] = []
    private var attachments: [ComposerItem] {
        get { composer.attachments }
        nonmutating set { composer.attachments = newValue }
    }
    private var preparing: [UUID: Task<Void, Never>] {
        get { composer.preparing }
        nonmutating set { composer.preparing = newValue }
    }
    /// The thread stays on its newest message until the user scrolls away from it (see the re-pin below). A plain
    /// object, not state: nothing on screen depends on it, and the geometry action reads it mid-layout.
    @State private var pin = BottomPin()
    /// The thread is invisible until the bottom pin has landed after the push (`revealWhenSettled`).
    @State private var revealed = false
    /// The jump-to-newest button (`updateJump`), and the newest message's time when it appeared: what's newer is its
    /// count.
    @State private var jumpShown = false
    @State private var jumpSince: Int64?
    /// How far we'd read when the chat opened unread (our `m.read`, ms), taken once before our "Seen" moves it: the
    /// "New messages" line goes after it (`Timeline.layout`).
    @State private var unreadAfter: Int64?
    @State private var opened = false
    /// While an older page loads, the thread shows from the row that was first: the page waits above it until the user's
    /// scroll has ended, then appears with the scroll that keeps what they're reading in place (`showOlder`).
    @State private var shownFrom: String?
    /// The floating day chip: the top row's time, shown while the user scrolls and for a second after (`dayShown`).
    @State private var topDay: Int64?
    /// The top row starts its day: its own chip is there, so the floating copy stays away (no two "Today"s).
    @State private var topStartsDay = false
    @State private var dayShown = false
    @State private var scrollIdle = true
    @State private var sheet: ThreadSheet?
    @FocusState private var composerFocused: Bool

    var body: some View {
        if let room = model.room(roomID) {
            thread(room)
        } else {
            ContentUnavailableView("Chat not found", systemImage: "text.bubble")
        }
    }

    private func thread(_ room: Room) -> some View {
        let me = model.me
        let identity = room.bridge?.receiver.flatMap { model.identities[$0] }
        // The account's label (a mark with a name) tells accounts apart: with one account there's none (DESIGN §3.6
        // rule 6). The account's colour stays.
        let label = model.hasSeveralAccounts ? identity : nil
        let login = room.bridge?.receiver.flatMap { id in model.accounts.first { $0.id == id } }
        let messages = Timeline.reduce(room, me: me)
        let lastOwn = messages.last { $0.isOwn && !$0.kind.isChatEvent }?.id
        let typing = room.typing.contains { $0 != me }
        let profiles = model.profiles
        let name = { (user: String) in Self.firstName(user, in: room, me: me, profile: profiles[user]) }
        // Groups label who wrote what (DESIGN §6.1); a missing room type means a group.
        let isGroup = room.bridge?.roomType == .group
        let member = { (user: String) in
            (name: room.displayName(of: user, profile: profiles[user]), avatarURL: room.avatarURL(of: user, profile: profiles[user]))
        }
        let actions = actions(room)
        // Laid out without the waiting page, or the first row's spacing and time label would change under the user.
        let shown = shownFrom.flatMap { id in messages.firstIndex { $0.id == id } }.map { Array(messages[$0...]) } ?? messages
        let rows = Timeline.layout(shown, isGroup: isGroup, unreadAfter: unreadAfter)
        // Held at the top: the last message read, then the "New messages" line, for context (the user's call, 2026-10-21).
        let lineIndex = rows.firstIndex(where: \.startsUnread)
        let unreadLine = lineIndex.map { rows[max($0 - 1, 0)].id }
        let context = lineIndex.flatMap { $0 > 0 ? rows[$0 - 1].id : nil }
        let newBelow = jumpSince.map { Timeline.newCount(messages, after: $0) } ?? 0
        let seen = isGroup ? messages.first { !$0.seenBy.isEmpty } : nil
        // Everyone but us and its sender: "Seen by everyone".
        let seenLine = seen.flatMap { seen in
            Timeline.seenByLine(seen.seenBy.map(name), everyone: seen.seenBy.count >= Inbox.memberCount(of: room) - (seen.isOwn ? 1 : 2))
        }

        return ScrollViewReader { proxy in
            ScrollView {
                // A chat shorter than the screen fills it, its messages at the bottom by layout. Left to the scroll view's
                // own bottom alignment, a new chat opened with its profile and message under the composer, and the
                // keyboard covered the newest message (2026-11-01).
                ZStack(alignment: .bottom) {
                    Color.clear.containerRelativeFrame(.vertical)
                    LazyVStack(spacing: 0) {
                        top(room, identity: identity, isEmpty: messages.isEmpty)
                        ForEach(rows) { row in
                            MessageRow(row: row, me: me, identity: identity, name: name, member: member, showsStatus: row.id == lastOwn,
                                       seenLine: row.id == seen?.id ? seenLine : nil, isGroup: isGroup,
                                       story: { model.storyRing(of: $0, in: room) }, highlighted: highlighted == row.id, actions: actions)
                                .padding(.top, row.spacing)
                                .background(highlighted == row.id ? Color.secondary.opacity(0.15) : .clear)
                                .id(row.id)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pin.heights[row.id] = $0 }
                                // New messages rise into place; under Reduce Motion they fade in (DESIGN §9).
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                        if typing { TypingBubble().padding(.top, 10).padding(.leading, isGroup ? MessageRow.groupIndent : 0) }
                        // The list's bottom margin, so a scroll to the end shows it: as a 1 pt marker above an 8 pt padding,
                        // the newest message sat flush on the composer after every open (QA 2026-10-20).
                        Color.clear.frame(height: Self.bottomMargin).id(Self.bottom)
                    }
                    .scrollTargetLayout()  // for the floating day chip's top row; no scroll target behaviour
                    .environment(\.autoplaysGIFs, !Inbox.isRequest(room))
                    .padding(.horizontal, 12)
                    // Only the newest message animates. An older page (loaded on every open while the top spinner shows)
                    // bounced the whole thread when it arrived just after the push.
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : .bouncy(duration: 0.45, extraBounce: 0.05), value: messages.last?.id)
                }
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)  // meant for prepends; at the end the re-pin below does it
            // Photos and our coloured bubbles don't show through behind the header's capsule.
            .hardScrollEdge(for: .top)
            .scrollDismissesKeyboard(.interactively)
            // The anchors above don't follow the keyboard or rows that grow after their first layout, and a
            // push (every first open after launch, some reopens) jumps to the top when the navigation bar and composer
            // insets arrive (FOLLOWUPS #17). So until the user scrolls away from the newest message, every size change pins it
            // again. Whether they have is decided when their scrolling stops: the action's `old` can already be the
            // jumped one.
            .onScrollTargetVisibilityChange(idType: String.self) { visible in
                let order = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
                // The day's start, not the row's time: state that changes only at a day, not with every row that
                // scrolls past (each change re-rendered the whole thread mid-scroll, 2026-11-12).
                let top = visible.compactMap { order[$0] }.min()
                let day = top.map { Int64(Calendar.current.startOfDay(for: rows[$0].message.date).timeIntervalSince1970 * 1000) }
                if day != topDay { topDay = day }
                if let top, rows[top].startsDay != topStartsDay { topStartsDay = rows[top].startsDay }
            }
            .onScrollPhaseChange { old, phase, context in
                guard phase != old else { return }  // the first call, on appearing, is idle → idle
                scrollIdle = phase == .idle
                if [.tracking, .interacting, .decelerating].contains(phase) { dayShown = true }  // the user's, not ours
                if phase == .tracking || phase == .interacting {
                    revealed = true
                    pin.holdsLine = false
                    pin.jumping = false
                }
                // The jump button's scroll ended: still the end, wherever the animation stopped.
                if pin.jumping, phase == .idle {
                    pin.jumping = false
                    if ScrollEdge(context.geometry).distanceFromEnd > 20 {
                        proxy.scrollTo(Self.bottom, anchor: .bottom)
                        return
                    }
                }
                pin.scrolling = phase != .idle
                pin.followsEnd = phase == .idle && ScrollEdge(context.geometry).distanceFromEnd < 60
                if phase == .idle, shown.count < messages.count { showOlder(rows) }
                if phase == .idle { updateJump(ScrollEdge(context.geometry), atRest: true) }
            }
            .onScrollGeometryChange(for: ScrollEdge.self) { ScrollEdge($0) } action: { _, new in
                // Changed since the last call, not since the action's `old`: on iOS 27.2 that is often a value SwiftUI
                // never reported, already the new size, so the insets' arrival looked like no change and the "New
                // messages" line was never scrolled to (FOLLOWUPS #64).
                let old = pin.edge
                pin.edge = new
                // The older page `showOlder` let in is laid out now: the scroll that keeps the user's place (made before
                // the layout, it found the row already there).
                if let (id, anchor) = pin.restore, new.content != old?.content {
                    pin.restore = nil
                    proxy.scrollTo(id, anchor: anchor)
                }
                // A chat that opened unread holds its "New messages" line at the top instead, until the user scrolls;
                // when what's new fits, the line can't reach the top and this lands on the end anyway.
                let line = pin.holdsLine ? unreadLine : nil
                if !revealed {
                    revealWhenSettled(new, onLine: line != nil, context: context.flatMap { pin.heights[$0] } ?? 0,
                                      unread: lineIndex.map { rows[$0...].map(\.id) } ?? [], proxy: proxy)
                }
                updateJump(new, atRest: false)
                guard line != nil || pin.followsEnd, new.container != old?.container || new.content != old?.content else { return }
                let (target, anchor) = line.map { ($0, UnitPoint.top) } ?? (Self.bottom, .bottom)
                proxy.scrollTo(target, anchor: anchor)
                // Mid-push the scroll view can drop a scroll made in the same update (FOLLOWUPS #17): repeat it after, unless the
                // user has moved on meanwhile: a repeat back to the line ran after a tap on the jump button and undid it.
                Task { if line != nil ? pin.holdsLine : pin.followsEnd { proxy.scrollTo(target, anchor: anchor) } }
            }
            .overlay(alignment: .top) {  // under the header, as WhatsApp's
                if dayShown, !topStartsDay, let topDay {
                    DayChip(ts: topDay, floating: true).padding(.top, 8).allowsHitTesting(false).transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: dayShown && !topStartsDay)
            .task(id: scrollIdle) {  // gone a second after the scroll stops
                guard scrollIdle, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                dayShown = false
            }
            .overlay(alignment: .bottomTrailing) {  // above the composer (its inset) and the keyboard
                VStack {
                    if jumpShown {
                        Button {
                            pin.holdsLine = false
                            pin.followsEnd = true  // where the scroll below ends doesn't decide this (`jumping`)
                            pin.jumping = !reduceMotion  // unanimated, no phase change would end it
                            jumpShown = false
                            jumpSince = nil
                            withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.down").font(.body.weight(.semibold))
                                if newBelow > 0 {
                                    Text(newBelow > 99 ? "99+" : "\(newBelow)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                }
                            }
                            .foregroundStyle(Color.primary)  // chrome: never the account's colour, no red badge
                            .padding(.horizontal, newBelow > 0 ? 14 : 0)
                            .frame(minWidth: 44, minHeight: 44).contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassSurface(in: .capsule, interactive: true)  // a circle until there's a count
                        .accessibilityLabel("Jump to newest message")
                        .accessibilityValue(newBelow > 0 ? "\(newBelow) new message\(newBelow == 1 ? "" : "s")" : "")
                        .accessibilityIdentifier("thread.jump")
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .padding(.trailing, 12)
                .padding(.bottom, 8)
                .animation(.easeOut(duration: 0.2), value: jumpShown)
            }
            .opacity(revealed ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: revealed)
            .task {  // never left hidden
                try? await Task.sleep(for: .seconds(1))
                revealed = true
                if let edge = pin.edge { updateJump(edge, atRest: false) }
            }
            .onChange(of: messages.last?.id) { _, _ in
                // A send from here goes to the end. Ours from Instagram's app or website doesn't pull the user out of
                // what they're reading, as theirs doesn't.
                guard messages.last?.isLocalEcho == true else { return }
                pin.holdsLine = false
                pin.followsEnd = true
                withAnimation { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            .onChange(of: model.paginating.contains(roomID)) { _, loading in
                if loading { shownFrom = messages.first?.id } else if messages.first?.id == shownFrom { shownFrom = nil }  // nothing came
            }
            .onChange(of: messages.first?.id) { _, _ in
                // Mid-scroll (a fling bouncing off the top) a scroll made now is dropped: the page waits for it to end.
                if shown.count < messages.count, !pin.scrolling { showOlder(rows) }
            }
            .onChange(of: !attachments.isEmpty) { _, shown in
                // The bar grows the bottom inset. Added when the re-pin above never ran; not re-checked since.
                guard shown else { return }
                pin.holdsLine = false  // as a send does, or the next size change snaps back to the line
                pin.followsEnd = true
                Task {
                    try? await Task.sleep(for: .milliseconds(50))
                    withAnimation { proxy.scrollTo(Self.bottom, anchor: .bottom) }
                }
            }
            .onChange(of: highlighted) { _, id in
                guard let id else { return }
                pin.holdsLine = false
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                Task { try? await Task.sleep(for: .seconds(0.6)); highlighted = nil }
            }
        }
        .background(alignment: .top) { if let identity { AccountWash(identity: identity, height: 170) } }
        .safeAreaInset(edge: .bottom) {
            switch Inbox.threadBar(room, health: login?.health, replyingInstead: replyingInstead) {
            case .request:
                RequestBar(room: room, identity: label, handle: model.contactHandle(of: room), failure: Inbox.requestActionFailure(room),
                           accept: { accepted += 1; model.accept(room) },
                           delete: { confirmingDelete = true },
                           replyInstead: { replyingInstead = true; composerFocused = true })
            case .signedOut:
                RecoveryBar(name: identity?.name ?? login?.displayName ?? "This account") {
                    if let id = room.bridge?.receiver { relogin = ReloginTarget(id: id) }
                }
            case let bar:
                // No media while editing, or in a request (sending accepts it; "Reply instead" is text only).
                let media = bar == .composer && editing == nil
                Composer(draft: Binding { draft } set: { draft = $0 }, focused: $composerFocused, identity: identity, login: login,
                         replyingTo: replyingTo.map { (name($0.sender), $0.kind.media?.label ?? $0.body) },
                         isEditing: editing != nil, acceptsRequest: bar == .replyAccepts,
                         photoItems: media ? $photoItems : nil,
                         attachments: attachments, removeAttachment: removeAttachment,
                         paste: media ? { add($0.map(Self.pasted)) } : nil,
                         capture: media ? { add([Self.captured($0)]) } : nil,
                         send: { send(in: room) }, cancel: cancelMode,
                         typing: { model.setTyping($0 && editing == nil, in: room) },
                         sendVoice: media ? { sendVoice($0, in: room) } : nil,
                         stopPlayback: { model.voice.stop() })
            }
        }
        .sensoryFeedback(.success, trigger: accepted)
        .sensoryFeedback(.impact(weight: .light), trigger: sent)
        .sensoryFeedback(.impact(weight: .light), trigger: reacted)
        .sensoryFeedback(.impact(weight: .medium), trigger: menuOpened)
        .sensoryFeedback(trigger: messages.count { if case .failed = $0.status { true } else { false } }) { old, new in
            new > old ? .error : nil  // a send just failed (DESIGN §10)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                ThreadHeader(room: room, identity: label) { showInfo(room) }
                    .glassSurface(in: .capsule, interactive: true)
            }
            .ownBackground()  // the header is its own capsule
            ToolbarItem(placement: .topBarTrailing) { menu(room) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(identity?.color.ink ?? .primary)
        // On open and on each new event while open and active (DESIGN T1). markRead refuses request rooms.
        .task(id: room.events.last?.eventID) {
            if !opened {  // before markRead moves our m.read
                opened = true
                unreadAfter = room.isUnread ? room.receipts[me]?.ts : nil
                pin.holdsLine = unreadAfter != nil
            }
            if scenePhase == .active { model.markRead(room) }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.markRead(room) } }
        .onDisappear {
            model.setTyping(false, in: room)
            model.voice.stop()
        }
        // "Load video" finished: play it, as if tapped again (before, it stopped at the swapped card).
        .onChange(of: model.autoOpen) { _, id in
            guard let id, let message = Timeline.reduce(room, me: me).first(where: { $0.id == id }) else { return }
            model.autoOpen = nil
            open(message, in: room)
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []  // so the same ones can be picked again
            add(items.map(Self.picked))
        }
        .task(id: room.id) {
            model.openThread(room)  // the whole thread: reactions, edits, reply targets
            if model.focusComposer == roomID {  // opened from New Message: ready to type (DESIGN N1)
                model.focusComposer = nil
                try? await Task.sleep(for: .milliseconds(400))  // after the push, or the focus is dropped
                composerFocused = true
            }
        }
        .fullScreenCover(item: $viewer) { item in
            if item.isVideo { PlayerView(item: item, identity: label) } else { PhotoViewer(item: item) }
        }
        .confirmationDialog("Delete request from \(room.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.deleteRequest(room)
                dismiss()  // the bridge deletes the room; nothing left to show here
            }
        } message: {
            Text(RequestCopy.deleteMessage(handle: login?.profile?.username))
        }
        .sheet(item: $relogin) { ReloginSheet(loginID: $0.id) }
        .sheet(item: $sheet, onDismiss: { afterSheet?(); afterSheet = nil }) { sheet in
            switch sheet {
            case .message(let id):
                if let message = messages.first(where: { $0.id == id }) {
                    MessageSheet(message: message, sender: name(message.sender), actions: actions) { then in
                        afterSheet = then
                        self.sheet = nil
                    }
                }
            case .reactions(let id):
                if let message = messages.first(where: { $0.id == id }) { ReactionList(message: message, me: me, member: member) }
            case .person(let user):
                PersonCard(name: member(user).name, handle: profiles[user]?.handle, avatarURL: member(user).avatarURL,
                           target: Story.Target(room: room.id, user: user))
            }
        }
        .sheet(item: $sharing) { ShareSheet(files: $0.files).presentationDetents([.medium, .large]) }
        .confirmationDialog("Unsend message?", isPresented: Binding(get: { unsending != nil }, set: { if !$0 { unsending = nil } }),
                            titleVisibility: .visible, presenting: unsending) { message in
            Button("Unsend", role: .destructive) { model.unsend(message, in: room) }
        } message: { _ in
            Text("It will be removed for everyone in this chat.")
        }
    }

    /// The field lets go before the push, as iOS 18 does by itself: iOS 26 and 27 brought the keyboard back with the
    /// chat but not its inset, so the composer stayed under it until the app was left (2026-12-31). `onDisappear` is
    /// too late: the keyboard's return is settled by then.
    private func showInfo(_ room: Room) {
        composerFocused = false
        path.append(.chatInfo(room.id))
    }

    /// DESIGN T1's trailing ⋯ menu, v1 subset: Chat Info, Open in Instagram (when the handle is known) and Archive
    /// (no mute or search in chat).
    private func menu(_ room: Room) -> some View {
        let folder = Inbox.folder(of: room)
        return Menu("More", systemImage: "ellipsis") {
            // The second way in to a story, for Switch Control, keyboards, and anyone who'd rather not aim at the picture.
            if let story = model.story(in: room) {
                Button { presenter?.target = story.target } label: {
                    Label("View Story", systemImage: "smallcircle.filled.circle")
                    if let account = model.storyAccount(of: room) { Text("as \(account.name)") }
                }
                .accessibilityIdentifier("thread.viewStory")
            }
            Button("Chat Info", systemImage: "info.circle") { showInfo(room) }
            if let url = model.contactHandle(of: room).flatMap({ URL(string: "https://www.instagram.com/\($0)/") }) {
                Link(destination: url) { Label("Open in Instagram", systemImage: "arrow.up.forward.app") }
            }
            if folder != .requests {
                Button(folder == .archived ? "Unarchive" : "Archive", systemImage: folder == .archived ? "tray.and.arrow.up" : "archivebox") {
                    model.setArchived(folder != .archived, room)
                }
            }
        }
        .accessibilityIdentifier("thread.more")
    }

    /// The top of the list: a spinner that pages back while visible, or the start block (DESIGN T1): content, not a
    /// second header, so bigger than the toolbar's name and set apart from the first timestamp.
    @ViewBuilder private func top(_ room: Room, identity: AccountIdentity?, isEmpty: Bool) -> some View {
        if room.reachedStart, shownFrom == nil {  // the last page held back keeps the spinner, as its rows wait under it
            let block = Inbox.startBlock(isGroup: room.bridge?.roomType == .group, members: Inbox.memberCount(of: room),
                                         handle: model.contactHandle(of: room), account: identity?.name, isEmpty: isEmpty)
            VStack(spacing: 4) {
                // The same person, bigger: with a story up, the picture has its ring and opens it too.
                if let story = model.story(in: room) {
                    StoryButton(target: story.target, ring: story.ring, name: room.name) {
                        RoomAvatar(room: room, size: 64).storyRing(story.ring, size: 64)
                    }
                    .padding(.bottom, 6)
                } else {
                    RoomAvatar(room: room, size: 64).padding(.bottom, 6)
                }
                VStack(spacing: 4) {
                    Text(room.name).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    if let subtitle = block.subtitle { Text(subtitle).font(.footnote).foregroundStyle(.inkSecondary) }
                    if let identity, model.hasSeveralAccounts { AccountTag(identity: identity).padding(.top, 6) }
                    if let line = block.messagingFrom { Text(line).font(.footnote).foregroundStyle(.inkSecondary).padding(.top, 4) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("thread.start")  // not on the block: it would replace the picture's own
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 22)
            .padding(.bottom, 20)
        } else {
            // Re-runs whenever a page lands while it's still on screen, until the screen is full or history ends.
            ProgressView()
                .opacity(model.paginating.contains(room.id) ? 1 : 0.4)
                .frame(maxWidth: .infinity)
                .frame(height: Self.spinnerHeight)
                .task(id: room.prevBatch) {
                    // A page that lands while this shows moves it off screen (`showOlder`, at once or when the scroll
                    // ends): only if it's still here then does the next one load.
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled, shownFrom == nil else { return }
                    model.loadOlder(room)
                }
        }
    }

    private func actions(_ room: Room) -> MessageActions {
        MessageActions(
            react: { reacted += 1; model.react($0, to: $1, in: room) },
            reply: { message in editing = nil; replyingTo = message; composerFocused = true },
            edit: { message in replyingTo = nil; editing = message; draft = message.body; composerFocused = true },
            unsend: { unsending = $0 },
            retry: { model.retry($0, in: room) },
            discard: { model.discard($0, in: room) },
            showOriginal: { highlighted = $0 },
            loadReplyTarget: { _ in },  // Instagram sends the target with the reply (`Room.related`)
            openMedia: { open($0, in: room) },
            resolveMedia: { model.resolveMedia($0, in: room) },
            shareAll: { shareAll($0, in: room) },
            showReactions: { sheet = .reactions($0.id) },
            showMenu: { menuOpened += 1; sheet = .message($0.id) },
            me: model.me,
            showPerson: { sheet = .person($0) },
            readOnly: !Inbox.allowsReceipts(room))
    }

    /// Full media only on tap: download with the card's ring, then full screen. A second tap while it
    /// downloads cancels. A cached file opens at once, with no request at all.
    private func open(_ message: Message, in room: Room) {
        let info = MediaInfo(content: message.content)
        if let txnID = message.txnID, model.uploads[txnID] != nil { return model.cancelUpload(txnID, in: room) }
        guard let mxc = info.url else { return model.refreshMedia(in: room) }  // the mailbox's copy: the chat wasn't read
        guard !PhotoMessage.isLocal(mxc) else { return }  // a photo still on its way up
        if model.media.progress[mxc] != nil { return model.media.cancel(mxc) }
        let sender = Self.firstName(message.sender, in: room, me: model.me, profile: model.profiles[message.sender])
        Task {
            guard let file = try? await model.media.file(mxc, mimetype: info.mimetype) else { return model.refreshMedia(in: room) }
            model.voice.stop()
            viewer = MediaViewerItem(message: message, file: file, sender: sender)
        }
    }

    /// "Share All": every photo of a set downloaded at once (the pile's ring; a tap on it cancels), then the share
    /// sheet, whose "Save N Images" puts them in Photos.
    private func shareAll(_ message: Message, in room: Room) {
        let items = MediaInfo(content: message.content).album.map(MediaInfo.init(content:))
        Task {
            let downloads = items.map { item in Task { try await model.media.file(item.url ?? "", mimetype: item.mimetype) } }
            do {
                var files: [URL] = []
                for download in downloads { files.append(try await download.value) }
                sharing = SharedFiles(files: files)
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                model.refreshMedia(in: room)  // the links may have expired
            }
        }
    }

    private func send(in room: Room) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if attachments.isEmpty, editing == nil, let link = PhotoMessage.gifLink(text) { return sendGIFLink(link, text: text, in: room) }
        let media = attachments.compactMap(\.attachment.outgoing)
        guard !text.isEmpty || !media.isEmpty, text.count <= Timeline.maxTextLength else { return }
        if let editing {
            if text != editing.body { model.edit(editing, to: text, in: room) }
        } else {
            // The photos and videos first, one message each in their order (Instagram's web send takes one
            // attachment: it ignored `attachment_fbids` and refused a joined list, live 2026-11-11), then the text as its own message (Instagram drops captions). A reply goes with the text
            // when there is one, else with the first.
            for (i, (item, preview)) in media.enumerated() {
                model.sendMedia(item, preview: preview, replyTo: text.isEmpty && i == 0 ? replyingTo?.eventID : nil, in: room)
            }
            attachments = []
            if !text.isEmpty { model.send(text, replyTo: replyingTo?.eventID, in: room) }
            sent += 1
        }
        draft = ""
        replyingTo = nil
        editing = nil
    }

    /// A message that is only a link to a GIF (or an animated WebP) goes as the GIF itself, which Instagram shows as a
    /// GIF, not a link. The link is fetched only now, on Send; anything that doesn't load as an animated image goes as
    /// the link it was. ✕ on the bar while it loads puts the link back in the field.
    private func sendGIFLink(_ link: URL, text: String, in room: Room) {
        let replyTo = replyingTo?.eventID
        draft = ""
        replyingTo = nil
        let getting = ComposerItem(attachment: .preparing(isVideo: false, gif: true))
        attachments = [getting]
        preparing[getting.id] = Task {
            let gif = try? await Self.gif(from: link)
            if Task.isCancelled {
                if draft.isEmpty { draft = text }
                return
            }
            attachments.removeAll { $0.id == getting.id }
            preparing[getting.id] = nil
            if let (photo, preview) = gif { model.sendMedia(.photo(photo), preview: preview, replyTo: replyTo, in: room) }
            else { model.send(text, replyTo: replyTo, in: room) }
            sent += 1
        }
    }

    /// The mic's note (DESIGN §6.9), as a reply when replying. Its own haptic already played.
    private func sendVoice(_ voice: VoiceMessage.Recorded, in room: Room) {
        model.sendMedia(.voice(voice), preview: nil, replyTo: replyingTo?.eventID, in: room)
        replyingTo = nil
    }

    static let maxAttachments = 10

    /// Photos and videos picked or pasted: each waits above the field while it's read and prepared (a photo
    /// re-encoded, a video made to fit), up to `maxAttachments` at a time.
    private func add(_ items: [(isVideo: Bool, load: () async throws -> Attachment)]) {
        let room = Self.maxAttachments - attachments.count
        if items.count > room { model.actionError = "You can send up to \(Self.maxAttachments) photos and videos at a time." }
        for (isVideo, load) in items.prefix(max(room, 0)) {
            let item = ComposerItem(attachment: .preparing(isVideo: isVideo))
            attachments.append(item)
            preparing[item.id] = Task {
                defer { preparing[item.id] = nil }
                do {
                    let ready = try await load()
                    guard !Task.isCancelled, let i = attachments.firstIndex(where: { $0.id == item.id }) else {  // removed meanwhile
                        ready.removeFile()
                        return
                    }
                    attachments[i].attachment = ready
                } catch {
                    guard !Task.isCancelled else { return }
                    attachments.removeAll { $0.id == item.id }
                    model.actionError = error.localizedDescription
                }
            }
        }
    }

    private static func picked(_ item: PhotosPickerItem) -> (isVideo: Bool, load: () async throws -> Attachment) {
        let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        return (isVideo, {
            if isVideo {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw VideoMessage.Failure.unreadable }
                return try await ready(movie)
            }
            guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoMessage.Failure.unreadable }
            return try await ready(data)
        })
    }

    /// What the composer's Paste button gave (copied in Photos, Safari, Files…): the same as a pick.
    private static func pasted(_ provider: NSItemProvider) -> (isVideo: Bool, load: () async throws -> Attachment) {
        let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
        return (isVideo, {
            isVideo ? try await ready(provider.load(PickedMovie.self)) : try await ready(provider.load(Data.self))
        })
    }

    /// The camera's photo or video, made ready as a picked one is (re-encoded, no metadata kept).
    private static func captured(_ shot: CameraPicker.Shot) -> (isVideo: Bool, load: () async throws -> Attachment) {
        switch shot {
        case .video(let url): (true, { try await ready(PickedMovie(url: url)) })
        case .photo(let image): (false, { try await ready(jpeg(image)) })
        }
    }

    @concurrent private static func jpeg(_ image: UIImage) async throws -> Data {
        guard let data = image.jpegData(compressionQuality: 1) else { throw PhotoMessage.Failure.unreadable }
        return data
    }

    private static func ready(_ movie: PickedMovie) async throws -> Attachment {
        defer { try? FileManager.default.removeItem(at: movie.url) }
        let video = try await VideoMessage.prepare(movie.url)
        return .video(video, UIImage(data: video.thumbnail.data))
    }

    private static func ready(_ data: Data) async throws -> Attachment {
        let (photo, preview) = try await encode(data)
        return .photo(photo, preview)
    }

    /// A ✕: stops a video still being made to fit and drops its file.
    private func removeAttachment(_ id: UUID) {
        preparing.removeValue(forKey: id)?.cancel()
        attachments.first { $0.id == id }?.attachment.removeFile()
        attachments.removeAll { $0.id == id }
    }

    /// JPEG (or an animated GIF as a GIF) plus a small decoded preview for the composer and the local echo.
    @concurrent private static func encode(_ data: Data) async throws -> (PhotoMessage.Encoded, UIImage?) {
        let photo = try PhotoMessage.gif(data) ?? PhotoMessage.encode(data)
        return (photo, preview(photo))
    }

    /// A linked GIF, downloaded to a file (never past `PhotoMessage.maxSource`), as `encode` makes it; throws unless it
    /// is an animated image.
    @concurrent private static func gif(from link: URL) async throws -> (PhotoMessage.Encoded, UIImage?) {
        var request = URLRequest(url: link)
        request.timeoutInterval = 20
        let (file, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
        guard (response as? HTTPURLResponse)?.statusCode == 200, size <= PhotoMessage.maxSource else { throw PhotoMessage.Failure.tooLarge }
        guard let photo = try PhotoMessage.gif(Data(contentsOf: file)) else { throw PhotoMessage.Failure.unreadable }
        return (photo, preview(photo))
    }

    /// 720 px (the bubble's size at 3×); a GIF's is its first frame.
    nonisolated private static func preview(_ photo: PhotoMessage.Encoded) -> UIImage? {
        let scale = 720 / Double(max(photo.width, photo.height, 720))
        return UIImage(data: photo.data)?.preparingThumbnail(of: CGSize(width: Double(photo.width) * scale, height: Double(photo.height) * scale))
    }

    private func cancelMode() {
        if editing != nil { draft = "" }
        if replyingTo == nil && editing == nil { replyingInstead = false; draft = "" }  // back to the request bar
        replyingTo = nil
        editing = nil
    }

    private static let bottom = "thread.bottom"
    private static let bottomMargin: CGFloat = 9
    private static let spinnerHeight: CGFloat = 44

    private final class BottomPin {
        nonisolated deinit {}  // not isolated: iOS 18 can abort in an isolated one (CLAUDE.md, "isolated deinit")
        var followsEnd = true
        /// Opened unread: the "New messages" line stays near the top, under the last message read, until the user
        /// scrolls (or it turns out that what's new overflows by little, `ScrollEdge.endIsNear`).
        var holdsLine = false
        /// Rows' heights as laid out: the last message read, held above the line for context, isn't part of what's new.
        var heights: [String: CGFloat] = [:]
        var reveal: Task<Void, Never>?
        /// The jump button's animated scroll, until it ends. On iOS 27.2 one started just after a re-pin to the line
        /// could end where it began, which read as the user resting there: the button came back and the end wasn't
        /// followed (FOLLOWUPS #64).
        var jumping = false
        /// The latest geometry, for the 1 s reveal.
        var edge: ScrollEdge?
        /// The user's scroll or its deceleration (not idle).
        var scrolling = false
        /// Where `showOlder` puts the row it keeps in place, once the page is laid out.
        var restore: (id: String, anchor: UnitPoint)?
    }

    private enum ThreadSheet: Identifiable {
        case message(String)
        case reactions(String)
        case person(String)

        var id: String {
            switch self {
            case .message(let id): "message:\(id)"
            case .reactions(let id): "reactions:\(id)"
            case .person(let user): "person:\(user)"
            }
        }
    }

    /// A push lays the thread out without the bars' insets, at its end; when they arrive it jumps to the top and the
    /// re-pin scrolls it back down (FOLLOWUPS #17). The first layout also shows the top spinner, so an older page lands right
    /// after, above the end, and the offset trails it for a few frames. The user saw both as a jump. So the thread
    /// appears only once it has stayed at its end, under the bars, for 100 ms (rows re-measure for a few frames after
    /// a scroll) with no page on its way, and at the latest after 1 s or when the user touches it. Held on the "New
    /// messages" line, anywhere settled will do, unless what's new overflows by little (`endIsNear`): then the end
    /// instead, so the newest message is never cut off by the composer, and the thread follows its end. What's new is
    /// measured by its rows as laid out (`unread`: from the line down) once each has been, not by the scroll view's
    /// estimate of those below the screen, which ran ~70 pt high on some opens (FOLLOWUPS #64).
    private func revealWhenSettled(_ edge: ScrollEdge, onLine: Bool, context: CGFloat, unread: [String], proxy: ScrollViewProxy) {
        pin.reveal?.cancel()
        guard onLine ? edge.topInset > 0 : edge.restsAtEnd else { return }
        pin.reveal = Task {
            try? await Task.sleep(for: .milliseconds(100))
            // A page still loading changes the geometry when it lands, which schedules this again.
            guard !Task.isCancelled, !model.paginating.contains(roomID) else { return }
            let laidOut = unread.reduce(Optional(Self.bottomMargin)) { sum, id in sum.flatMap { s in pin.heights[id].map { s + $0 } } }
            if onLine, laidOut.map(edge.endIsNear(new:)) ?? edge.endIsNear(above: context) {
                pin.holdsLine = false
                proxy.scrollTo(Self.bottom, anchor: .bottom)
                if !edge.restsAtEnd { return }  // the scroll's geometry schedules this again, at the end
            }
            revealed = true
            updateJump(edge, atRest: false)
        }
    }

    /// Shows the older page waiting above `rows` (`shownFrom`). Held on the line or at the end, the re-pin takes it
    /// from there. Otherwise the page went in above what the user is reading without moving the offset (the size-change
    /// anchor doesn't), so the thread showed the page's start and its spinner paged on to the start of the chat
    /// (2026-11-04): this scrolls the second row back to exactly where it is (the first row's spacing and time label
    /// change). By ID, as the page's rows are only estimates until laid out (a scroll by the content's growth ended
    /// 600 pt off), with the anchor that puts its top `top` below the bars: `scrollTo` lines up the same unit point of
    /// the row and of what the bars and composer leave visible.
    private func showOlder(_ rows: [Timeline.Row]) {
        shownFrom = nil
        guard !pin.holdsLine, !pin.followsEnd, let firstRow = rows.first else { return }
        guard let edge = pin.edge, rows.count > 1, let first = pin.heights[firstRow.id], let height = pin.heights[rows[1].id],
              height < edge.container else { pin.restore = (firstRow.id, .top); return }  // near enough
        let top = Self.spinnerHeight + first - edge.offset - edge.topInset  // rows start under the spinner
        pin.restore = (rows[1].id, UnitPoint(x: 0.5, y: top / (edge.container - height)))
    }

    /// DESIGN §5 T1's scroll-to-bottom button. It shows once the thread has appeared away from its end: held on the
    /// "New messages" line, or where the user's scroll came to rest. Never mid-scroll or while the pin catches up (the
    /// keyboard, a row growing), and it hides as soon as the end is close. It counts what others send meanwhile
    /// (`Timeline.newCount`): nothing scrolls when they do, so the count is the only sign below the fold.
    private func updateJump(_ edge: ScrollEdge, atRest: Bool) {
        let shown = revealed && edge.distanceFromEnd > 60 && (jumpShown || pin.holdsLine || atRest)
        guard shown != jumpShown else { return }
        jumpShown = shown
        jumpSince = shown ? model.room(roomID)?.lastActivity : nil
    }

    /// What the bottom pin reads from the scroll geometry. The offset and top inset are part of the value, so the
    /// frame where a push jumps to the top is reported (the first pin's value read the same just before it, so it went unseen).
    nonisolated struct ScrollEdge: Equatable {
        var offset: CGFloat
        var content: CGFloat
        /// The frame minus the bars' and composer's insets.
        var container: CGFloat
        var topInset: CGFloat

        init(_ geometry: ScrollGeometry) {
            offset = geometry.contentOffset.y
            content = geometry.contentSize.height
            container = geometry.containerSize.height
            topInset = geometry.contentInsets.top
        }

        /// How far the newest message is below what the bars and composer leave visible: 0 at the end (the offset
        /// starts at minus the top inset). The first pin took `containerSize` for the whole frame and read 208 pt here on iOS
        /// 26.4, so its re-pin never ran (ThreadScrollTests).
        var distanceFromEnd: CGFloat { content - container - topInset - offset }

        /// At the end (give or take a few points while rows re-measure) with the navigation bar's inset in place:
        /// mid-push, before the insets arrive, the thread is also at its end, and then jumps.
        var restsAtEnd: Bool { topInset > 0 && distanceFromEnd < 20 }

        /// Held on the "New messages" line, how far below the end is, less the `context` message held above the line,
        /// i.e. how much that's new doesn't fit: up to a quarter of the screen opens at the end instead (the line and a
        /// bubble or two go under the header; the user saw the newest message cut off by the composer, 2026-10-20).
        func endIsNear(above context: CGFloat) -> Bool { distanceFromEnd - context <= container / 4 }

        /// The same from the height of what's new: its rows from the line down, and the list's bottom margin.
        func endIsNear(new height: CGFloat) -> Bool { height - container <= container / 4 }
    }

    /// "Kivo" for the ghost named "Kivo Studio". Without a member event: their ghost profile, the room name in a DM
    /// (the partner), else the localpart (`Room.displayName`), so a group's reply quote never names the group.
    static func firstName(_ user: String, in room: Room, me: String, profile: UserProfile? = nil) -> String {
        if user == me { return "You" }
        let full = room.displayName(of: user, profile: profile)
        return full.split(separator: " ").first.map(String.init) ?? full
    }
}

// MARK: - Header (DESIGN T1: contact, then the AccountTag that says which account this chat belongs to; `identity` is
// nil with one account, and the name stands alone)

/// One 44 pt glass capsule (the toolbar item adds the glass): on the soft scroll edge alone, the tag became
/// unreadable over photos and our own coloured bubbles. It opens Chat Info. While the person has a story up, their
/// picture has its ring and is a second target, a 44 pt circle on the capsule's rounded end, that opens the story
/// (design v4 B).
private struct ThreadHeader: View {
    @Environment(AppModel.self) private var model
    let room: Room
    let identity: AccountIdentity?
    let openInfo: () -> Void

    var body: some View {
        let story = model.story(in: room)
        HStack(spacing: 0) {
            if let story {
                StoryButton(target: story.target, ring: story.ring, name: room.name) {
                    // 8 pt from the edge (6 without a ring), so the ring sits 4.5 pt inside the glass all round.
                    RoomAvatar(room: room, size: 28).storyRing(story.ring, size: 28).frame(width: 44, height: 44)
                }
            }
            Button(action: openInfo) {
                HStack(spacing: 8) {
                    if story == nil { RoomAvatar(room: room, size: 28) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(room.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let identity {
                            // The account name is what this tag is for, so it never truncates: the handle stays in Chat
                            // Info and the composer popover, and large text falls back to the mark and first word, then
                            // the mark.
                            ViewThatFits(in: .horizontal) {
                                AccountTag(identity: identity, compact: true)
                                AccountTag(identity: identity, length: .firstWord, compact: true)
                                AccountTag(identity: identity, length: .markOnly, compact: true)
                            }
                        }
                    }
                }
                .padding(.leading, story == nil ? 6 : 0)
                .padding(.trailing, 14)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows chat info")
            .accessibilityIdentifier("thread.header")
        }
    }
}

// MARK: - Composer (DESIGN §6.9)

private struct Composer: View {
    @Environment(AppModel.self) private var model
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    let identity: AccountIdentity?
    let login: BridgeAPI.Login?
    /// (name, snippet) while replying.
    let replyingTo: (String, String)?
    let isEditing: Bool
    /// "Reply instead" in a request: sending accepts it (DESIGN T2).
    var acceptsRequest = false
    /// The `+` button's picker; nil hides it (editing, requests).
    let photoItems: Binding<[PhotosPickerItem]>?
    let attachments: [ComposerItem]
    let removeAttachment: (UUID) -> Void
    /// Copied photos and videos; nil hides the Paste button (editing, requests).
    let paste: (([NSItemProvider]) -> Void)?
    /// What the camera took; nil, like `paste`, where no media goes.
    let capture: ((CameraPicker.Shot) -> Void)?
    let send: () -> Void
    let cancel: () -> Void
    let typing: (Bool) -> Void
    /// The mic's note; nil hides the mic (editing, requests).
    let sendVoice: ((VoiceMessage.Recorded) -> Void)?
    let stopPlayback: () -> Void
    @State private var showingLock = false
    @State private var showingLibrary = false
    @State private var showingCamera = false
    /// The pasteboard holds a photo or video we haven't pasted yet (`UIPasteboard.changeCount`): reading only that
    /// and its types never shows iOS's "pasted from" banner.
    @State private var pasteable = false
    @State private var pastedChange: Int?
    @State private var recorder = VoiceRecorder()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private var count: Int { draft.trimmingCharacters(in: .whitespacesAndNewlines).count }
    private var accountName: String { identity?.name ?? login?.displayName ?? "this account" }
    /// Every photo and video ready to go (none still being prepared).
    private var attachmentReady: Bool { !attachments.isEmpty && attachments.allSatisfy { $0.attachment.outgoing != nil } }
    private var recording: Bool { recorder.state != .idle }

    var body: some View {
        VStack(spacing: 8) {
            if let (name, snippet) = replyingTo {
                modeBar(symbol: "arrowshape.turn.up.left", title: "Replying to \(name)", detail: snippet)
            } else if isEditing {
                modeBar(symbol: "pencil", title: "Editing message", detail: nil)
            } else if acceptsRequest {
                modeBar(symbol: "person.crop.circle.badge.checkmark", title: "Replying accepts the request.", detail: nil)
            }
            if attachments.count == 1, let only = attachments.first { attachmentBar(only) } else if !attachments.isEmpty { setBar }
            if let paste, pasteable, focused.wrappedValue, !recording, attachments.count < ThreadView.maxAttachments {
                // A plain text field offers Paste only for text: copied media gets the system's own button, which
                // pastes without asking (the user's call 2026-11-10).
                PasteButton(supportedContentTypes: [.image, .movie]) { providers in
                    pastedChange = UIPasteboard.general.changeCount
                    pasteable = false
                    paste(providers)
                }
                .buttonBorderShape(.capsule)
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("composer.paste")
            }
            HStack(alignment: .bottom, spacing: 8) {
                if let photoItems {
                    // DESIGN §6.9 attachment button: photos and videos (no GIF), several at once, in the order
                    // they're picked; with a camera, a menu that also takes one (the user's call, 2026-11-11).
                    let count = max(ThreadView.maxAttachments - attachments.count, 1)
                    Group {
                        if let capture, CameraPicker.isAvailable {
                            Menu {
                                Button("Take Photo or Video", systemImage: "camera") { showingCamera = true }
                                Button("Choose from Library", systemImage: "photo.on.rectangle") { showingLibrary = true }
                            } label: { PlusIcon() }
                            .photosPicker(isPresented: $showingLibrary, selection: photoItems, maxSelectionCount: count,
                                          selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
                            .fullScreenCover(isPresented: $showingCamera) {
                                CameraPicker { shot in
                                    showingCamera = false
                                    if let shot { capture(shot) }
                                }
                                .ignoresSafeArea()
                            }
                        } else {
                            PhotosPicker(selection: photoItems, maxSelectionCount: count, selectionBehavior: .ordered,
                                         matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) { PlusIcon() }
                        }
                    }
                    .buttonStyle(.plain)
                    .glassSurface(in: .circle, interactive: true)
                    .opacity(recording ? 0 : 1)
                    .disabled(recording || attachments.count >= ThreadView.maxAttachments)
                    .accessibilityLabel("Add photos or videos")
                    .accessibilityIdentifier("composer.photo")
                }
                field
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .onChange(of: draft) { _, text in typing(!text.isEmpty) }
        .onAppear(perform: checkPasteboard)
        .onChange(of: focused.wrappedValue) { checkPasteboard() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { checkPasteboard() } }  // copied in another app
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in checkPasteboard() }
        .onChange(of: recorder.started) { stopPlayback() }
        .onChange(of: recorder.state) { old, _ in if old == .reviewing { stopPlayback() } }  // sent or binned while listening back
        .onChange(of: scenePhase) { _, phase in if phase != .active { recorder.abandon() } }
        .onDisappear { recorder.abandon() }
        // DESIGN §10: rigid on start and stop, medium when the slide cancels.
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: recorder.started)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: recorder.stopped)
        .sensoryFeedback(.impact(weight: .medium), trigger: recorder.cancelled)
        .alert("Microphone access is off", isPresented: $recorder.permissionDenied) {
            Button("Open Settings") { URL(string: UIApplication.openSettingsURLString).map { openURL($0) } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Ferry records voice messages only while you hold the mic button. To send one, turn on Microphone for Ferry in Settings.")
        }
    }

    /// The glass capsule: account avatar (the lock), the text field, then Send once there's something to send, else
    /// the mic (DESIGN §6.9). While recording, the strip covers the field.
    private var field: some View {
        HStack(alignment: .bottom, spacing: 9) {
            Button { showingLock = true } label: {
                AccountAvatar(identity: identity, avatarURL: login?.profile?.avatar, initial: login?.displayName ?? "", size: 28,
                              showsMark: model.hasSeveralAccounts)
                    .padding(8).contentShape(.rect)  // 44 pt hit area (DESIGN §11)
            }
            .buttonStyle(.plain)
            .padding(-8)
            .padding(.bottom, 2)
            .accessibilityLabel("Sending as \(accountName). Double-tap for details.")
            .popover(isPresented: $showingLock) {
                Text(lockText).font(.subheadline).padding().frame(idealWidth: 280).presentationCompactAdaptation(.popover)
            }
            VStack(alignment: .leading, spacing: 2) {
                // The system placeholder grey is ~2:1; the mockups' placeholder is label-2 (DESIGN §11). A voice note too
                // short to send says so here for a moment instead of a hint floating over the thread.
                TextField("Message as \(accountName)", text: $draft,
                          prompt: Text(recorder.hint ?? "Message as \(accountName)").foregroundStyle(.inkSecondary), axis: .vertical)
                    .lineLimit(1...6)
                    .focused(focused)
                    // Hands-free or listening back, the field is under the strip: no keyboard for it (a Reply meanwhile
                    // only shows its bar; QA 2026-10-21 typed into it unseen). A hold keeps it, so the keyboard stays put.
                    .disabled(recorder.handsFree)
                    .accessibilityLabel("Message, sending as \(accountName)")
                    .accessibilityIdentifier("composer.field")
                // DESIGN §6.9: a counter from 900; Send disables past 1000 (Instagram's limit, from the bridge).
                if count >= 900 {
                    Text(count > Timeline.maxTextLength ? "\(count - Timeline.maxTextLength) over the limit" : "\(Timeline.maxTextLength - count) left")
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(count > Timeline.maxTextLength ? .statusError : .inkSecondary)
                }
            }
            .padding(.vertical, 5)
            // While recording the field stays (hidden, so the keyboard doesn't drop) under the recording strip.
            .opacity(recording ? 0 : 1)
            .overlay { if recording { RecordingStrip(recorder: recorder) } }
            if let sendVoice, attachments.isEmpty, count == 0 || recording {
                MicButton(recorder: recorder, tint: identity?.color.fill ?? .accentColor, send: sendVoice)
            } else if count > 0 || attachmentReady {
                Button(action: send) {
                    Image(systemName: isEditing ? "checkmark" : "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(identity?.color.fill ?? .accentColor, in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(count > Timeline.maxTextLength)
                .opacity(count > Timeline.maxTextLength ? 0.4 : 1)
                .accessibilityLabel(isEditing ? "Save edit" : "Send")
                .accessibilityIdentifier("composer.send")
            }
        }
        .padding(.leading, 8).padding(.trailing, 6).padding(.vertical, 4)
        .frame(minHeight: 44)
        .glassSurface(in: .rect(cornerRadius: 22))
    }

    private func checkPasteboard() {
        let board = UIPasteboard.general
        pasteable = board.changeCount != pastedChange
            && (board.hasImages || board.contains(pasteboardTypes: [UTType.movie, .mpeg4Movie, .quickTimeMovie].map(\.identifier)))
    }

    /// Several picked or pasted: a row of them, each with its ✕. They go one after another, in this order.
    private var setBar: some View {
        let title = ComposerItem.summary(attachments)
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote.weight(.semibold))
                Text(count > 0 && attachmentReady ? "Each is sent on its own, then your text." : "Each is sent on its own, in this order.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(attachments.enumerated()), id: \.element.id) { i, item in
                        thumbnail(item.attachment, size: 56)
                            .overlay(alignment: .topTrailing) {
                                Button("Remove \(item.attachment.isVideo ? "video" : "photo") \(i + 1)", systemImage: "xmark.circle.fill") {
                                    removeAttachment(item.id)
                                }
                                .labelStyle(.iconOnly).font(.body).symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                                .padding(4).contentShape(.rect)
                            }
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("composer.attachments")
    }

    private func thumbnail(_ attachment: Attachment, size: CGFloat) -> some View {
        Group {
            if let preview = attachment.preview {
                Image(uiImage: preview).resizable().scaledToFill()
                    .overlay { if attachment.isVideo { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white) } }
            } else {
                ProgressView()
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 8))
    }

    /// The picked photo or video above the field: no caption (Instagram drops them), so typed text goes on its own.
    private func attachmentBar(_ item: ComposerItem) -> some View {
        let attachment = item.attachment
        let (preview, title, isVideo): (UIImage?, String, Bool) = switch attachment {
        case .preparing(let isVideo, let gif): (nil, gif ? "Getting GIF…" : isVideo ? "Preparing video…" : "Preparing photo…", isVideo)
        case .photo(let photo, let preview): (preview, photo.isGIF ? "GIF" : "Photo", false)
        case .video(let video, let preview): (preview, "Video · \(clockText(Double(video.duration) / 1000))", true)
        }
        return HStack(spacing: 10) {
            Group {
                if let preview {
                    Image(uiImage: preview).resizable().scaledToFill()
                        .overlay { if isVideo { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white) } }
                } else {
                    ProgressView()
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote.weight(.semibold))
                if attachmentReady && count > 0 {
                    Text("Your text is sent as a separate message.").font(.footnote).foregroundStyle(.inkSecondary)
                }
            }
            Spacer(minLength: 0)
            Button(isVideo ? "Remove video" : "Remove photo", systemImage: "xmark") { removeAttachment(item.id) }
                .labelStyle(.iconOnly).foregroundStyle(.secondary)
                .frame(width: 44, height: 44).contentShape(.rect)
                .accessibilityIdentifier("composer.removePhoto")
        }
        .padding(.leading, 6).padding(.vertical, 4)
        .glassSurface(in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("composer.attachment")
    }

    private var lockText: String {
        let handle = login?.profile?.username.map { " (@\($0))" } ?? ""
        return "This chat belongs to \(accountName)\(handle). Replies always come from this account."
    }

    private func modeBar(symbol: String, title: String, detail: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(identity?.color.ink ?? .primary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote.weight(.semibold))
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.inkSecondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button("Cancel", systemImage: "xmark", action: cancel)
                .labelStyle(.iconOnly).foregroundStyle(.secondary)
                .frame(width: 44, height: 44).contentShape(.rect)
                .accessibilityIdentifier("composer.cancelMode")
        }
        .padding(.leading, 12)
        .glassSurface(in: .rect(cornerRadius: 16))
    }
}

// MARK: - Request bar (DESIGN T2)

/// Replaces the composer in request rooms. Opening the room sends nothing (no receipts or typing reach a requester);
/// only these buttons, or a reply, send an event.
/// The composer's + button face. Its own view, not a captured local: PhotosPicker's label is a `@Sendable` closure,
/// and a captured `some View` isn't Sendable.
private struct PlusIcon: View {
    var body: some View {
        Image(systemName: "plus").font(.title3.weight(.medium)).foregroundStyle(Color.primary)
            .frame(width: 44, height: 44).contentShape(.circle)
    }
}

private struct RequestBar: View {
    let room: Room
    let identity: AccountIdentity?
    /// The requester's @handle once their ghost profile has it (DESIGN T2 names them by handle).
    let handle: String?
    let failure: String?
    let accept: () -> Void
    let delete: () -> Void
    let replyInstead: () -> Void

    var body: some View {
        let title = Inbox.requestTitle(requester: handle.map { "@\($0)" } ?? room.name, account: identity?.name)
        VStack(alignment: .leading, spacing: 6) {
            // The tag ends the title's line (on its own line it made the bar ~195 pt), and wraps
            // under it when both don't fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { titleText(title.shown); tag }
                VStack(alignment: .leading, spacing: 4) { titleText(title.shown); tag }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title.spoken)
            .accessibilityAddTraits(.isHeader)
            Text("They won't see that you've read this until you accept.").font(.footnote).foregroundStyle(.inkSecondary)
            if let failure {
                Label("Couldn't do that: \(failure)", systemImage: "exclamationmark.circle.fill")
                    .font(.footnote).foregroundStyle(.statusError)
            }
            HStack(spacing: 10) {
                Button(role: .destructive, action: delete) { Text("Delete").frame(maxWidth: .infinity, minHeight: Self.buttonLabel) }
                    .glassButtonStyle().foregroundStyle(.statusError)
                    .accessibilityIdentifier("request.delete")
                Button(action: accept) { Text("Accept").frame(maxWidth: .infinity, minHeight: Self.buttonLabel) }
                    .glassProminentButtonStyle().labelOnTint()
                    .accessibilityIdentifier("request.accept")
            }
            .font(.body.weight(.semibold))
            .padding(.top, 6)
            Button(action: replyInstead) {
                Text("Reply instead \(Text("· replying accepts").foregroundStyle(.inkSecondary))")
            }
            .font(.footnote)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .accessibilityIdentifier("request.replyInstead")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassSurface(in: .rect(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread.requestBar")
    }

    /// The label's height inside a regular-size glass button: 44 pt buttons (were 54 at `.large`).
    private static let buttonLabel: CGFloat = 30

    private func titleText(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var tag: some View {
        if let identity { AccountTag(identity: identity) }
    }
}

/// DESIGN §7.2 thread recovery bar: the account is signed out, so nothing would send.
private struct RecoveryBar: View {
    let name: String
    let logIn: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.statusWarn)
            Text("\(name) is signed out. Log in again to send and receive messages.").font(.subheadline)
            Spacer(minLength: 0)
            Button("Log in again", action: logIn).glassProminentButtonStyle().labelOnTint().accessibilityIdentifier("thread.relogin")
        }
        .padding(14)
        .glassSurface(in: .rect(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

/// Copy shared by I2 rows and T2 (DESIGN §12).
enum RequestCopy {
    /// `IGDeleteThread` deletes it on Instagram for this account. Ferry's bridge marked it read first; `core/` doesn't,
    /// but whether Instagram shows the requester a "Seen" is untested (no real request on the dummies), so the copy
    /// keeps the warning.
    static func deleteMessage(handle: String?) -> String {
        "It's deleted from \(handle.map { "@\($0)'s" } ?? "your") Instagram inbox too. They may see it as read."
    }
}

struct ReloginTarget: Identifiable { let id: String }

/// A photo or video picked in the composer: being read and prepared, or ready with a small preview (a video's is its
/// thumbnail).
enum Attachment {
    case preparing(isVideo: Bool, gif: Bool = false)
    case photo(PhotoMessage.Encoded, UIImage?)
    case video(VideoMessage.Video, UIImage?)

    /// Ready to send: the media and its preview.
    var outgoing: (OutgoingMedia, UIImage?)? {
        switch self {
        case .photo(let photo, let preview): (.photo(photo), preview)
        case .video(let video, let preview): (.video(video), preview)
        case .preparing: nil
        }
    }

    var preview: UIImage? { outgoing?.1 }

    var isVideo: Bool {
        switch self {
        case .preparing(let isVideo, _): isVideo
        case .video: true
        case .photo: false
        }
    }

    /// A video made to fit is a file of ours until it's sent.
    func removeFile() { if case .video(let video, _) = self { try? FileManager.default.removeItem(at: video.file) } }
}

/// One of the composer's attachments, so a ✕ removes that one.
struct ComposerItem: Identifiable {
    let id = UUID()
    var attachment: Attachment
}

/// A chat's unsent composer (`AppModel.composers`): what's typed, the message replied to or being edited, the request's
/// "Reply instead", the attachments and the work still preparing them.
struct ComposerDraft {
    var text = ""
    var replyingTo: Message?
    var editing: Message?
    var replyingInstead = false
    var attachments: [ComposerItem] = []
    var preparing: [UUID: Task<Void, Never>] = [:]
    /// When `preview` last changed (ms): the inbox orders the chat by it while it's newer than the last message.
    var changed: Int64 = 0

    var isEmpty: Bool {
        text.isEmpty && replyingTo == nil && editing == nil && !replyingInstead && attachments.isEmpty && preparing.isEmpty
    }

    /// The inbox row's line ("Draft: …", DESIGN I1): the text, else what's attached; nothing for a bare reply or edit.
    var preview: String? {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if !line.isEmpty { return line }
        return attachments.isEmpty ? nil : ComposerItem.summary(attachments)
    }

    /// Account removed: stop what's preparing and drop the videos' files.
    func discard() {
        preparing.values.forEach { $0.cancel() }
        attachments.forEach { $0.attachment.removeFile() }
    }
}

extension ComposerItem {
    /// "2 photos, 1 video".
    static func summary(_ items: [ComposerItem]) -> String {
        let videos = items.filter(\.attachment.isVideo).count
        let photos = items.count - videos
        return [photos > 0 ? "\(photos) photo\(photos == 1 ? "" : "s")" : nil, videos > 0 ? "\(videos) video\(videos == 1 ? "" : "s")" : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}

extension NSItemProvider {
    /// `loadTransferable` without the callback.
    nonisolated func load<T: Transferable & Sendable>(_ type: T.Type) async throws -> T {
        try await withCheckedThrowingContinuation { done in _ = loadTransferable(type: type) { done.resume(with: $0) } }
    }
}

/// Files for the share sheet ("Share All").
private struct SharedFiles: Identifiable {
    let id = UUID()
    let files: [URL]
}

private struct ShareSheet: UIViewControllerRepresentable {
    let files: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// iOS's own camera for `+` (photo or video), full screen. Its photo has no location; a video's file is copied out of
/// the picker's, which iOS deletes, and `ready` removes the copy once it's prepared.
struct CameraPicker: UIViewControllerRepresentable {
    enum Shot { case photo(UIImage), video(URL) }
    /// nil when cancelled.
    let done: (Shot?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = UIImagePickerController.availableMediaTypes(for: .camera) ?? [UTType.image.identifier]
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        nonisolated deinit {}  // not isolated: iOS 18 can abort in an isolated one (CLAUDE.md, "isolated deinit")
        let done: (Shot?) -> Void
        init(done: @escaping (Shot?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                let copy = URL.temporaryDirectory.appending(path: "camera-\(UUID().uuidString).\(url.pathExtension)")
                done((try? FileManager.default.copyItem(at: url, to: copy)).map { .video(copy) })
            } else {
                done((info[.originalImage] as? UIImage).map(Shot.photo))
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
