# Ferry Messenger

Ferry Messenger is an iPhone app for your Instagram direct messages and nothing else. All your Instagram accounts in
one inbox, and no feed, no Explore, no algorithm.

<p align="center">
  <a href="https://apps.apple.com/app/ferry-messenger-calm-dms/id6838185228"><img src="docs/app-store-badge.svg" height="54" alt="Download on the App Store"></a>
</p>

<p align="center">
  <img src="docs/screenshots/welcome.png" width="200" alt="Welcome screen: the Ferry wordmark above a ferry carrying two account bubbles on the sea, and a Connect Instagram account button">
  <img src="docs/screenshots/inbox.png" width="200" alt="Inbox with two accounts: a chip for each account and a list of chats, each marked with its account">
  <img src="docs/screenshots/group-thread.png" width="200" alt="A group chat in dark mode: sender names above incoming messages, a reply and a reaction">
  <img src="docs/screenshots/chat-info.png" width="200" alt="Chat Info for the group in dark mode: the account it belongs to and its members">
</p>

<p align="center"><sub>Made-up accounts and chats, on the iPhone simulator.</sub></p>

## What it does

- **All your accounts in one inbox.** Give each account a name, a colour and a letter, so you always know which
  account a chat belongs to. Tap an account to see only its chats.
- **Replies always come from the right account.** Every chat stays with the account it belongs to.
- **Everything you'd expect in a chat:** replies, reactions, edits, unsending, typing and "Seen".
- **Photos, videos, voice notes and GIFs,** sent and received. Shared reels play in the app, without opening Instagram.
- **Stories of the people you chat with.** A ring on someone's picture shows they have a story; tap it to watch,
  reply or like. One person at a time: no row of stories, and nobody you don't chat with.
- **Message requests,** opened without sending "Seen". Accept or delete them when you're ready.
- **Primary and General** for business and creator accounts, plus an archive for chats you're done with.
- Light and dark mode, large text and VoiceOver.

## How it works

Ferry Messenger talks to Instagram directly from your iPhone, the same way Instagram's website does. There's no
server and no account to create: nothing sits between you and Instagram.

## Privacy

- You log in on Instagram's own login page, inside the app. The app never sees or stores your password.
- Your Instagram session stays in your iPhone's Keychain.
- The app talks only to Instagram, and, unless you turn it off in Accounts, to GitHub once a day to see whether
  there's a new version, if you built the app yourself. It sends nothing about you or your accounts. One more
  exception: when you send a message that is just a link to a GIF, the app downloads that GIF to send it as a GIF.
- No analytics and no tracking.

## Good to know

- **No notifications.** New messages arrive while the app is open.
- **Instagram's end-to-end encrypted chats** can't be shown; open those in Instagram.
- **It's unofficial.** Instagram can change how its website works, and it may ask you to confirm a new login in the
  Instagram app. Do your first logins on your home Wi-Fi.
- **A very small risk to your account.** Instagram doesn't approve of unofficial apps, and it can restrict or ban
  accounts it thinks are automated. Ferry Messenger uses Instagram the way its website does, from your own phone and
  only while the app is open, so the risk is very small, but it isn't zero.

Ferry Messenger is not affiliated with Instagram or Meta.

## Install

Get Ferry Messenger from the App Store:

<p align="center">
  <a href="https://apps.apple.com/app/ferry-messenger-calm-dms/id6838185228"><img src="docs/app-store-badge.svg" height="54" alt="Download on the App Store"></a>
</p>

Or install it yourself:

- **With AltStore or SideStore:** add Ferry Messenger's source, as the
  [latest release](https://github.com/luisten/ferry-messenger/releases/latest) explains, and install it from there.
  They install it with your free Apple account, renew it every week and show you each new version.
- **From the source code, with a Mac and Xcode:** follow
  [Install on your iPhone](docs/DEVELOPMENT.md#install-on-your-iphone). One command installs each new version, and
  Accounts tells you when there is one.

With a free Apple account, an app you install yourself stops opening after 7 days until it's renewed (AltStore and
SideStore do that for you). With a paid Apple Developer account it lasts a year.

## For developers

How it's built, how to run the tests, and how releases are signed: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Licence

Ferry Messenger is under the [GNU AGPL-3.0](LICENSE), because it uses
[mautrix](https://github.com/mautrix/meta)'s Instagram library, which is AGPL-3.0. If you give the app to other people,
the AGPL asks you to offer them its source code too.
