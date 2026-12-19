# Doves – Android app (test version 0.1)

A real chat app: messages really go between phones. It uses the **Matrix**
chat network. For testing it connects to the free public server
**matrix.org**; later you switch it to your own Doves server.

## What works

- Welcome screens and the Doves look (white, orange, black, dove logo)
- Log in, create account (on your own server), log out
- 4 tabs: **Chats, Contacts, Settings, Profile**
- Chat list with **search**, **folders** (All, Personal, Groups, Unread),
  unread counts, and the search bar hides when you scroll down
- ⋮ menu: New group, Day mode, Night mode
- Chats: send text, **photos with previews**, files; **reply**, **react**
  (❤️ 😂 👍 😮 😢 🔥), **edit**, **delete**, **forward**, copy;
  "typing…" indicator; sent/failed ticks; older messages load as you scroll
- "Connecting…" bar when there's no internet; messages send when it returns
- Contacts: your private chats + **find people** by name
- Profile: change your name
- Settings: day/night mode, data saver, Premium page (payments not connected)

## Not yet (needs your server or a developer)

- Phone number sign-in with WhatsApp/SMS codes
- End-to-end encryption
- Push notifications (messages arrive while the app is open)
- Real payments and Premium checks on the server
- Kurdish/Arabic app languages, translation, voice notes, calls, stories, business shops

## 1. Build the APK with GitHub (free)

This is much easier **from a computer** (phone browsers can't upload folders).

1. Unzip `Doves-flutter-app.zip`.
2. On github.com create a new repository, e.g. `doves-app`
   (Private is fine).
3. Tap **uploading an existing file**, then drag **everything inside** the
   unzipped folder into the page, including the hidden `.github` folder.
   Click **Commit changes**.
   - On Mac, press Cmd+Shift+. in Finder to see the `.github` folder.
   - If the `.github` folder didn't upload: in GitHub click **Add file →
     Create new file**, name it `.github/workflows/build-apk.yml` and paste
     the content of that file.
4. Open the **Actions** tab. "Build Android APK" starts by itself (about
   8–12 minutes). A green ✓ means it worked.
5. Open the finished run, scroll to **Artifacts**, download
   **Doves-android-apk** (a zip with `app-release.apk` inside).

If the run shows a red ✗, open it, copy the red error lines, and send them to
Claude to fix.

## 2. Install on your Android phone

1. Send the APK to your phone (or download it there) and tap it.
2. Android asks to allow installing from this source: allow it once.
3. Open **Doves**.

## 3. Test with a friend

1. Each person makes a free account at **app.element.io** (it uses matrix.org).
2. Log in to Doves with that username and password.
3. Tap ✏️ → type your friend's username (e.g. `@sardar:matrix.org`) → Start chat.

## 4. Later: your own server

Set up the server in `server/README.md`, then change `defaultHomeserver` in
`lib/config.dart` to your address and build again.

## Licence warning

The Matrix Dart SDK is **AGPL-3.0**. Publishing the app may require sharing
its source code. Check with a lawyer before releasing Doves to the public.

## Files

| File | What it does |
| --- | --- |
| `lib/main.dart` | Starts the app, database, chat client |
| `lib/config.dart` | App name, server address, prices, colours, logo |
| `lib/theme.dart` | Day and night look, Plus Jakarta Sans font |
| `lib/screens/` | All screens |
| `.github/workflows/build-apk.yml` | Builds the APK on GitHub |
| `server/` | Your own chat server (Synapse) |
