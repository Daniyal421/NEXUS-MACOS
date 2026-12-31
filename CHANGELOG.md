# Changelog

## Unreleased — The HUD, rename it

- **⌥Space opens a fullscreen HUD**: an animated core that reacts to NEXUS's voice and yours, live
  CPU / RAM / battery gauges with network and load, agents on the left, chat and memory on the right.
  Esc, ✕ or switching apps closes it. It follows the Mac's accent colour. The window is still in the
  menu bar menu (Open NEXUS window).
- **The wake word floats the core over the screen**, see-through: it never takes clicks or the
  keyboard and fades a few seconds after the reply.
- **Start-up sequence** when NEXUS comes online, and **short sound effects**. All three switch off in
  Settings → HUD (saved in NEXUS's `config.toml`, shared with the Linux versions).
- NEXUS core now reads the Mac's numbers with built-in tools (vm_stat, pmset, netstat, ps, sysctl).
  Original artwork and sounds. Needs NEXUS from 2027-01 or later.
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
