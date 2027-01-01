# Changelog

All notable changes to Ferry Messenger are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions are `X.Y` (`X.Y.Z` for fixes
only), and each release is a signed tag `v` and its version ([docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#releases)).

## [Unreleased]

### Fixed

- The message field no longer hides behind the keyboard after you open Chat Info while typing and come back.
- When Instagram stops answering for an account, for example while it checks that it's really you, Ferry Messenger now
  says so in plain words and what to do. Before, photos stayed grey with no explanation, and logging in again showed
  an error code. Tapping a photo that didn't load now tries again.
- Story rings further down your chat list are now up to date when you come back to the app, for the people you
  follow. Before, only the chats at the top were checked again, so a new story further down didn't show, and one you
  had already watched on Instagram still looked new.

### Security

- The app's connection to Instagram now uses klauspost/compress 1.20.2, which fixes a known issue: malformed
  compressed data from the network could make the app quit (CVE-2026-116591).

## [1.12] - 2026-12-11

### Added

- When you open Ferry Messenger or come back to it, the title says "Updating…" while it catches up with Instagram,
  then shows a green tick once your messages, accounts and story rings are up to date.

### Changed

- A story now counts as seen as soon as it shows, as in Instagram's app (it took about a second on screen), so a
  quick tap past the newest one no longer leaves its ring new.

### Fixed

- In light mode, the warning triangle on an account that needs you (in its chip, the banner, Accounts and New
  Message) and on a message that wasn't sent is now the app's darker orange, easier to see on white.
- Opening a chat where someone reacted to your message now marks the reaction as seen on Instagram too. Before, Ferry
  Messenger showed the chat as read while Instagram's app still had the reaction unread.
- A story posted while Ferry Messenger was in the background now shows its ring when you come back to the app, not
  only after the app is closed and opened again.

## [1.11] - 2026-12-10

### Changed

- Ferry Messenger now runs on iOS 18 and later (it needed iOS 26), so it installs on the iPhone XS and XR and on
  iPhones still on iOS 18. There it has the look of iOS 18, without the glass of iOS 26.
- The login screen now says it's Instagram's own login page, and that Ferry Messenger never sees or stores your
  username or password, only the session Instagram gives it, kept on your iPhone.

## [1.10] - 2026-12-03

### Added

- Stories of the people you chat with. A ring around someone's picture means they have a story: solid for a new
  one, thin and grey once you've seen it, with a small green star when it's for close friends. Tap the ringed picture
  (in the inbox, at the top of a chat, in Chat Info, or "View Story" on a group member's card) to watch it, reply or
  like it. As on Instagram, the person can see that you viewed their story; the app says so the first time. Rings
  update when the inbox loads or a chat is opened.

### Changed

- Your own pictures no longer have a ring in the account's colour. With two or more accounts, the small badge says
  which account a picture is: your accounts at the top of the inbox and the signed-out banner now have it too. With
  one account there is no badge and no account label under a chat's name.

### Fixed

- "Load video" on a story someone shared in a chat.

## [1.9] - 2026-12-02

### Added

- A Privacy Policy link in Accounts.
- Leaving a chat keeps what you were writing: the text, the message you were replying to or editing, and attached
  photos and videos are still there when you come back. The chat moves to the top of the list with a red "Draft:"
  until you send or clear it. Quitting the app clears drafts.

## [1.8] - 2026-11-18

### Added

- AltStore and SideStore can show you each new version: add Ferry Messenger's source once, as the release notes
  explain. If you installed 1.7.1 or earlier from a downloaded file, install it once more from the source and log in
  to your accounts again (iOS sees it as a new app), then delete the old one.
- If you built the app yourself, Accounts tells you when a new version is out (the app asks GitHub once a day; turn
  it off with "Check for new versions"), and until when your build opens. One command,
  `scripts/update-iphone.sh`, installs the new version and renews the 7 days of a free Apple account.

## [1.7.1] - 2026-11-17

### Fixed

- A link's preview card showed l.instagram.com or l.facebook.com, Instagram's redirect, instead of the site's address,
  and opened the link through that redirect. It now shows the site and opens the link itself, in chats you already
  have too.

## [1.7] - 2026-11-12

### Added

- Swipe a message left to reply to it.
- Take a photo or video with the camera straight from `+` in a chat.
- Mark a chat as unread from the chat list: swipe right on it, or touch and hold it. This stays on your iPhone;
  Instagram's own app still shows the chat as read.
- Paste photos and videos into a chat, and pick several at once with `+`. They're sent one after another, in the order
  you picked them.
- When someone reacts to your message, the chat moves to the top of your inbox, unread, and says "Liked a message" or
  "Reacted 😂 to your message", as in Instagram.

### Changed

- Every message shows its time in the bubble, and each day starts with a chip ("Today", "Yesterday", "Mon 3 Nov"). While
  you scroll, the day floats at the top and goes a second after you stop.

## [1.6.5] - 2026-11-05

### Fixed

- Scrolling up to the oldest loaded message of a chat could keep loading older messages, page after page, back to
  the start of the chat, and leave you there. Older messages now load one page at a time above where you are, and you
  stay where you were. A group with lots of unread messages also opens at "New messages" more steadily.

## [1.6.4] - 2026-11-01

### Added

- Links in messages, yours and theirs, are underlined and open when tapped. Holding a message with a link still opens
  its menu, and with VoiceOver each link is one of the message's actions.

### Fixed

- A chat with only a message or two, such as one just started with someone new, could open with the person and the
  messages pushed down out of sight under the message field.
- On iOS 27, a chat with many unread messages could open at its newest message instead of at "New messages", below
  everything you hadn't read yet, and a tap on the arrow to the newest message could leave it where it was.

## [1.6.3] - 2026-10-27

### Removed

- Notifications. They relied on Instagram sending the notifications it sends to its website, and on an iPhone it
  hardly ever did: for one account Instagram never accepted them, and for another a message sent an hour later never
  came. New messages arrive while Ferry is open, as before 1.6. Ferry no longer talks to Mozilla's push service, and
  it deletes the notification keys it kept on your iPhone.

## [1.6.2] - 2026-10-26

### Security

- Ferry's connection to Instagram and to Mozilla's push service now uses Go 1.27.3 and golang.org/x/net 0.60.0, which
  fix known issues: certificates from compromised authorities were still trusted where a phone's own list isn't
  updated (CVE-2026-111943), and a misbehaving server could make Ferry use too much memory or processor time
  (CVE-2026-78669, CVE-2026-94440, CVE-2026-78660 and others).

## [1.6.1] - 2026-10-25

### Fixed

- After you came back to Ferry, new messages, typing and the messages you sent stopped showing in the inbox and chats
  until you closed and reopened the app (1.6).
- After a long time away, Ferry could stop getting new messages until it was reopened; it now loads the inbox again
  by itself.
- Tapping a notification crashed Ferry (1.6).
- Notifications stopped coming some hours after you turned them on: Instagram forgets a sign-up for notifications
  within a day or so, and Ferry renewed it only weekly. It now renews it, at most once an hour, when you open Ferry.
- In groups, an emoji three people reacted with could hide behind their faces when the message had another reaction
  too, and a long row of reactions on a short message of yours ran off the screen.

## [1.6] - 2026-10-24

### Added

- Notifications for new messages while Ferry is closed. They're not instant: they come when iOS lets Ferry check,
  sometimes hours later, and say when the message was sent. The inbox offers them once; Accounts shows whether
  they're on and turns them on.
  Reactions, and photos and videos taken with Instagram's camera, don't notify.

### Fixed

- Photos and videos taken with Instagram's camera and kept in the chat now show in the chat. Videos said Ferry
  couldn't show them, and photos showed as view-once. Ones that arrive while Ferry is open show right away.

## [1.5.1] - 2026-10-22

### Fixed

- Touching and holding a photo, video, GIF, shared post or link preview did nothing (on a shared post, only its thin
  top line worked). It now brings up the reactions, like holding a text message, and a quick tap still opens it.
- Touching and holding a message brings up the reactions sooner.

## [1.5] - 2026-10-21

### Added

- A button to jump to the newest message, when you've scrolled up or a chat opened at "New messages". It shows how
  many new messages have arrived since.
- Tap the mic to record a voice message hands-free, then tap Send, or the trash to cancel. Holding the mic still works.
- Listen to a voice message before sending it: while recording hands-free, tap Stop, play it back, then Send or delete
  it.
- React with any emoji. Touch and hold a message for big buttons with the reactions you used last, and "+" for every
  emoji. Reply, Copy, Edit and Unsend are there too.

### Fixed

- A chat with a few new messages could open with the newest one partly hidden behind the message field. It now opens
  at the bottom unless there's a lot that's new. Then it opens at "New messages", with the last message you'd read
  above it, and the new button takes you down.
- Choosing ❤️ again on a message you'd hearted reacted again instead of removing it, and a reaction removed after
  restarting the app could stay on screen.
- On a reply to a story, a reaction sat by the story's far edge instead of on the reply.
- Holding the mic took a noticeable moment before it started recording a voice message. It now gets ready as soon as
  you touch it, so recording starts sooner.
- A chat with new messages could open without the "New messages" line.
- A message you sent from Instagram's own app pulled the open chat down to the newest message, even while you were
  reading further up. Only what you send from Ferry Messenger does that now.
- GIFs and stickers sent from Instagram's GIF picker said the app couldn't show them. They now play in the chat:
  GIFs like other GIFs, stickers on a loop as in Instagram. The chat list says "GIF" or "Sticker".

## [1.4] - 2026-10-19

### Changed

- The part of the app that talks to Instagram now also reads its messages and follows its rules (when "Seen" and
  "typing…" go out, how often a chat reloads), so a future Android version can share it. Nothing changes in what you
  see, or in what Instagram is asked.

## [1.3] - 2026-10-19

### Fixed

- In light mode, the buttons on photos and videos ("Load video", play, try again) could be white on white over a bright
  picture.
- "typing…" stayed for up to 20 seconds after their message had arrived.
- In group chats, "typing…" could vanish while someone was still typing.

## [1.2] - 2026-10-19

### Added

- In group chats, each reaction shows the pictures of the people who reacted, stacked when several chose the same one.
  Tap the reactions in any chat to see who reacted with what.
- In group chats, "Seen by …" under the newest message.
- A group chat without its own photo shows two of its members' pictures, in the chat list, the chat's header and Chat
  Info.
- Tap someone's picture in a group chat, or a member in Chat Info, to see a bigger picture, their name and @handle, and
  open their Instagram profile.
- A "New messages" line shows where you left off in a chat. When there's more that's new than fits on the screen, the
  chat opens at that line instead of at the bottom.

### Fixed

- Replies and emoji reactions to a story showed only the story. What was sent now shows under it, with Instagram's
  "Replied to …'s story" line above it, and in the chat list.
- The chat list could say "You: " twice, as in "You: You sent an attachment."
- A chat, most often a group, could stay unread after you'd read it.

## [1.1] - 2026-10-18

### Added

- Photos sent together show as a pile. Tap it to spread them out, each opening on its own.
- "Share All" in the menu of photos sent together, to share them all or save them to Photos.

### Fixed

- A message with several photos showed only the first one.
- Instagram's own lines in a chat (a group renamed, someone leaving, a call) showed as messages the app couldn't show.
  They're now lines across the chat. Anything the app really can't show says so and sends you to Instagram.
- Sharing a photo from the full-screen viewer couldn't save it to Photos.

## [1.0] - 2026-10-17

### Added

- First public release: your Instagram direct messages, from all your accounts in one inbox, talking to Instagram
  straight from your iPhone.

[unreleased]: https://github.com/luisten/ferry-messenger/compare/v1.12...HEAD
[1.12]: https://github.com/luisten/ferry-messenger/compare/v1.11...v1.12
[1.11]: https://github.com/luisten/ferry-messenger/compare/v1.10...v1.11
[1.10]: https://github.com/luisten/ferry-messenger/compare/v1.9...v1.10
[1.9]: https://github.com/luisten/ferry-messenger/compare/v1.8...v1.9
[1.8]: https://github.com/luisten/ferry-messenger/compare/v1.7.1...v1.8
[1.7.1]: https://github.com/luisten/ferry-messenger/compare/v1.7...v1.7.1
[1.7]: https://github.com/luisten/ferry-messenger/compare/v1.6.5...v1.7
[1.6.5]: https://github.com/luisten/ferry-messenger/compare/v1.6.4...v1.6.5
[1.6.4]: https://github.com/luisten/ferry-messenger/compare/v1.6.3...v1.6.4
[1.6.3]: https://github.com/luisten/ferry-messenger/compare/c708bb0...v1.6.3
[1.6.2]: https://github.com/luisten/ferry-messenger/compare/v1.6.1...c708bb0
[1.6.1]: https://github.com/luisten/ferry-messenger/compare/v1.6...v1.6.1
[1.6]: https://github.com/luisten/ferry-messenger/compare/v1.5.1...v1.6
[1.5.1]: https://github.com/luisten/ferry-messenger/compare/v1.5...v1.5.1
[1.5]: https://github.com/luisten/ferry-messenger/compare/v1.4...v1.5
[1.4]: https://github.com/luisten/ferry-messenger/compare/v1.3...v1.4
[1.3]: https://github.com/luisten/ferry-messenger/compare/v1.2...v1.3
[1.2]: https://github.com/luisten/ferry-messenger/compare/v1.1...v1.2
[1.1]: https://github.com/luisten/ferry-messenger/compare/v1.0...v1.1
[1.0]: https://github.com/luisten/ferry-messenger/releases/tag/v1.0
