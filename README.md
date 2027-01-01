# NEXUS for macOS

[NEXUS](https://github.com/Daniyal421/NEXUS) is a local-first, voice-native AI companion: its
language model, speech recognition and voices run on your own computer, it remembers things for
you, and it can work on your Mac when you ask. This repo brings it to **macOS** as a native
menu-bar app.

- **A standard Mac app**: a sidebar window with **Chat**, **Agents**, **Activity**, **Memory**,
  **Skills**, **Phone**, **Permissions** and **Settings**, in the system font and your accent
  colour, in Light or Dark mode. Chat streams replies and shows each step; Agents work through
  multi-step goals you can pause or stop; Memory holds your files, notes and what NEXUS remembers
  about you; Skills lists everything you can ask, with a **Try** button; Phone pairs your iPhone
  with a QR code.
- **Menu-bar panel**: status, a quick question box, approvals, and switches for the microphone,
  Away mode and cute mode.
- **Approvals** for anything risky, as a sheet in the window or in the menu-bar panel. Deleting
  files, sending messages, spending money, installing software, entering passwords and changing
  system settings always ask first.
- **Permissions section**: Microphone, Accessibility, Screen Recording and Automation, each with
  what it's for. macOS asks you for each one; nothing is granted behind your back.
- **macOS desktop backend**: list, focus, move, resize, minimise and close windows, type and press
  shortcuts (System Events), take screenshots to answer “what's on my screen?” (screencapture),
  open apps from /Applications, change the volume, lock the screen.
- **Keyboard**: ⌥Space opens NEXUS, ⌃⌥Space talks without the wake word, ⌘1–⌘8 switch sections.
  Or say “Nexus”.
- Speech recognition with Phonon 2.5 (offline; on the Apple GPU on Apple silicon), local models
  with Ollama, natural local voices (Kokoro) or ElevenLabs if you have a key.

It's the same NEXUS as the Linux editions: one core, so new features arrive here too.

## Requirements

- macOS 14 (Sonoma) or later. Apple silicon recommended (M1 or newer, 16 GB of memory is
  comfortable); Intel Macs work but local models run on the CPU.
- Nothing else: no Homebrew, no Xcode, no Terminal.
- About 14 GB of free disk space for the models.

## Install

1. Download **NEXUS-x.y.z.dmg** from the [latest release](https://github.com/Daniyal421/NEXUS-MACOS/releases/latest).
2. Open it and drag **NEXUS** into **Applications**.
3. Open NEXUS. The app is signed ad hoc rather than with an Apple Developer ID, so the first
   time macOS asks: right-click → **Open** (or System Settings → Privacy & Security → Open Anyway).
4. Press **Install**. That's it: the defaults suit most people, and **Customise** has the options
   (cute mode, speech recognition, extra models, an ElevenLabs key, your city). It takes a while
   the first time, about 10 GB to download, and needs no password.
5. **Start Using NEXUS**, allow the permissions it asks for, done. It lives in the menu bar.

What Setup installs, all without sudo:

| Where | What |
|---|---|
| `~/Library/NEXUS/bin` | [uv](https://github.com/astral-sh/uv), which provides Python 3.12 and NEXUS's packages |
| `~/Library/NEXUS/core` | NEXUS itself, with its own Python environment |
| `~/Library/NEXUS/ollama` | the [Ollama](https://ollama.com) model server (skipped if you already have Ollama) |
| `~/.ollama` | the language models |
| `~/.local/share/nexus` | Kokoro voices and Phonon speech recognition |
| `~/.config/nexus` | settings; an ElevenLabs key goes in `secrets/elevenlabs.key` (mode 600), never in the config |
| `~/.local/bin/nexus` | the `nexus` command, for the terminal |

uv and Ollama are checked against their published SHA-256 checksums before anything is unpacked.
NEXUS.app runs the model server itself while it's open, so nothing is added to your login items.
The log is in `~/Library/Logs/NEXUS/setup.log`. **Settings → Update NEXUS** runs it again: it
fetches the latest NEXUS and keeps your settings.

### From the terminal instead

```bash
git clone https://github.com/Daniyal421/NEXUS-MACOS
cd NEXUS-MACOS
scripts/install.sh            # asks once; --yes doesn't ask; --dry-run changes nothing; --help
```

This does the same, and if Swift is installed it also builds NEXUS.app and copies it to
`/Applications`. The options are environment variables (`WANT_MODELS=n`, `WANT_PHONON=n`, …; see
`--help`).

### Just the app

```bash
scripts/build-app.sh            # dist/NEXUS.app and dist/NEXUS-<version>.dmg (Apple silicon + Intel)
ARCHS=arm64 scripts/build-app.sh
```

Building needs Xcode or the Command Line Tools. The app starts NEXUS
(`~/Library/NEXUS/core/.venv/bin/nexus --no-shell`) and `ollama serve` when they aren't running,
and stops whichever it started when you quit. Set `NEXUS_BIN` to use another install.

## Using it

| | |
|---|---|
| ⌥Space | open / close NEXUS |
| ⌃⌥Space | talk now (no wake word) |
| “Nexus, …” | wake word, when the microphone is on |
| ⌘N | new conversation |
| ⌘1 … ⌘8 | Chat, Agents, Activity, Memory, Skills, Phone, Permissions, Settings |
| Chat | type and press Return; the round button talks, sends or stops; the toolbar has the microphone, personality and new conversation |
| Agents | give a goal and press Start Agent; Pause / Resume / Stop; the action log; scheduled goals; earlier runs |
| Activity | what NEXUS is doing right now, timers, recent requests and how each component is doing |
| Memory | drop files anywhere in the window, or + and New Note in the toolbar; right-click an item to view, rename, tag or delete it; the switch keeps it out of answers; **Remembered** shows and lets you pin or forget what NEXUS knows about you |
| Skills | everything you can ask; hover and press **Try** to put it in the chat box |
| Phone | turn on the phone app (needs [Tailscale](https://tailscale.com/download/mac)), pair with the QR code, choose which phones can approve actions, Away mode |
| Away mode | the screen is dimmed and locked, the mic stops, the model unloads between requests; NEXUS and agents keep working for your phone |
| Menu bar | status, a quick question, approvals, microphone / Away / cute mode / talk, open, settings, quit |

Settings (⌘,): **Check for Updates** (also in the NEXUS menu; updates the app and NEXUS in one go), microphone, personality, the language model, **Open NEXUS when I log in** (off
until you turn it on), restart or update NEXUS, open the settings file, show the logs.

## How it works and what stays private

- The app is a view and a remote control. It talks to the NEXUS service over its private Unix
  socket (`/tmp/nexus-<uid>/shell.sock`, in a folder only your user can open; never a network
  port). Every rule, including what needs your approval, is enforced by the service.
- NEXUS and the model server run as children of the app, so the permissions you give NEXUS.app
  cover them. The model server listens on 127.0.0.1 only.
- Your files in Memory are copied to `~/.local/share/nexus/library/` and indexed on this Mac.
  If you set up an optional cloud model, NEXUS tells you each time something is sent and which
  Memory items were included.
- Screenshots are taken only when you ask and aren't kept.

## What doesn't work on macOS (yet)

- **Spaces**: macOS doesn't let scripts switch Spaces or move windows between them.
- **Clicking at a position** needs [cliclick](https://github.com/BlueM/cliclick).
- **Music** plays through the Zen browser or [mpv](https://mpv.io) when either is installed.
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
rm -rf /Applications/NEXUS.app ~/Library/NEXUS ~/Library/Logs/NEXUS
rm -rf ~/.config/nexus ~/.local/share/nexus   # your settings, memories and voices
rm -rf ~/.ollama ~/.local/share/uv            # the language models and uv's Python (if nothing else uses them)
rm -f ~/.local/bin/nexus
```

## Licence

MIT, see [LICENSE](LICENSE). The NEXUS core is a separate project; see its repository.
