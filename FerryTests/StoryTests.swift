import XCTest
@testable import Ferry

/// Stories (design v4): the ring the engine's state gives, its sizes, the viewer's bars and words. Instagram's rules
/// are tested in core/chat (stories_test.go); the engine's output is read here from its golden files.
final class StoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_796_210_000)
    private var nowMS: Int64 { Int64(now.timeIntervalSince1970 * 1000) }

    // MARK: The ring

    func testTheRingFollowsTheEnginesStateAndOurClock() {
        let later = nowMS + 3_600_000
        XCTAssertNil(Story.ring(nil, now: now))
        XCTAssertEqual(Story.ring(.init(seen: false, until: later), now: now), .new)
        XCTAssertEqual(Story.ring(.init(seen: true, until: later), now: now), .seen)
        XCTAssertEqual(Story.ring(.init(seen: false, until: later, closeFriendsUntil: later), now: now), .closeFriends)
        // Seen is grey with no star, whoever it was for.
        XCTAssertEqual(Story.ring(.init(seen: true, until: later, closeFriendsUntil: later), now: now), .seen)
        // Our copy can be a day old: the story's 24 hours end the ring, and the star's own end it sooner.
        XCTAssertNil(Story.ring(.init(seen: false, until: nowMS), now: now))
        XCTAssertNil(Story.ring(.init(seen: true, until: nowMS - 1), now: now))
        XCTAssertEqual(Story.ring(.init(seen: false, until: later, closeFriendsUntil: nowMS), now: now), .new)
    }

    /// The engine's rings for each state of the live run (`engine_stories.json`, written by `go test ./chat -update`).
    func testTheEnginesRingsDecode() throws {
        let rings = try Fixture.engine([String: [IG.Update]].self, "stories")
        let user = "@ig_17841400000000302"
        func ring(_ name: String, at seconds: Double) -> Story.Ring? {
            guard let update = rings[name]?.first, update.kind == "Stories", let state = update.stories?[user] else { return nil }
            return Story.ring(state, now: Date(timeIntervalSince1970: seconds))
        }
        let live = 1_796_230_000.0  // while every one of them was up
        XCTAssertEqual(ring("new", at: live), .new)
        XCTAssertEqual(ring("seen", at: live), .seen)
        XCTAssertEqual(ring("partly_seen", at: live), .new)
        XCTAssertEqual(ring("close_friends", at: live), .closeFriends)
        XCTAssertEqual(ring("close_friends_then_new", at: live), .closeFriends)
        XCTAssertNil(ring("new", at: live + 100_000))  // a day on
        // The newer ordinary story outlasts the close-friends one by 439 s: then it's a plain new ring.
        XCTAssertEqual(ring("close_friends_then_new", at: 1_796_228_869 + 86_400 + 60), .new)
    }

    /// No story any more comes as null (`"@ig_…": null`), which takes the ring away.
    func testAnEndedStoryDecodesAsNoStory() throws {
        let json = #"{"account": "1", "kind": "Stories", "room": "", "stories": {"@ig_2": null, "@ig_3": {"seen": true, "until": 5}}}"#
        let update = try JSONDecoder().decode(IG.Update.self, from: Data(json.utf8))
        let stories = try XCTUnwrap(update.stories)
        XCTAssertEqual(stories.count, 2)
        XCTAssertEqual(stories["@ig_2"], .some(nil))
        XCTAssertEqual(stories["@ig_3"], .some(Story.State(seen: true, until: 5)))
    }

    /// The sheet's table: gap, line (new / seen) and the star's disc at each picture size.
    func testTheRingsSizes() {
        for (size, gap, line, seen, star) in [(28.0, 1.5, 2.0, 1.0, 13.0), (36, 1.5, 2, 1, 14), (52, 2, 2, 1, 18), (64, 2.5, 3, 1.5, 20),
                                              (88, 3, 3, 1.5, 24), (120, 3, 3.5, 1.5, 30)] {
            let metrics = Story.Metrics(size: size)
            XCTAssertEqual([metrics.gap, metrics.line, metrics.seenLine, metrics.star], [gap, line, seen, star].map { CGFloat($0) }, "\(size)")
        }
        // Across: 35 / 33 at 28 pt, 60 / 58 at 52 pt.
        XCTAssertEqual(28 + 2 * Story.Metrics(size: 28).reach(.new), 35)
        XCTAssertEqual(28 + 2 * Story.Metrics(size: 28).reach(.seen), 33)
        XCTAssertEqual(52 + 2 * Story.Metrics(size: 52).reach(.closeFriends), 60)
        XCTAssertEqual(52 + 2 * Story.Metrics(size: 52).reach(.seen), 58)
    }

    // MARK: The viewer

    /// The engine's reel for the live run's first story (`engine_story.json`): a video, then a photo.
    func testTheEnginesReelDecodes() throws {
        let reel = try Fixture.engine(Story.Reel.self, "story")
        XCTAssertEqual(reel.user, "@ig_17841400000000302")
        XCTAssertEqual(reel.items.map(\.id), ["4000000000000000001", "4000000000000000004"])
        XCTAssertEqual(reel.start, 0)
        XCTAssertEqual(reel.replyRoom, "!ig-17841400000000301-1700000000000301")
        let video = reel.items[0], photo = reel.items[1]
        XCTAssertTrue(video.isVideo)
        XCTAssertEqual(video.duration, 20.01)
        XCTAssertNotNil(video.preview)
        XCTAssertEqual(video.mimetype, "video/mp4")
        XCTAssertFalse(photo.isVideo)
        XCTAssertNil(photo.preview)
        XCTAssertEqual(photo.mimetype, "image/jpeg")
        XCTAssertTrue(photo.canReply)
        XCTAssertFalse(photo.liked || photo.seen || photo.closeFriends)  // left out when false
        XCTAssertEqual(photo.ts, 1_796_203_263_000)
    }

    /// Bars fill only for what counted: a quick skip stays dim although a later item shows.
    func testBarsFillOnlyForWhatCounted() {
        XCTAssertEqual(Story.barFill(index: 0, current: 2, progress: 0.4, counted: true), 1)
        XCTAssertEqual(Story.barFill(index: 1, current: 2, progress: 0.4, counted: false), 0)  // skipped in under a second
        XCTAssertEqual(Story.barFill(index: 2, current: 2, progress: 0.4, counted: false), 0.4)
        XCTAssertEqual(Story.barFill(index: 2, current: 2, progress: 1.7, counted: true), 1)
        XCTAssertEqual(Story.barFill(index: 3, current: 2, progress: 0.4, counted: true), 0)  // seen before, but after this one
    }

    func testHowLongAgo() {
        let ms = { (secondsAgo: Int64) in self.nowMS - secondsAgo * 1000 }
        XCTAssertEqual(Story.age(ms(20), now: now), "now")
        XCTAssertEqual(Story.age(ms(12 * 60 + 5), now: now), "12m")
        XCTAssertEqual(Story.age(ms(3 * 3600 + 59 * 60), now: now), "3h")
        XCTAssertEqual(Story.spokenAge(ms(20), now: now), "just now")
        XCTAssertEqual(Story.spokenAge(ms(60), now: now), "1 minute ago")
        XCTAssertEqual(Story.spokenAge(ms(3 * 3600), now: now), "3 hours ago")
        let item = Story.Item(id: "1", ts: ms(3 * 3600), url: "https://example.invalid/a.jpg", closeFriends: true)
        XCTAssertEqual(Story.spokenItem(name: "Maya Chen", item: item, index: 1, count: 4, now: now),
                       "Maya Chen's story, photo, 2 of 4, 3 hours ago, for close friends")
    }

    // MARK: Words

    /// With two or more accounts the notice names the one that will be seen; with one, nothing names it.
    func testTheNoticeNamesTheAccountOnlyWhenThereAreSeveral() {
        let several = Story.notice(name: "Maya Chen", account: ("Alex Studio", "alexstudio"))
        XCTAssertEqual(several.title, "Maya will see that you viewed it")
        XCTAssertEqual(several.body, "Instagram shows people who viewed their story. You're opening this one as Alex Studio (@alexstudio), the "
                       + "account this chat belongs to. Replies and likes come from it too.")
        let one = Story.notice(name: "Maya Chen", account: nil)
        XCTAssertEqual(one.title, several.title)
        XCTAssertFalse(one.body.contains("Alex"))
        XCTAssertTrue(one.body.contains("you'll be in Maya's list"))
        XCTAssertEqual(Story.openHint(name: "Maya Chen", account: "Alex Studio"), "Opens it as Alex Studio. Maya will see that you viewed it.")
        XCTAssertEqual(Story.openHint(name: "Maya Chen", account: nil), "Opens it. Maya will see that you viewed it.")
    }

    func testWhatStandsInWhenAStoryCantShow() {
        let reel = Story.Reel(user: "@ig_2", items: [], start: 0)
        XCTAssertNil(Story.failure(.reel(reel), name: "Maya Chen"))
        XCTAssertEqual(Story.failure(.ended, name: "Maya Chen")?.title, "This story has ended")
        XCTAssertEqual(Story.failure(.ended, name: "Maya Chen")?.retry, false)  // nothing to try again for
        XCTAssertEqual(Story.failure(.offline, name: "Maya Chen")?.body, "Maya's story will open when you're back online.")
        XCTAssertEqual(Story.failure(.failed, name: "Maya Chen")?.title, "Couldn't load Maya's story")
        XCTAssertEqual(Story.failure(.failed, name: "Maya Chen")?.retry, true)
        XCTAssertEqual(Story.Ring.closeFriends.spoken, "new story for close friends")
        XCTAssertEqual(Story.Ring.seen.state, "seen")
    }
}
