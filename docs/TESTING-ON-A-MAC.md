# Testing on a real Mac

This app was written on Linux. GitHub Actions builds and tests it on macOS runners (Apple silicon),
but some things can only be checked on a real Mac with a person in front of it.

## Checked automatically (every push)

- The app compiles for Apple silicon and Intel; NexusKit unit tests (protocol, state, commands).
- The `.app` bundle: Info.plist is valid, both architectures present, ad-hoc signature verifies,
  icon present; the app launches and stays up without crashing.
- The NEXUS core's full test suite runs on macOS; the macOS desktop backend is selected and its
  JavaScript for Automation runs (display list, macOS version).
- The installer passes a dry run with default answers.

## Still to test by hand

Installation
- [ ] `scripts/install.sh` end to end on Apple silicon (Homebrew packages, whisper.cpp with Metal,
      models, settings, app in /Applications).
- [ ] The same on an Intel Mac.
- [ ] Opening the un-notarised app the first time (right-click → Open).

Permissions (welcome screen)
- [ ] Microphone prompt appears, and NEXUS hears the wake word afterwards.
- [ ] Accessibility: “Allow…” opens the prompt / Settings; status turns green without restarting.
- [ ] Screen Recording: prompt, and “what's on my screen?” works (macOS may require reopening).
- [ ] Automation: the System Events prompt appears; window commands work after allowing.
- [ ] Permissions apply to the NEXUS service started by the app (it's a child process).

App
- [ ] ⌥Space opens/closes the window from any app; ⌃⌥Space starts listening.
- [ ] Chat: streaming, steps, stop, new conversation; replies spoken.
- [ ] Approval card: Allow/Deny work; a file edit shows its diff.
- [ ] Agents: start a goal, pause/resume/stop, the log fills in; removing a schedule.
- [ ] Memory: drag files from Finder, the file picker, a note, rename/tag, the switch, delete.
- [ ] Settings: voice toggle, mode switch, Open at login (and off again), Restart NEXUS, Show log.
- [ ] Quitting the app stops the service it started.

Desktop backend
- [ ] “List my windows”, “focus Safari”, “minimise Finder”, “close the TextEdit window”, move/resize.
- [ ] “Open Safari” / “open the terminal” (app index and aliases).
- [ ] Typing and shortcuts (“press command T”).
- [ ] Volume up/down/mute, lock the screen, “copy this” / “what did I copy?”, notifications.
- [ ] Sleep / restart / shut down (asks first).
