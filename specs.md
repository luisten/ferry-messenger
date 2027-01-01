# Ferry Messenger: as-built behaviour

What the app does today, screen by screen: Ferry Messenger 1.8 (inbox v2, design v3) on `core/`, with no server
([docs/PLAN-core.md](docs/PLAN-core.md); its "Done" blocks hold the live checks with the two dummies). Screen IDs are
[DESIGN.md](docs/design/DESIGN.md)'s; where this list and the design differ, this list is what's built.

## Rules that hold everywhere

| Rule | Detail |
|---|---|
| Color means account | Chrome is monochrome. Each Instagram account has a name, one of 8 colors and a one-character mark, shown on rows, chips, bubbles, tags and the composer. Unique per account; stored on the device (`UserDefaults`). |
| A ring is a story | A ring around a picture means that person has a story up (solid: new; thin grey: seen; a small green star: new, for close friends). No picture of yours has a ring; the account's mark says whose it is. |
| A chat belongs to one account | `split_portals`: one Instagram thread seen by two of your accounts is two chats. The composer says "Message as X"; there is no account choice when sending. |
| Which threads are chats | Every thread in each account's Instagram inbox (Primary, General, Requests), loaded page by page at launch. |
| Requests send nothing | Opening a request sends no "Seen" and no typing. Only Accept, Delete or a reply send. |
| Instagram credentials never touch the app | Login happens on instagram.com in a throwaway web view; the app keeps only the session's cookies, in the Keychain (one item per account). |
| Live only while open | Each account's socket runs while the app is active. In the background every socket closes and nothing retries or pages (`IGPause`); on return they reconnect and Instagram's client catches up, with no index reload (`IGUnpause`). No push (D6; 1.6's catch-up notifications were removed, [docs/PLAN-push.md](docs/PLAN-push.md)). No local store beyond Keychain + `UserDefaults` (D8): every launch reloads the inboxes from Instagram. |
| Media on tap | Thumbnails load as rows appear; full media downloads only when tapped, to `Caches/media`, and plays from that file. The folder stays under 500 MB: past that, the least recently opened files go first, down to 400 MB. |
| Order and unread | Newest **message** first (not newest event), or a draft written since then (as in Telegram: the chat goes back to its place when the draft is sent, cleared or the app is quit). A reaction to your message counts as one, as in Instagram (checked live 2026-11-11): the chat comes to the top, unread, previewed "Liked a message" (❤) or "Reacted 😂 to your message", and goes back when they remove it; it's no row in the thread, and your own reactions don't move the chat. A chat is unread while its newest message is incoming and newer than our "Seen", or it's marked unread on Instagram. Requests, archived and General chats don't count toward the main list's or chips' unread. |
| Primary/General | Business and creator accounts (`is_professional_account`) have Instagram's two tabs: their main list is **Primary**, and chats in **General** on Instagram sit in General (Folders menu), from the start and as Instagram reports moves. Moving chats is done in Instagram. |
| Read receipts | Opening an unread chat (and each new incoming message while it's open and the app is active) sends "Seen" on the newest incoming message, and the chat reads as read at once. A re-read of the thread that Instagram answered before that "Seen" arrived can't make it unread again (only "marked unread" can). Typing is sent at most once per 20 s. |

## Onboarding (O1–O6)

Shown when no Instagram account is stored.

| Screen | Behaviour |
|---|---|
| O1 Welcome | "The crossing" (D19). Wordmark "Ferry" (SF Pro Rounded Bold 48, grows with Dynamic Type up to 62), the headline on two lines, then a picture: the icon's white ferry on a calm sea (a haze, a sea band with a wavy lower edge, two swell lines, a wake) carrying two bubbles with marks: your first two accounts in your order, in their colours; with one account, a sample that shares neither its colour nor its mark rides behind it; before any account, Ocean "A" and Ember "S". The ferry glides in, the bubbles board, then it bobs and rolls while the swell drifts (≤ 30 fps). Still (drawn at rest, no entrance) under Reduce Motion or Low Power Mode; paused while the app isn't active or a later step covers it. Increase Contrast: no haze, full-strength swell. Then the three promises in a centred column, "Connect Instagram account" and "Not affiliated with Instagram or Meta." on the plain background; the sea's colours appear nowhere else in the app. At accessibility text sizes the picture shrinks to 70% and the legal line moves to the end of the scroll. VoiceOver: one header ("Ferry. All your Instagram DMs. None of the feed."), the picture as one image ("A ferry carrying messages across calm water."), the promises, the button. |
| O3 Connect | instagram.com in a non-persistent web view (see Accounts). |
| O4 Connecting | The account's avatar on a grey deck (the icon's hull over a wave); avatar and deck bob while the first sync runs, with O1's motion rules. Logged in ✓ → connected as @handle ✓ → syncing (indeterminate, counts chats as they arrive); checkmarks and the failure glyph in the status colours. Continue unlocks at step 2. Errors: "Couldn't finish connecting", Try Again, Copy details. |
| O5 Name this account | Inline title with a ✓ (Save) in the bar; name, 8 swatches (2×4), mark; live preview; taken colors show their owner's mark and can't be picked, a taken name or mark says so. "Add another account" is the last row. All swatches and the Mark field fit on the first screen. Defaults: Instagram name, next free color, first free letter. |
| O6 Add another? | After the first account only: your account's avatar and a dashed "+" seat side by side (never overlapping, design v3) on one deck, "Connect another account" or "Not now". |

With an account stored, the app opens on the inbox.

## App icon and launch screen

| What | Behaviour |
|---|---|
| App icon | "Two aboard", Deep water (D19): a white ferry carrying two bubbles over a wave, on a petrol-blue sea gradient. Dark: the ferry and wave in sea blue under white and foam bubbles, on iOS's backdrop. Tinted: greys iOS tints. Rendered from `docs/design/ferry-icon-color*.svg` by `scripts/make_icon.swift`. |
| Launch screen | Static (`UILaunchScreen`): the mark centred at 120 pt on sea blue `#12536D` with a white status bar; black with the dark icon's mark in dark mode. iOS cross-fades it into the first screen (cold launches only). |

## Inbox (I1), search (I5)

- **Toolbar:** account stack (design v4) opens Accounts: your accounts' avatars **side by side**, 30 pt each, 6 pt
  apart, in one 44 pt glass capsule of its own (the toolbar's shared glass is hidden), 44, 80 or 116 pt wide. Up to
  three accounts show; from four on, the first two in Accounts order and a grey "+N" disc. Each picture has one badge:
  with two or more accounts its account's mark, and in the mark's place a 14 pt warning triangle (signed out or
  erroring) or a spinner (connecting, syncing, reconnecting); a hidden account's goes on "+N", where needs-you wins.
  No picture of yours has a ring anywhere in the app: a ring is a story. VoiceOver: one button,
  "Accounts: Alex, Alex Studio, and 2 more. Alex Studio needs attention." (connecting accounts: "… is connecting.").
  Inline title "Chats", or in an account scope the account name over "@handle" ("@handle · Primary" for a professional
  account; just "Primary" with three or more accounts, where the stack leaves the title about 116 pt); **Folders** menu
  top right. Bottom bar: search field and New Message.
- **Scope bar** (2+ accounts, pinned under the title, rows scroll under it): All plus one chip per account in your
  order, with unread count, or a glyph for needs-attention / connecting. Remembered per scene. An account scope tints
  the screen with its color; a removed account's scope falls back to All.
- **Folders menu:** General (only in a scope with a professional account, or with any General chat; "N unread"),
  Requests ("N waiting") and Archived; subtitles only when non-zero. Each pushes that folder for the current scope.
  Badge (label color, hidden at 0): new requests in scope plus unread General chats in scope.
- **Requests card** (first row): while the scope has requests newer than the last time Requests was opened in All or
  in their account (a local time per scope in `UserDefaults`; nothing is sent; a new message in a request counts).
  "N message requests" and the requesters' names (with account marks in All), no message text; opens Requests, never
  a thread. VoiceOver: "2 message requests, from Lena Ortiz and crypto.wins.daily. Opens Requests." General never gets
  a card.
- **Rows:** avatar (with the account mark in All; a group without a photo shows two of its people, one over the other
  with a ring cut out between them, those with a picture first; with fewer than two others the people glyph on a light
  grey disc, never its name's initial; a person with a story up has its ring, and that ringed picture is a button of
  its own that opens the story as the row's account, while the rest of the row opens the chat and a hold or a swipe
  anywhere is still the row's: [Stories](#stories-m3)), name, time ("9:41", "Yesterday", weekday, date), two-line preview
  ("You: …", "You sent a reel by @author", media symbols; a story reply or reaction shows what was sent after the
  story's symbol; in groups the sender's first name, "Theo: …", or no name
  when the thread doesn't name them, never an ID), "typing…", "Draft: …" ("Draft:" in `.statusError`; what the composer holds: its text, else
  "2 photos"; typing wins), unread dot. Swipe left or
  long-press: Archive. Swipe right or long-press: Mark as Unread on a read chat (the dot and the counts, VoiceOver
  "marked unread"), Mark as Read on one marked so; opening it reads it. This iPhone only, like Archive: Instagram's
  web API has no request for it (2026-11-12), so Instagram's apps still show it read, and opening it sends no "Seen".
- **Banner** (one at a time, most fundamental first): "Can't reach Instagram" (2 failed connects in a row with no
  account connected), one account signed out ("Log in" → A3) or erroring, a reconnect lasting over 2 min, "N
  accounts need attention" ("Open" → Accounts). Layout: the account's avatar, then the title and body at full width,
  then the button and "Later" in a row under them (small). "Later" hides an account banner until the next launch.
  Warning haptic when an account drops while the app is open.
- **States:** redacted placeholder rows until the first inbox loads; "Can't reach Instagram" + Try Again if it never comes;
  empty per scope ("All caught up" when everything is archived or in General, with "Open Folders, top right").
- **I5 search:** filters by chat name in the current scope, ignoring case and accents; finds archived chats, not
  requests. Nothing is sent to Instagram.

## Requests (I2), General (I3), Archived (I4)

- **I2:** opening it (and leaving it) marks its requests as seen for the card and badge. In All with 2+ accounts, one
  section per account. Rows have Delete and Accept. A dismissible explainer (once).
  - **Accept:** the chat moves to Chats at once with "Accepted. This chat is now in X."; it goes back to Requests if
    Instagram refuses (alert).
  - **Delete:** confirmation ("It's deleted from @handle's Instagram inbox too. They may see it as read."); the chat
    hides at once and goes when Instagram has deleted it (this account only). No "Seen" is sent first; whether
    Instagram shows one is untested.
- **I3:** General chats in scope (marks in All), newest first; swipe or long-press Archive. Empty: "Nothing in
  General". No "Move to Primary": moving chats is done in Instagram.
- **I4:** archived chats in scope; swipe or long-press Unarchive. Archive is on this iPhone only (`UserDefaults`;
  Instagram isn't told, and a reinstall forgets it); a new message brings the chat back by itself.

## New message (N1)

From chips first (preselected in an account scope; in All, search stays off until one is picked). The To field
searches Instagram as that account: 300 ms after typing stops, 2+ characters (each search is an Instagram request).
A result you already have a DM with shows "Open chat" and opens it without asking Instagram; for anyone else the app
asks Instagram whether a DM exists (and opens it), else opens a new chat with the composer focused. That chat exists
only on this iPhone until the first message, which makes the thread on Instagram; then it's an ordinary chat. One
recipient, no groups.

## Thread (T1)

- **Header:** one 44 pt glass capsule (its own glass; the toolbar's shared one is hidden): avatar (28 pt), name over a
  small AccountTag (account name only; at large text the mark and first word, then the mark); tap → Chat Info. The
  thread's scroll edge under the toolbar is **hard**, so photos and our coloured bubbles don't show through behind it
  (design v3: the tag was unreadable over media). With one account there's no tag. While the person has a story up,
  the picture has its ring and is a second target (a 44 pt circle on the capsule's rounded end) that opens the story;
  the name still opens Chat Info. ⋯ menu: View Story (while one is up, "as X" under it with two or more accounts),
  Chat Info, Open in Instagram (when the contact's handle is known), Archive/Unarchive.
- **Timeline:** bubbles in the account color (ours) or grey (theirs), grouped runs, the time in each bubble (a dark capsule on photos, videos and cards; beside an emoji alone), a day chip where each day starts ("Today", "Yesterday", the weekday within a week, then "Mon 3 Nov"; a glass capsule, never a bubble's grey; a new day starts a new run) and the same chip floating at the top while the user scrolls (not while that day's own chip is at the top; hidden from VoiceOver), gone 1 s after the scroll stops, reply quotes (fetched
  if outside the window), reactions (one per person), "Edited", "You unsent a message" tombstones, typing bubble. Web
  links in a text ("https://…", "www.…", a bare domain; http(s) only) are underlined in the bubble's text colour and open
  on a tap; a hold is still the bubble's, and VoiceOver offers each as an action ("Open example.org"). **Chat
  events** are a line across the thread (`.footnote`, grey, centred; no bubble, menu or status): Instagram's own ("Sam
  named the group Weekend", "… left the group", calls), and anything the app can't show, "Sam sent a message Ferry can't
  show. Open Instagram to see it." ("a poll" when Instagram's content type says so). In the inbox the event as it is, or
  "Sam sent a poll". Status line under our last message: Sending… / Sent / Seen (Instagram has no "delivered"); failed:
  "Not sent. Tap to retry". Reactions are a capsule on the bubble's bottom edge (emoji, and a count when more than one);
  a tap lists who reacted with what (face, name or "You", emoji). A chat that opens unread shows a **"New messages"**
  line (hairlines, `.caption` semibold grey; a VoiceOver heading) above the first message from someone else after our
  "Seen" and after our own last message; it starts a new run, stays while the chat is open and goes once we reply. Older
  history loads at the top; at the very start a **start block**: the chat's avatar (64 pt), its name (`.title3`
  semibold), "@handle" in a DM (when known) or "N members" in a group, the AccountTag, 22 pt above and 20 pt below;
  "You're messaging from X." only while the chat has no messages (otherwise the composer says it). Opens on the newest
  message (also the first open after launch) and stays on it as rows, the keyboard or the typing bubble change its size,
  until you scroll up; a chat shorter than the screen sits at its bottom. When what's new overflows the screen by more than a quarter of it, it opens with the "New
  messages" line near the top instead, under the last message you'd read, and holds it there the same way until you scroll, reply, attach or tap a quote; by
  less, it opens at the end (the line goes under the header), so the newest message is never cut off by the composer.
  A **jump-to-newest button** (44 pt glass circle, `chevron.down`, never the account's colour; "Jump to newest
  message") sits bottom-right above the composer and keyboard while the thread rests away from its end: held on the
  line, or after a scroll that stopped more than 60 pt up. It hides near the end; a tap goes there (animated, not
  under Reduce Motion), as does a send from this device (our own message sent from Instagram's app or website doesn't
  move the thread). Nothing scrolls when a message arrives while you're up the thread: the button counts what
  others have sent since it appeared (not chat events; a capsule with the number, monospaced, "99+" at most, no red
  badge; VoiceOver "3 new messages"); a chat that opens on the line starts with no count. The bubbles appear (a 0.15 s fade, none under Reduce
  Motion) only once the thread rests there under the bars with no older page loading, so the push never shows it
  jumping; at the latest after 1 s or on touch. Only a new last message animates; older pages land without animation.
  The top spinner loads one older page each time it comes into view. The page appears once the scroll has stopped (a
  fling's bounce shows the spinner until then) and goes in above what you're reading, which doesn't move: the spinner
  leaves the screen and the next page waits for you to scroll up again. It pages on by itself only while it still
  shows (a window shorter than the screen) or while the thread holds the "New messages" line it hasn't reached yet.
- **Groups:** the sender's display name (`.caption`, grey: never an account
  colour) above the first bubble of each run of their messages, their avatar (28 pt, the initial without a picture)
  beside its last bubble, every incoming bubble indented for it (tombstones too, without either; chat events are
  neither: they span the thread and end a run). Our own messages
  get nothing, as in DMs. A reply that starts a run says "Sam Lee replied to Theo" instead of a separate name.
  A tap on someone's picture opens their card (sheet, medium): picture at 120 pt, name, @handle, Open in Instagram.
  Each reaction shows the faces of who chose it (16 pt, stacked, up to three, then "+N"; ours is our account's
  picture); VoiceOver: "👍 from Theo, Maya and you". Under the newest message (right-aligned, `.caption2` grey) "Seen
  by Maya", "Seen by Maya and Sam", "Seen by Maya, Sam + 2", or "Seen by everyone" once all of three or more have:
  everyone but us and its sender whose "Seen" is at or past it, first reader first; under our own newest message
  it replaces "Seen".
  VoiceOver reads every incoming group bubble as "From Theo Park, …" and skips the visible name and avatar. Names
  come from the thread (Instagram always names its participants). DMs look exactly as before.
- **Long press** (0.3 s on any bubble or card, where a shorter touch is still the card's tap; a sheet fitted to its
  content; VoiceOver: "React or reply" on any bubble): one line naming the
  message ("Jonas: These are amazing…"), a big row of the last six reactions used on this device (any account; a new one
  goes first and the oldest drops off, so nothing moves under the thumb; ❤️ 😂 😮 😢 🔥 👍 until then; ours circled,
  and in the last place when it isn't one of them) and "+" (the system emoji keyboard, search and skin tones: the first
  emoji picked reacts; hidden without that keyboard). Instagram takes any emoji, one per person: the same again
  removes ours, and "❤" counts as "❤️" (Instagram drops the variation selector). No reactions in a request or on ours
  still sending. Then the actions: Reply, Copy, Edit (own text, within 15 min, at most 5 edits), Share All ("3 photos": photos sent together; downloads them all,
  then the share sheet, whose "Save 3 Images" asks for Photos access once), Open in Instagram (shares), Unsend (own;
  confirmation, removed for everyone), Delete (a failed send that never reached Instagram). Double-tap = ❤️. **Swipe left** on any message (ours too, not in a request, a tombstone or one still sending) to reply: the row follows the finger with the reply arrow coming in from the edge, a haptic at 60 pt says it will fire, and letting go past it opens the reply bar (VoiceOver: a "Reply" action). A vertical drag stays the thread's scroll.
- **Composer:** account avatar (tap: "This chat belongs to X. Replies always come from this account."), "Message as
  X", counter from 900 characters, Send off past 1000. Reply and edit modes show a bar with ✕. With the field empty
  the mic sits where Send is. Everything in it (text, reply, edit, attachments, a request's "Reply instead") stays
  when the chat or the app is left, until it's sent, cleared or the app is quit (`AppModel.composers`, memory only;
  Remove Account drops the account's).
- **Photos and videos:** `+` opens a menu, Take Photo or Video (iOS's own camera, full screen; what it takes waits
  above the field like a picked item) and Choose from Library (the photo picker: up to 10 images and videos, in the
  order picked); without a camera (the simulator) it opens the picker straight away. Copied
  ones paste: while the field is focused and the clipboard holds a photo or video not yet pasted, the system's Paste
  button shows above it (no "Allow Paste" prompt; a plain text field offers Paste only for text). One item waits above
  the field ("Video · 0:12" with its thumbnail); several wait as a row of thumbnails, each with its ✕, and go one
  message each, in their order, one upload after another (Instagram's web send takes one attachment per message, so
  not as Instagram's own set). Each sends with an upload ring (tap cancels; a failure says "Not sent. Tap to retry.");
  text typed with it goes as its own message (Instagram drops captions). Photos go as a JPEG (≤ 2048 px, ≤ 8 MB, no
  metadata). Videos stay files: an mp4/mov within 25 MB (25,000,000 bytes, the bridge's limit, kept) is only
  remuxed to drop its location, anything else is re-encoded to H.264 MP4 at 1280×720, then 960×540, then 640×480
  until it fits; otherwise "This video is too long to send to Instagram. Trim it first." The `m.video` carries size,
  pixels, duration and a JPEG thumbnail (≤ 720 px) for our own card. Our sent file is filed in the media cache, so
  it opens without a download.
- **GIFs:** an animated GIF from Photos stays a GIF ("GIF" in the bar; written again frame by frame, no metadata,
  ≤ 8 MB), and Instagram makes it one of its own GIFs, so the other person sees a GIF. A message that is nothing but an
  `https` link to a `.gif` or `.webp` ("Copy image address") is fetched only when you tap Send ("Getting GIF…", ✕ puts
  the link back, ≤ 20 MB) and goes as that GIF; anything that doesn't load as an animated image goes as the link.
  Links to GIFs that others send stay links (the user's call: no fetching what someone else linked). No GIF search
  (no outside service).
- **Voice notes** (AAC `.m4a`, mono, 44.1 kHz; the microphone gets ready from the touch, unless another app is playing
  audio), recorded with a red dot, the time and a level meter: **tap the mic** to record hands-free (the user's call,
  2026-10-21: a tap used to be only a "Hold to record" hint): the mic becomes Send (the account's fill) and the strip
  starts with a red trash, which cancels ("Cancelled", medium haptic), and ends with Stop: the recording then waits to
  be listened back to (play/pause, the voice notes' bars to seek, its length) before Send or the trash. Or **touch and
  hold**: after 0.3 s it records; lift to send; slide left 120 pt to cancel at once; let go under 1 s and it carries on
  hands-free. Either way it's sent as a reply when replying, at 5 min by itself, and Send under 1 s drops it ("Too short
  to send" in the field for 2 s). Sent to Instagram as a voice clip (`audio/mp4`, no waveform). The first tap or hold
  asks for the microphone; when it's off, an alert explains and opens Settings. VoiceOver: activate to start, then Send,
  or the "Cancel recording" action.
- Photos, videos and voice notes aren't offered while editing or in requests (`AppModel.sendMedia` refuses them
  there too).
- **Signed-out account:** the composer is replaced by "X is signed out" + "Log in again".

## Request thread (T2)

The composer is replaced by a bar of about 150 pt: "@handle wants to message" with the AccountTag at the end of the
line (under it when both don't fit; display name until the handle is known; VoiceOver reads "… wants to message X.";
with one account there's no tag and it reads "@handle wants to message you."),
"They won't see that you've read this until you accept.", Delete and Accept (44 pt), and "Reply instead · replying
accepts".
Reply instead opens the composer under "Replying accepts the request."; ✕ goes back. Sending moves the chat like
Accept. Failures show an alert.

## Chat info (T3)

Contact avatar (with the person's story ring; a tap on a ringed picture opens the story), name, @handle (from the thread), **Account** with its AccountTag (and your @handle when it fits), **Folder: General** for a chat in General,
"Replies always come from this account.", Open in Instagram (when the handle is known), Archive.

Groups: the group's avatar (two of its people without a photo, as in the inbox) and name over "N members", Account,
then **N Members**: avatar, display name and @handle, sorted by name; you last as "You" with your account's avatar (and
its mark, with two or more accounts) and its @handle. Members with a story up have its ring ("You" never does). A tap
on someone else opens their card (as in the thread): picture (120 pt, with the ring), name, @handle, Open in Instagram
and, while their story is up, **View Story** in the account's colour over "Opens as [tag] · Maya will see that you
viewed it." (two or more accounts); the viewer opens over the card and closes back to it. Source: the thread's participants.
Footer: "To add or remove people, use Instagram." No other actions on members.

## Stories (M3)

Stories of the people you chat with (1.10; design v4). Not a feed: one person's story at a time, opened from their
picture, then back to where you were. Never your own, never anyone you have no chat with.

- **The ring.** Instagram says who has a story up, and whether this account has seen it, with every inbox page and
  every chat it sends: the ring costs no request, and is as fresh as the last time the inbox loaded or the chat was
  opened (nothing live tells of a new story). Solid ink: new. Thin grey: seen. The new ring with a small green star
  at the top right: new, for close friends. A story lasts 24 hours and the app's own clock ends its ring. Sizes at
  each picture: DESIGN §3.8. It shows on a person's picture wherever it appears in a chat they're part of: inbox rows
  (General and Archived too), the name bubble, the start of a chat, Chat Info, a group's members, their card, and
  beside their messages in a group. Never on a group's own picture, in Requests or a request, in search results or
  New Message, or on your own pictures.
- **Opening.** A ringed picture opens the story in the inbox, the name bubble, the start of a chat and Chat Info; in a
  group, a face or a member row opens the person's card, which has View Story; a chat's ⋯ menu has it too. The account
  that watches is the chat's. One read on Instagram per open, none when the story has ended by the app's clock.
- **The notice.** The first time a story is opened, ever: "Maya will see that you viewed it", naming the account with
  two or more, before anything is fetched. View Story goes on (and it never shows again); Not Now, ✕ or a swipe
  closes and sends nothing, and it shows again next time.
- **The viewer.** Black, a bar per item on top, close at the top left, the person's picture and name and how long ago
  ("now", "12m", "3h"), a green star beside the time on a close-friends item, a sound button on a video. A photo stays
  5 seconds; a video plays once with sound. Tap the right two thirds for the next item, the left third for the
  previous (the first one starts again); hold to pause and hide everything but the story; swipe down or up to close.
  After the last item it closes back to where it was opened. It opens on the first item Instagram doesn't have as seen.
  VoiceOver and Switch Control get Previous, Pause and Next buttons and nothing moves on by itself; under Reduce
  Motion photos wait for a tap and the running bar is drawn full; a keyboard has the arrows, space and Escape.
- **Seen.** An item counts as soon as it shows, loaded, as in Instagram's app, or on a like or a reply: then the
  other person sees the chat's account in that item's viewers. One skipped while it was loading sends nothing and its
  bar stays dim; the "seen"s go out one at a time, in the order the items showed. Instagram keeps one seen time per story, so once the newest item has counted the ring is grey (at once, without
  waiting for Instagram), whatever was skipped before it; an item at or before that time is never sent again.
- **Reply.** A field at the bottom, "Reply as X" with your picture and mark (two or more accounts; "Reply to Maya…"
  with one). The reply is a message in your chat with that person, from that chat's account: it shows for a moment as
  your bubble ("Sending…", then "Sent · it's in your chat with Maya"), and in the chat as the story's card with your
  words under it once Instagram's copy arrives. A failure stays as "Not sent. Tap to retry." and leaves nothing in the
  chat. Text only. No field when the person turned replies off ("Maya turned off replies"), or for someone in a group
  you have no chat with ("Viewing as X").
- **Like.** The heart beside the field: a white outline, or a black heart on a white disc. Not a message; a tap again
  takes it back. If Instagram doesn't take it, it turns back.
- **When it can't show:** "Couldn't load Maya's story" (Try Again, Close), "This story has ended" (Close; the ring is
  gone), "You're offline" (Try Again, Close), and for one item "Couldn't play this one" (Try Again, Skip). The app
  never asks Instagram again by itself.
- **Shared stories in a chat** ("Load video" on a story someone sent) are read the same way.

## Media

| Kind (from the event) | Card | Tap |
|---|---|---|
| Reel / video ready (after "Load video") | Thumbnail, author (Instagram's header title) and caption | Download (ring, tap cancels) → M1 |
| Reel / story (every share arrives unresolved) | Preview, author, caption + "Load video" → "Getting video…" | Instagram's media lookup (a read, allowed in requests) swaps the card in place, then it opens |
| Unavailable / too large / expired story / view-once | Neutral card, dimmed preview | "Open in Instagram" |
| Story reply or reaction (the story plus what was sent: Instagram's `xma_text_body`) | Instagram's own line above it (`.caption` grey: "Replied to @Name's story", "Reacted to @Name's story"), the story's card (or "Story unavailable"), then the text as a bubble under it (an emoji alone at 48 pt, no bubble). One message: one menu (Copy copies the text), reaction row and unsend. In the inbox, what was sent ("You: Droopy") | As the story |
| Post / other share | Author, image, two caption lines | Open in Instagram |
| Photo | Up to 240×320 | M2 |
| Photos sent together (one message; videos mixed in alike) | A pile: the first on top at a photo's size, up to four more tilted behind it (±3°, ±6°), "3 photos" on it; only those previews load. One menu and one row of reactions for the set | Unfolds in place into a card each, stacked like a run, each opening on its own (M2 / M1), and "Show less" under them folds it back. While "Share All" downloads, the pile shows the ring and a tap cancels |
| GIF (Instagram's `GIFS`, and `INSTAGRAM_MESSAGING_ANIMATED_IMAGE` from its GIPHY picker) | Up to 240×320 (its WebP, downloaded as it appears, like a photo; Instagram's still preview first when it sends one). Plays three times the first time it's on screen in a launch, then rests on its first frame with a play button (the video card's) that plays it once more. In a request, or under Reduce Motion, only the button. In the inbox, "GIF" | M2 (first frame) |
| Sticker (the GIPHY picker's, `is_sticker`) | Like a GIF, up to 140×140 with no grey behind it, but plays on a loop each time it's on screen, as in Instagram (in a request or under Reduce Motion, the button only, once). In the inbox, "Sticker" | M2 (first frame) |
| Voice (`m.audio` + voice flag) | Play/pause, static bars (drag to seek), 1×/1.5×/2×, duration; our own while sending: the upload ring in the play circle; after a failed play "Can't play" and a retry arrow in the circle (a tap retries) | Plays in the bubble (AVPlayer on Instagram's `.mp4`, or our own `.m4a`) |
| Video (not a share) | Like a reel without author: Instagram's preview image, duration pill; ours while sending: the upload ring | Download (ring, tap cancels) → M1 |
| Link preview | Text with a preview card | Opens the link |

View-once photos show a "View-once photo · Open Instagram to view it" card; other kinds the app doesn't show
(view-once videos, polls and the like) are chat events (Thread): "Sam sent a message Ferry can't show. Open
Instagram to see it."

- **M1 player:** full screen, one video, loops; swipe down or up (or ✕) returns to the chat. Mute, scrubber (only once
  the video has a duration), author, caption, "Open in Instagram", "Shared by X · time". Sound plays even with the
  silent switch. Failed: "Couldn't play this video", "It downloaded, but this device couldn't play it.", then Try Again
  and, for a share, Open in Instagram, as glass capsules; no scrubber, author row or caption.
- **M2 photo viewer:** pinch and double-tap zoom, pan; swipe down or up to close; Share.
- Media links are Instagram's CDN URLs. Live checks covered photos, videos, voice notes and an old shared reel
  (PLAN-core P5), story replies (2026-10-19) and link cards (2026-11-17); a post and a private account's reel are still
  unseen live (FOLLOWUPS #5).

## Accounts (A1, A2, A3) and connecting (O3)

- **A1** (sheet from the account stack): each account with avatar (its Instagram profile picture, as of the last
  login or launch), name, @handle, "Professional · Primary and
  General" for a business or creator account, status glyph + label (Connected,
  Connecting…, Syncing history…, Reconnecting…, Signed out, Can't connect) and an inline "Log in" when signed out.
  Touch-and-hold drag reorders the scope bar. "Add Instagram account" (O3, then the new account's A2). Footer: "Ferry
  Messenger 1.0" (the version; "(Debug)" after it in a DEBUG build). A build from source (no `FerryDistribution`
  stamp, and on a device a provisioning profile, which the App Store and TestFlight strip) also has a "Check for new versions" switch (on unless turned off): once a day as the app becomes active it
  reads the newest release's tag from GitHub's `releases/latest` redirect (D22), and the footer adds "· 1.8 is out",
  linking to docs/DEVELOPMENT.md's "Update to a new version". Under it, "Opens until <date>" from the embedded
  provisioning profile when it lasts a week (a free Apple account's; none for a paid one's year or on the simulator), with "run scripts/update-iphone.sh to renew it" on its last 2 days. No
  sign-out: each account has Remove.
- **A2:** a compact header row (avatar, @handle, status), the O5 identity editor (saved as you go when valid; its
  suggestion chips scroll edge to edge inside their card; mark suggestions are letters of the name, then ✦ ⛵️ 🌊), status (state, since when, Instagram's reason,
  "Log in again" when signed out), an E2EE note, and Remove Account (confirmation: the account's chats and session
  leave this iPhone; Instagram isn't told, so the web session stays in its "Where you're logged in"; re-adding needs a
  new login).
- **A3 re-login:** why the session ended, "Your chats are safe", Log in again (O3 for that account), Not now, ✕.
  Closes itself once the account is back. Logging in as another account is refused ("That was @x. Log in as @y to
  fix it.").
- **O3 Connect sheet:** instagram.com's login (titled "Log in as @handle" on re-login) on a fresh non-persistent
  store with WebKit's stock UA. Cookies are checked on every URL change and load; once `sessionid`, `csrftoken`,
  `ds_user_id` exist on instagram.com and the URL is the home page or the inbox (the bridge's pattern), the app logs
  in with them; with cookies but no matching URL (e.g. "Save login info?") a "Logged in. Continue" button appears.
  Navigation to Instagram logout is blocked. Instagram's refusals map to plain copy (checkpoint, consent, suspended,
  ended session, an account it isn't answering for), in every place a failure shows (`IGCore.Failure`).

## DEBUG builds only

Fixtures for states the live accounts can't produce (made-up accounts and chats that never connect, fake request
rooms, a fake group, a forced login state, a session Instagram ends for one launch, a real chat shown as a request with sends blocked, onboarding at a step,
stand-in accounts in the toolbar stack, failing playback, made-up stories that open on drawn photos and send nothing) and the fixture capture:
docs/DEVELOPMENT.md "DEBUG switches". None of it exists in Release builds.

## Not built

Moving chats between Primary and General, "Business" or "Creator" in Accounts, notifications and an icon badge (D6), a GIF search, "slide up to lock" a recording, mute/pin, marking a chat unread on Instagram (it stays on this iPhone), message
search, new groups and group management (members are read-only; no "Start a chat" from a member yet), inline reel autoplay, real waveforms,
identity sync across devices, E2EE chats (the library can't show them). Stories: your own, and those of people you
have no chat with; quick emoji reactions, sharing a story onward, answering its stickers (they show as part of the
picture); a reply to someone in a group you have no chat with.
