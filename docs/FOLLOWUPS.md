# Follow-ups and code smells

What's left to do, found along the way. The numbers are stable: code, CLAUDE.md and the Android repo cite them as
"FOLLOWUPS #N", so a closed item keeps a line below and a new one takes the next free number (73). Items 1–58 were
collected for Ferry (on its Matrix server); those that only applied to the server and its bridge are gone, and their
text is in the repo at tag v1.8. Effort: **S** under half a day, **M** half a day to 2 days, **L** more.

## Open: code and quality

| # | What | Why it matters | Suggested fix | Effort |
|---|---|---|---|---|
| 7 | `AppModel.swift` (930 lines) holds accounts, connections, every thread action, media sends, requests, archive, N1 | Every feature edits it; hardest file to review | Split along its `MARK`s into `AppModel+Thread.swift`, `+Media`, `+Requests` extensions (no new types) | M |
| 8 | `ThreadView.swift` (1339 lines), `InboxView.swift` (748) | Long files mixing several screens' parts | Move `Composer`, `RequestBar`, `RecoveryBar` (already separate structs) to their own file; same for Inbox's `FolderView`/`RequestRow` | S |
| 14 | Status colours have no Increase Contrast variants; a few icons and strokes still use system `.secondary` | DESIGN §11 | Add high-contrast variants in `Tokens.swift`; icons need 3:1 | S |
| 15 | `.gitignore` has no root `/*.png` rule | A screenshot saved at the repo root could be committed, with real accounts in it | Add `/*.png` | S |
| 35 | No DEBUG switch to ignore the Requests card's seen markers | Re-showing the card needs cfprefsd and SpringBoard restarts; the UI test can't assert the card before Requests is opened | `FERRY_DEBUG_RESET_REQUESTS_SEEN=1` clears the markers at launch | S |
| 36 | DEBUG request fixtures are given to accounts by the order the accounts load in, which can vary between launches | Screenshots and tests not reproducible | Assign fixtures by account ID | S |
| 39 | **The app hangs (100% CPU layout loop) when a full accessibility snapshot is taken after scrolling a thread up from its end** | Seen only from XCUITest (any query after `swipeDown` in the thread; idle without one). The LazyVStack's content height flips between two values every frame and never settles. VoiceOver or Voice Control may reach it; normal touch use doesn't | Find the row whose estimate flips (Instruments, AX Inspector); try fixed estimates, or a `VStack` for short windows. UI tests: don't query after scrolling a thread up | M |
| 40 | **Holding the mic freezes the app when the audio route can't start** (simulator with a Mac output that fails): `AVAudioRecorder.record()` blocks the main thread inside AudioToolbox for good | Simulator-only so far (a real iPhone's route starts), but a frozen app is the worst failure | Start the session and recorder off the main actor with a ~2 s timeout ("Couldn't start recording"); the hold rules already allow a late start | S |
| 43 | A prepared video or a recording dropped without sending (thread closed with the attachment still there, app killed mid-upload) stays in `tmp/` | Up to 25 MB each until iOS purges `tmp` | Sweep `tmp/video-*`, `tmp/voice-*` older than a day at launch, next to `MediaCache.trim` | S |
| 44 | The thread's push still jumps to the top when the bars' insets arrive (#17): hidden while the thread waits to appear, not fixed. Older pages no longer move the user's place (1.6.5, `shownFrom`); not re-checked whether a page landing just after the thread appears still flashes | A slow network could show older messages for a moment | Keep the end with `scrollPosition(id:anchor: .bottom)` + `.scrollTargetLayout()`, or don't page back from the hidden first layout (it runs at offset 0, so the top spinner always shows) | M |
| 45 | `testThreadOpensAtTheBottomAfterColdLaunch` takes the first two chats with nothing unread, by position | On a simulator with other accounts it could open a chat that isn't a dummy's | Pick the two dummy DMs by name (passed in like `FERRY_UITEST_SEND_CHAT`, not hard-coded: real names stay out of git) and skip when either is unread | S |
| 46 | "Start a chat" from a group member (T3) | The member list is read-only (`PersonCard` has only "Open in Instagram"); DMing someone from a group means searching for them in New Message | A button on `PersonCard`: our DM with them if we have one, else `IGOpenDM` as the group's account (one Instagram request, like N1) | S |
| 47 | An unnamed Instagram group is called "Instagram chat" (`core/chat/chat.go`, when the thread has no title) | Not checked: no group exists on the dummies | Check a real unnamed group first; if so, name it from its members ("Theo, Maya and 2 others") | S |
| 50 | UI test logs show `Adding 'UIKitToolbar' as a subview of UIHostingController.view is not supported` once per launch | Nothing visible breaks, but UIKit warns of a broken hierarchy | Bisect the toolbars (the inbox's bottom bar with search and compose is the likely one); recheck on the next iOS | S |
| 52 | The thread's start block repeats the AccountTag that the header shows too | Two tags at the top of a short thread; the composer says it as well | Decide with the designer; dropping it is one line in `ThreadView.top` | S |
| 55 | The icon is three PNGs; iOS 26's "Clear" Home Screen style and Liquid Glass depth come from an Icon Composer `.icon` | Under Clear, iOS derives the icon from the light PNG | Build the `.icon` from the four shapes (tile, wave, hull, bubbles) in Icon Composer; it would replace the PNG part of `make_icon.swift` | M |
| 56 | `make_icon.swift` and `FerryPath` each parse the SVG subset (M H V C Z, ~25 lines twice) | The script can't import app code (it runs as `swift scripts/make_icon.swift`); it checks the app's path data is the SVG's, but not that both parsers agree | Fine while the subset stays this small; if it grows, generate `FerryShape.swift` from the script instead | S |
| 57 | `testThreadOpensAtTheBottomAfterColdLaunch` failed once in two full runs (2026-10-15): after Back, the second read chat's row wasn't found within 5 s | Flaky smoke test | Re-find the row by its label after Back instead of by index among read rows, or wait longer | S |
| 58 | At accessibility text sizes Welcome's legal line sits at the end of the scroll content, so VoiceOver reads it before the pinned button, not after (DESIGN O1's order 4–5) | Minor order difference at AX sizes only | `accessibilitySortPriority`, or accept the visual order | S |
| 59 | A reaction pill's tap target is its 24 pt capsule | DESIGN §11 asks 44 pt for reaction pills | A `contentShape` with a negative inset around `ReactionPills` | S |
| 60 | In dark mode a group pill's faces nearly vanish: their grey and their 1.5 pt `reactionBackground` ring match the dark pill | A stack reads as loose letters | A ring in a colour that contrasts with the pill in both appearances | S |
| 62 | A group pill wider than the screen (about 5 emoji with faces) still runs off it | Rare: about 15 people reacting | Past the available width, fall back to DM-style counts ("❤ 3") | S |
| 65 | The story viewer opens with the cover's own slide, not growing out of the picture (DESIGN M3), and at the largest text sizes the time doesn't move under the name | Polish the design sheet draws | `.navigationTransition(.zoom)` from the ringed picture (each place needs a `matchedTransitionSource`); a `ViewThatFits` in the viewer's header | S |
| 67 | Stories, in the engine: an item skipped and watched later isn't sent as seen (only items past Instagram's seen time are, `StorySeen`), and a group member we have no chat with can't be replied to | We're missing from that item's viewers; no reply field there | Check live whether a "seen" for an older item moves Instagram's seen time back, then send those too; try the reply's `recipient_users` form (no thread yet) between the dummies | S |

