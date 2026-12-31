# Changelog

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
