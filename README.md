# NEXUS for macOS

[NEXUS](https://github.com/Daniyal421/NEXUS) is a local-first, voice-native AI companion: its
language model, speech recognition and voices run on your own computer, it remembers things for
you, and it can work on your Mac when you ask. This repo brings it to **macOS** as a native
menu-bar app.

- **Menu-bar app** (SwiftUI): chat with streaming replies and live tool steps, an **Agents** tab
  (give a goal; watch the plan and every action, pause or stop it, see scheduled goals), and a
  **Memory** tab (drop PDFs, Word and Excel files, text, CSV or images, type notes; search,
  rename, tag, switch off, delete).
- **Allow / Deny** cards for anything risky, with a coloured diff when NEXUS edits a file.
  Deleting files, sending messages, spending money, installing software, entering passwords and
  changing system settings always ask first.
- **First-run permissions screen**: Microphone, Accessibility, Screen Recording and Automation,
  each with what it's for. macOS asks you for each one; nothing is granted behind your back.
- **macOS desktop backend**: list, focus, move, resize, minimise and close windows, type and press
  shortcuts (System Events), take screenshots to answer “what's on my screen?” (screencapture),
  open apps from /Applications, change the volume, lock the screen.
- **Keyboard**: ⌥Space opens NEXUS, ⌃⌥Space talks without the wake word. Or say “Nexus”.
- Speech recognition with whisper.cpp (Metal on Apple silicon), local models with Ollama, natural
  local voices (Kokoro) or ElevenLabs if you have a key.

It's the same NEXUS as the Linux editions: one core, so new features arrive here too.

## Requirements

- macOS 14 (Sonoma) or later. Apple silicon recommended (M1 or newer, 16 GB of memory is
  comfortable); Intel Macs work but local models run on the CPU.
- [Homebrew](https://brew.sh).
- Xcode or its Command Line Tools (`xcode-select --install`) to build the app yourself, or the
  `.dmg` from [Releases](https://github.com/Daniyal421/NEXUS-MACOS/releases).
- About 12 GB of disk for the models.

## Install

1. Download **NEXUS-x.y.z.dmg** from the [latest release](https://github.com/Daniyal421/NEXUS-MACOS/releases/latest).
2. Open it and drag **NEXUS** into **Applications**.
3. Open NEXUS. The app is signed ad hoc rather than with an Apple Developer ID, so the first
   time macOS asks: right-click → **Open** (or System Settings → Privacy & Security → Open Anyway).
4. The **Setup** window asks a few things (cute mode, Phonon, an optional ElevenLabs key and voice
   IDs, your city), then press **Install** and watch it work. It takes a while: about 10 GB of models.
5. **Start NEXUS**, allow the four permissions on the welcome screen, done. It lives in the menu bar.

Setup needs [Homebrew](https://brew.sh). If it isn't installed, the Setup window shows the one
command to paste into Terminal (it asks for your Mac password), then carries on.

What Setup installs: Homebrew packages (git, python 3.12, uv, cmake, ollama, mpv, poppler,
portaudio, ffmpeg, qrencode); NEXUS in `~/Library/NEXUS/core` with its own Python environment;
whisper.cpp with Metal, speech models and Kokoro voices; local language models through Ollama;
optionally Phonon 2.5; settings in `~/.config/nexus/config.toml` (an ElevenLabs key goes in
`~/.config/nexus/secrets/elevenlabs.key`, mode 600, never in the config). Its log is in
`~/Library/Logs/NEXUS/setup.log`. Running it again updates NEXUS and keeps your settings.

### From the terminal instead

```bash
git clone https://github.com/Daniyal421/NEXUS-MACOS
cd NEXUS-MACOS
scripts/install.sh            # asks first; --yes takes the defaults; --dry-run changes nothing
```

This does the same, and also builds NEXUS.app from source and copies it to `/Applications`.

### Just the app

```bash
scripts/build-app.sh            # dist/NEXUS.app and dist/NEXUS-<version>.dmg (Apple silicon + Intel)
ARCHS=arm64 scripts/build-app.sh
```

The app starts NEXUS (`~/Library/NEXUS/core/.venv/bin/nexus --no-shell`) when it isn't running and
stops it when you quit. Set `NEXUS_BIN` to use another install.

## Using it

| | |
|---|---|
| ⌥Space | open / close NEXUS |
| ⌃⌥Space | talk now (no wake word) |
| “Nexus, …” | wake word, when voice is on |
| Chat | type and press Return; the mic button talks; ■ stops |
| Agents | give a goal and press Start; Pause / Resume / Stop; earlier runs; scheduled goals (✕ removes) |
| Memory | drop files or click to choose; “Type or paste a note”; the switch keeps an item out of answers; ⋯ → view, rename / tag, delete |
| Menu bar icon | open, talk, switch mode, voice on/off, **Away mode**, permissions, settings, quit |
| Away mode | the display sleeps, the mic stops, the model unloads between requests, the Mac is kept awake while plugged in; NEXUS and agents keep working for your phone |
| iPhone | the NEXUS phone app: install Tailscale on the Mac and the iPhone, then `nexus --setup-phone` and `nexus --pair` ([guide](https://github.com/Daniyal421/NEXUS/blob/master/docs/PHONE.md)) |

Settings (⌘, from the menu): voice, mode, **Open NEXUS when I log in** (off until you turn it
on), restart NEXUS, open the config file, show the log (`~/Library/Logs/NEXUS/daemon.log`),
review permissions.

## How it works and what stays private

- The app is a view and a remote control. It talks to the NEXUS service over its private Unix
  socket (`/tmp/nexus-<uid>/shell.sock`, in a folder only your user can open; never a network
  port). Every rule, including what needs your approval, is enforced by the service.
- NEXUS runs as a child of the app, so the permissions you give NEXUS.app cover it.
- Your files in Memory are copied to `~/.local/share/nexus/library/` and indexed on this Mac.
  If you set up an optional cloud model, NEXUS tells you each time something is sent and which
  Memory items were included.
- Screenshots are taken only when you ask and aren't kept.

## What doesn't work on macOS (yet)

- **Spaces**: macOS doesn't let scripts switch Spaces or move windows between them.
- **Clicking at a position** needs [cliclick](https://github.com/BlueM/cliclick) (`brew install cliclick`).
- **Do Not Disturb**: Focus has no public API; make Shortcuts named “NEXUS Focus On” and
  “NEXUS Focus Off” and NEXUS runs them.
- Linux-only features stay Linux-only: the call microphone (PipeWire), instant replay clips
  (gpu-screen-recorder), KDE Connect phone features, brightness and Wi-Fi/Bluetooth toggles.
- The app isn't notarised (that needs a paid Apple Developer account).

See [docs/TESTING-ON-A-MAC.md](docs/TESTING-ON-A-MAC.md) for what the automated builds check and
what still needs a real Mac.

## Uninstall

Quit NEXUS, then:

```bash
brew services stop ollama        # if you let it start at login
rm -rf /Applications/NEXUS.app ~/Library/NEXUS ~/Library/Logs/NEXUS
rm -rf ~/.config/nexus ~/.local/share/nexus   # your settings, memories and voices
```

## Licence

MIT, see [LICENSE](LICENSE). The NEXUS core is a separate project; see its repository.
