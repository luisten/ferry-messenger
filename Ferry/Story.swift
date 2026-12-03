import Foundation

/// Stories of the people you chat with (design v4, docs/design/mockups-v4-stories.html). Instagram's rules are the
/// engine's (core/chat/stories.go): whose story is up, new or seen, what may be sent. Here: the ring's look, the
/// viewer's data, and its words.
nonisolated enum Story {
    /// A person's story for one of our accounts, as the engine's `Stories` updates say it: up until `until` (ms; our
    /// own clock ends it, as this copy can be a day old), new or seen, and new for close friends until then.
    struct State: Decodable, Equatable, Sendable {
        var seen: Bool
        var until: Int64
        var closeFriendsUntil: Int64?

        private enum CodingKeys: String, CodingKey { case seen, until, closeFriendsUntil = "close_friends_until" }
    }

    /// The ring on a picture (design v4 A): solid ink for new, the same with a green star for close friends, thin grey
    /// for seen. A ring always means a story, never an account.
    enum Ring: Equatable, Sendable {
        case new, closeFriends, seen

        /// What VoiceOver adds to a row or a face: never a shade alone.
        var spoken: String {
            switch self {
            case .new: "new story"
            case .closeFriends: "new story for close friends"
            case .seen: "story seen"
            }
        }

        /// After "Maya Chen's story": "new", "new, for close friends", "seen".
        var state: String {
            switch self {
            case .new: "new"
            case .closeFriends: "new, for close friends"
            case .seen: "seen"
            }
        }
    }

    static func ring(_ state: State?, now: Date) -> Ring? {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        guard let state, state.until > ms else { return nil }
        if state.seen { return .seen }
        return (state.closeFriendsUntil ?? 0) > ms ? .closeFriends : .new
    }

    /// The ring around a picture of `size` points (the sheet's table, 28 to 120 pt): the gap, the line for new and for
    /// seen, and the disc the close-friends star sits on (the star is about four fifths of it).
    struct Metrics: Equatable {
        var gap, line, seenLine, star: CGFloat

        init(size: CGFloat) {
            gap = size <= 36 ? 1.5 : size <= 52 ? 2 : size <= 64 ? 2.5 : 3
            line = size <= 52 ? 2 : size <= 88 ? 3 : 3.5
            seenLine = size <= 52 ? 1 : 1.5
            star = size <= 28 ? 13 : size <= 36 ? 14 : size <= 52 ? 18 : size <= 64 ? 20 : size <= 88 ? 24 : 30
        }

        /// How far the ring reaches past the picture.
        func reach(_ ring: Ring) -> CGFloat { gap + (ring == .seen ? seenLine : line) }
    }

    /// Whose story, opened from which chat: the chat's account is the one that watches, likes and replies.
    struct Target: Identifiable, Hashable, Sendable {
        var room: String
        var user: String
        var id: String { room + "\n" + user }
    }

    /// A story as the engine read it (`IGStory`): its items, oldest first, where to start (the first one Instagram
    /// doesn't have as seen), and the chat a reply goes to (our DM with them; none with someone we've never messaged).
    struct Reel: Decodable, Equatable, Sendable {
        var user: String
        var items: [Item]
        var start: Int
        var replyRoom: String?

        private enum CodingKeys: String, CodingKey { case user, items, start, replyRoom = "reply_room" }
    }

    /// One photo or video. `id` is Instagram's ID for it.
    struct Item: Decodable, Identifiable, Equatable, Sendable {
        var id: String
        var ts: Int64
        var isVideo = false
        var url: String
        /// A video's still.
        var preview: String?
        var duration: Double?
        var liked = false
        var canReply = false
        var closeFriends = false
        var seen = false

        private enum CodingKeys: String, CodingKey {
            case id, ts, isVideo = "video", url, preview, duration, liked, canReply = "can_reply", closeFriends = "close_friends", seen
        }

        init(id: String, ts: Int64, isVideo: Bool = false, url: String, preview: String? = nil, duration: Double? = nil, liked: Bool = false,
             canReply: Bool = false, closeFriends: Bool = false, seen: Bool = false) {
            (self.id, self.ts, self.isVideo, self.url, self.preview, self.duration) = (id, ts, isVideo, url, preview, duration)
            (self.liked, self.canReply, self.closeFriends, self.seen) = (liked, canReply, closeFriends, seen)
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            ts = try c.decode(Int64.self, forKey: .ts)
            url = try c.decode(String.self, forKey: .url)
            preview = try c.decodeIfPresent(String.self, forKey: .preview)
            duration = try c.decodeIfPresent(Double.self, forKey: .duration)
            isVideo = try c.decodeIfPresent(Bool.self, forKey: .isVideo) ?? false
            liked = try c.decodeIfPresent(Bool.self, forKey: .liked) ?? false
            canReply = try c.decodeIfPresent(Bool.self, forKey: .canReply) ?? false
            closeFriends = try c.decodeIfPresent(Bool.self, forKey: .closeFriends) ?? false
            seen = try c.decodeIfPresent(Bool.self, forKey: .seen) ?? false
        }

        var mimetype: String { isVideo ? "video/mp4" : "image/jpeg" }
    }

    /// What opening a story came to. The app never tries again by itself: each try is one more question to Instagram.
    enum Load: Equatable, Sendable {
        case reel(Reel)
        /// It ended before it could open (the ring was up to a day old).
        case ended
        case offline
        case failed
    }

    /// A photo stays this long; a video plays once, for its length.
    static var photoSeconds: Double {
        #if DEBUG
        if let seconds = DebugFixtures.storyPhotoSeconds { return seconds }  // a UI test can't race five seconds
        #endif
        return 5
    }
    /// An item counts as seen once it has been on screen, loaded, for this long.
    static let seenAfter: Duration = .seconds(1)

    /// How full item `index`'s bar is while `current` shows at `progress` (0…1): bars before it fill only for what
    /// counted as seen (now, or by Instagram's account of it), so a quick skip stays dim.
    static func barFill(index: Int, current: Int, progress: Double, counted: Bool) -> Double {
        if index == current { return min(max(progress, 0), 1) }
        return index < current && counted ? 1 : 0
    }

    /// "now", "12m", "3h": how long ago an item went up.
    static func age(_ ts: Int64, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince1970) - Int(ts / 1000))
        if seconds < 60 { return "now" }
        return seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }

    /// The same, spoken: "just now", "12 minutes ago", "3 hours ago".
    static func spokenAge(_ ts: Int64, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince1970) - Int(ts / 1000))
        if seconds < 60 { return "just now" }
        let (n, unit) = seconds < 3600 ? (seconds / 60, "minute") : (seconds / 3600, "hour")
        return "\(n) \(unit)\(n == 1 ? "" : "s") ago"
    }

    /// "Maya Chen's story, photo, 2 of 4, 3 hours ago, for close friends": where VoiceOver lands in the viewer.
    static func spokenItem(name: String, item: Item, index: Int, count: Int, now: Date) -> String {
        let parts: [String?] = ["\(name)'s story", item.isVideo ? "video" : "photo", "\(index + 1) of \(count)", spokenAge(item.ts, now: now),
                                item.closeFriends ? "for close friends" : nil]
        return parts.compactMap(\.self).joined(separator: ", ")
    }

    /// "Maya" for "Maya Chen": the viewer's words are about one person.
    static func firstName(_ name: String) -> String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    // MARK: Words (the sheet's table)

    /// The notice, shown once ever, before anything is fetched: watching is visible, and as which account. `account`
    /// is nil with one account, where nothing names it.
    static func notice(name: String, account: (name: String, handle: String?)?) -> (title: String, body: String) {
        let first = firstName(name)
        let title = "\(first) will see that you viewed it"
        guard let account else {
            return (title, "Instagram shows people who viewed their story, so you'll be in \(first)'s list. They see your replies and likes too.")
        }
        let handle = account.handle.map { " (@\($0))" } ?? ""
        return (title, "Instagram shows people who viewed their story. You're opening this one as \(account.name)\(handle), the account this "
                + "chat belongs to. Replies and likes come from it too.")
    }

    /// What stands in for the story when it can't show: a title, a line, and whether trying again makes sense.
    static func failure(_ load: Load, name: String) -> (title: String, body: String, retry: Bool)? {
        let first = firstName(name)
        switch load {
        case .reel: return nil
        case .ended: return ("This story has ended", "Stories last 24 hours. \(first)'s finished before it could open.", false)
        case .offline: return ("You're offline", "\(first)'s story will open when you're back online.", true)
        case .failed: return ("Couldn't load \(first)'s story", "Instagram didn't answer. Nothing was marked as seen.", true)
        }
    }

    /// The hint on a picture that opens a story: "Opens it as Alex Studio. Maya will see that you viewed it."
    static func openHint(name: String, account: String?) -> String {
        "Opens it\(account.map { " as \($0)" } ?? ""). \(firstName(name)) will see that you viewed it."
    }

    private static let noticeKey = "story.noticeShown"
    #if DEBUG
    @MainActor private static var demoNoticeShown = false
    #endif

    /// Whether "View Story" has been said once, on any account: "Not Now" doesn't use the notice up. The demo keeps
    /// it for the launch only, like its identities, so it always starts with the notice.
    @MainActor static var noticeShown: Bool {
        get {
            #if DEBUG
            if DebugFixtures.demo { return demoNoticeShown }
            #endif
            return UserDefaults.standard.bool(forKey: noticeKey)
        }
        set {
            #if DEBUG
            if DebugFixtures.demo { return demoNoticeShown = newValue }
            #endif
            UserDefaults.standard.set(newValue, forKey: noticeKey)
        }
    }
}
