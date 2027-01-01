# Testing on a real Mac

This app was written on Linux. GitHub Actions builds and tests it on macOS runners (Apple silicon),
but some things can only be checked on a real Mac with a person in front of it.

## Checked automatically (every push)

- The app compiles for Apple silicon and Intel; NexusKit unit tests (protocol, state, commands).
- The `.app` bundle: Info.plist is valid, both architectures present, ad-hoc signature verifies,
  icon present; the app launches and stays up without crashing.
- The NEXUS core's full test suite runs on macOS; the macOS desktop backend is selected and its
  JavaScript for Automation runs (display list, macOS version).
- The installer passes a dry run, then does a **real install** with nothing but the system on PATH
  (no Homebrew, no developer tools), everything except the language models: uv, NEXUS, Ollama,
  Phonon, Kokoro voices, settings. It checks each piece is in place, starts `ollama serve` and
  NEXUS the way the app does and waits for NEXUS's socket, then runs the installer again to check it
  updates and keeps the settings.

## Still to test by hand

Installation
- [ ] The Setup window end to end on Apple silicon, including the language models.
- [ ] The same on an Intel Mac (Phonon uses its CPU build there).
- [ ] Opening the un-notarised app the first time (right-click → Open).

Permissions (Permissions section)
- [ ] Microphone prompt appears, and NEXUS hears the wake word afterwards.
- [ ] Accessibility: “Allow…” opens the prompt / Settings; status turns green without restarting.
- [ ] Screen Recording: prompt, and “what's on my screen?” works (macOS may require reopening).
- [ ] Automation: the System Events prompt appears; window commands work after allowing.
- [ ] Permissions apply to the NEXUS service started by the app (it's a child process).

App
- [ ] ⌥Space opens/closes the window from any app; ⌃⌥Space starts listening.
- [ ] Chat: streaming, steps, stop, new conversation; replies spoken.
- [ ] Approval sheet and menu-bar approval: Allow / Don't Allow work.
- [ ] The menu-bar panel: quick question, microphone / Away / cute / talk tiles.
- [ ] Activity, Skills (Try fills the chat box), Phone (turn on, QR pairing, approvals switch).
- [ ] The Dock icon appears while the window is open and goes when it closes.
- [ ] Settings → model picker, Update NEXUS.
- [ ] Agents: start a goal, pause/resume/stop, the log fills in; removing a schedule.
- [ ] Memory: drag files from Finder, the file picker, a note, rename/tag, the switch, delete.
- [ ] Settings: voice toggle, mode switch, Open at login (and off again), Restart NEXUS, Show log.
- [ ] Quitting the app stops the service and the model server it started.

Desktop backend
- [ ] “List my windows”, “focus Safari”, “minimise Finder”, “close the TextEdit window”, move/resize.
- [ ] “Open Safari” / “open the terminal” (app index and aliases).
- [ ] Typing and shortcuts (“press command T”).
- [ ] Volume up/down/mute, lock the screen, “copy this” / “what did I copy?”, notifications.
- [ ] Sleep / restart / shut down (asks first).
