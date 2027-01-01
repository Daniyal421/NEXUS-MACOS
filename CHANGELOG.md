# Changelog

## 0.4.1: updates itself

- **Check for Updates** (NEXUS menu, Settings → Updates, or automatically once a day): downloads the
  new version, checks it against the release's SHA-256 and checks the app inside (bundle ID, version,
  signature), quits, swaps the app (putting the old one back if anything fails), reopens it, then
  brings NEXUS itself up to date. Settings, memories and models are kept. No more dragging the app
  into Applications while it's running.
- The check only asks github.com which release is the latest; nothing about you is sent. It can be
  turned off in Settings.
- **Quitting always stops** NEXUS and the model server: they get 3 seconds to shut down cleanly,
  then are stopped for certain, so nothing is left running to freeze the next start or an update.
- Updater log in `~/Library/Logs/NEXUS/updater.log`.
- Updating from 0.4.0 is manual one last time (download the disk image, quit NEXUS, replace it).

## 0.4.0: a proper Mac app, and setup without Homebrew

- **Native look**: the window is now a standard Mac app with a sidebar: Chat, Agents, Activity,
  Memory, Skills, Phone, Permissions and Settings, in the system font and your accent colour, in
  Light or Dark mode. The pink gradient, the cartoon orb and the three capsule tabs are gone.
- **New sections**: **Activity** (what NEXUS is doing, timers, recent requests, component health),
  **Skills** (everything you can ask, searchable, with Try), **Phone** (turn on the phone app, pair
  an iPhone by QR code, choose which phones may approve, Away mode) and **Permissions**.
- **Menu-bar panel** instead of a plain menu: status, a quick question box, approvals, and
  microphone / Away / cute mode / talk switches.
- **Approvals** appear as a sheet (or in the menu-bar panel), red for the riskiest actions.
- **Settings**: pick the language model, update NEXUS, open the settings file, show the logs.
  ⌘N starts a new conversation; ⌘1–⌘8 switch sections.
- **Setup without Homebrew or Xcode**: one Install button (options under Customise). It fetches uv
  and Ollama into `~/Library/NEXUS`, checked against their published checksums; uv provides
  Python; NEXUS downloads as a tarball; Phonon replaces compiling whisper.cpp. No password, nothing
  in your login items: the app runs the model server itself while it's open.
- PDFs in Memory are read without poppler (NEXUS core now falls back to pypdf).
- CI does a real install on a Mac with nothing but the system on PATH, then checks NEXUS starts.

## 0.3.1: microphone switch, songs

- **Songs play on a Mac**: "play Starboy by The Weeknd" no longer needs the Zen browser. The fix is in
  NEXUS core, which Setup downloads.
- **Microphone switch**: a Mic on / Mic off button in the window header and the menu-bar menu. The mic
  button by the text box still means "talk now"; it turns red while listening, and a click stops it.
- Fixed the text on the welcome screen drifting with the orb's animation.

- **Rename it**: say "call yourself Friday" (or run `nexus --rename Friday --also Fri,Jay` in
  Terminal). The window title bar, chat and hints use the new name right away, and it wakes to it.
  "also answer to Jay" / "stop answering to Jay" manage extra names.

## 0.3.0: one-download install

- **Drag-and-drop install**: download the disk image, drag NEXUS to Applications, open it. A Setup
  window asks a few questions, then installs everything with a live progress list (log in
  `~/Library/Logs/NEXUS/setup.log`). If Homebrew is missing it shows the command to paste.
- The installer has an `--app` mode for this (no questions, progress markers); the terminal install
  still works as before.

## 0.2.0: Away mode, phone app, Phonon

- Menu bar: **Away mode** switch (display sleeps, mic off, model unloaded between requests, kept
  awake while plugged in; NEXUS and agents keep working).
- The NEXUS iPhone app works with a Mac too: Tailscale (the Mac app is found automatically), then
  `nexus --setup-phone` and `nexus --pair`.
- The installer offers Phonon 2.5 speech recognition (MLX on Apple silicon) and adds `qrencode`.
- NEXUS core fixes found by this repo's CI: the app can now connect (LOCAL_PEERCRED), process
  watching and the lock-screen check work without /proc, and the Python sandbox runs on macOS.

## 0.1.0 — first release

- Native SwiftUI menu-bar app for macOS 14+: chat with streaming replies and live tool steps,
  Agents (live plan, action log, pause / resume / stop, scheduled goals) and Memory (drop or pick
  files, notes, search, rename, tag, switch off, delete; remembered facts).
- Allow / Deny cards with diffs; the service enforces every rule.
- First-run permissions screen (Microphone, Accessibility, Screen Recording, Automation).
- Global shortcuts: ⌥Space opens NEXUS, ⌃⌥Space talks.
- Starts and stops the NEXUS service; optional open-at-login (off by default).
- `scripts/install.sh`: Homebrew packages (asks first), NEXUS core, whisper.cpp with Metal, models,
  voices, settings, the app.
- `scripts/build-app.sh`: universal (Apple silicon + Intel) `.app` and `.dmg`, signed ad hoc.
- GitHub Actions on macOS runners: build, unit tests, bundle checks, launch smoke test, the NEXUS
  core's test suite on macOS, installer dry run; tagged releases get the `.dmg`.
- NEXUS core: macOS desktop backend (System Events, screencapture, open -a) and macOS versions of
  clipboard, notifications, volume, lock and power actions.