## Open: needs a live check

| # | What | Why it matters | Suggested fix | Effort |
|---|---|---|---|---|
| 5 | A private account's reel never seen live | Its card rests on a hand-made event | Share one from a private account to a dummy that doesn't follow it | S |
| 6 | No real request ever handled (D11) | Accept, no "Seen" and reply-accepts are proven only on DEBUG fixtures and a forced request (`IGCore.setDebug`) | A third Instagram account writing to a dummy | S |
| 24 | Groups (sender names and avatars, "From …" for VoiceOver, reply quotes, Chat Info's members) are built and checked on the DEBUG group only (`FERRY_DEBUG_GROUP`, `GroupTests`): the dummies can't form one | Real groups may differ from the hand-made shape: unnamed groups (#47), large groups | Open a real group and check names, avatars, the reply caption and Members against Instagram; then capture a scrubbed one as a fixture | S |
| 26 | Deleting a request: whether the requester sees "Seen" | The engine doesn't mark the chat read before `IGDeleteThread`, but Instagram's side is untested | Check once with a real request (#6) | S |
| 51 | The player's failed state for a **share** (Try Again beside Open in Instagram) never seen on screen | Built in design v3, seen only for a plain video | Look once by hand with `FERRY_DEBUG_PLAYER_FAILS=1` on a reel | S |
| 54 | Not yet recorded on a phone: the launch screen's white status bar (`UIStatusBarStyleLightContent`, DESIGN §18.2 "verify on device"), the icon among real wallpapers, Low Power Mode holding Welcome still (unit-tested rule; the simulator has no Low Power switch) | Device-only behaviour | One cold launch on the iPhone in light and dark; Welcome with Low Power on | S |
| 69 | iOS 18 (D24) on the iOS 18.6 simulator (installed by hand: Xcode 27.2's download list has none): the unit tests and every UI test pass but one. Held on the "New messages" line while messages arrive, a tap on the jump button within about 0.7 s of a new one is lost (the line's re-pin, 3 of 3; 1.4 s later it works; iOS 27.2 never), so `testUnreadOverflowOpensOnTheLineOrAtTheEnd` fails there. Also on 18: rows keep their chevron (`navigationLinkIndicatorVisibility` does nothing there), the bottom bar of Welcome and Onboarding is always frosted, no subtitle under the inbox title | Nothing has run on an iPhone on iOS 18 yet, and no login has gone through the new `WKWebView` on any version | A debug build on an iPhone on iOS 18 with `FERRY_DEBUG_DEMO=1`, then one login on a dummy (the user, by hand); if the lost tap matters, the jump button outside the scroll view | S |
| 70 | The story tray (`chat.TrayRings`) was only seen with one person in it: an account that follows hundreds may get a long answer, a first part only, or another order | Rings below the first page rest on it. A tray cut short only leaves some rings as old as before; nothing is removed by it | Read it once on an account that follows many, when a test account does; count the entries and the bytes | S |
| 71 | What the tray says once a story is deleted (or ended) wasn't tried: a person missing from it may just not be followed, so their ring stays until its 24 hours end or their chat is read | A deleted story keeps its ring for up to a day; a tap says "This story has ended." | Delete a dummy's story and read the tray again; if the person is simply gone, drop the ring of anyone a tray has listed before | S |

## Deferred by decision

| # | What | Why it matters | Suggested fix | Effort |
|---|---|---|---|---|
| 18 | Hidden requests vs Requests | The engine reads `PENDING` and `SPAM` but shows both as requests | A collapsed "Hidden" section at the end of Requests (DESIGN I2) | S |
| 19 | Notifications, app-icon badge (D6) | Messages only show when the app is open | Catch-up notifications from Mozilla's push queue shipped in 1.6 and were removed in 1.6.3: Instagram's web push hardly ever arrived ([PLAN-push.md](PLAN-push.md)). Left: a relay to APNs, only if web push proves reliable | L |
| 22 | Account identity (name, colour, mark, order) is local `UserDefaults` | Lost on reinstall | Keep it in the Keychain, which a reinstall keeps, next to the session | S |
| 28 | Not built: mute, pin, message search, new groups (DESIGN T1, I1) | — | Pick from here when wanted | — |
| 31 | Moving a chat to Primary or General from the app (DESIGN I1/I3) | Only Instagram moves chats; the app follows | Capture Instagram's web request for it first | M |
| 32 | "Business" or "Creator" in Accounts (DESIGN §4.4) | Accounts says "Professional · Primary and General"; Instagram's viewer says nothing finer | Find a field that tells them apart (e.g. `is_business_account`) in a capture | S |
| 72 | Rings of people the account doesn't follow, in chats below the inbox's first page | The story tray (2026-12-22) only lists people the account follows, so these rings stay as old as the launch or their chat's last read | Read a page again when it's scrolled to and its rings are over a minute old: one read per page looked at. Instagram's page cursors may not last that long: try it first | M |

## Closed (kept so their numbers resolve)

| # | What | Closed |
|---|---|---|
| 10 | Contact handles missing on the bridge's ghosts until it updated them | Moot without the bridge; the DEBUG group's handle-less member mirrors that shape |
| 16 | `Timeline.reduce` cost | Measured 2026-10-14: 1.5 ms median over 495 real events (`TimelineCostTests` fails past 16 ms); no memoizing |
| 17 | The thread opened at the top, then jumped and bounced (the bottom pin) | Fixed 2026-10-14 and 2026-10-15: the thread follows its end and stays hidden until it rests there (CLAUDE.md "The thread's bottom pin"); the jump is masked, not removed (#44) |
| 25 | No media cache cap | `MediaCache.trim`: 500 MB, trimmed to 400 MB (`MediaTrimTests`) |
| 34 | A thread opened slightly short of its end | Fixed with #17 |
| 49 | `AccountAvatar` drew its ring outside its frame, so layout never counted it | Gone with the ring (1.10, design v4): the frame is the picture |
| 66 | Stories as built (1.10) had only run on made-up data and captures | Checked live 2026-12-03 (the spike's "Built"): ring, viewer, "seen", like, reply and its echo, the grey ring after the newest item, "Load video" on a shared story |
| 68 | Stories and the App Store text, the review notes and PRIVACY.md | Updated 2026-12-03 for 1.10 (APP-STORE.md "Version page (1.10)", PRIVACY.md "Stories you watch"); App Store Connect is typed in by the user. Android's viewer: PLAN-android §7b |
| 53 | Welcome's bubbles: the user's own first two accounts or fixed samples | The build's behaviour (your accounts once there are any) kept; DESIGN O1 says so since 2026-11-18 |
| 61 | A tapped notification for a chat in Requests or General opened the inbox | Gone with the notifications (1.6.3) |
| 63 | SwiftUI's `<OnScrollGeometryChange Modifier> tried to update multiple times per frame`, once per thread open | Left as is (2026-10-27): SwiftUI's own layout in the push's first frame. Harmless, but never trust the action's `old` (#64) |
| 64 | An unread chat that overflows by a lot opened at its end, not on the "New messages" line (iOS 27.2) | Fixed 2026-11-01 (1.6.4): compare with the last `new` seen (`pin.edge`), decide from measured heights (`pin.heights`), `BottomPin.jumping` (CLAUDE.md) |
