#!/usr/bin/env bash
# NEXUS for macOS: the local voice assistant and its menu-bar app.
# Asks every question first, then runs on its own.
#
#   scripts/install.sh              interactive
#   scripts/install.sh --yes        accept the defaults (an ElevenLabs key can come from the environment)
#   scripts/install.sh --dry-run    show what would happen, change nothing
#   scripts/install.sh --help
#   scripts/install.sh --app        run by NEXUS.app's Setup window: no questions, progress markers
#
# Unattended: WANT_CUTE WANT_EXTRA_MODELS WANT_OLLAMA_AT_LOGIN WANT_APP WANT_PHONON (y/n), NEXUS_CITY,
# ELEVENLABS_API_KEY, ELEVENLABS_VOICE_ID (cute), NORMAL_VOICE_ID can be set in the environment.
#
# What it changes: Homebrew packages (after asking), ~/Library/NEXUS (NEXUS, whisper.cpp, models),
# ~/.config/nexus (settings; your key goes in secrets/, mode 600), ~/.local/share/nexus (voices),
# and NEXUS.app in /Applications. Nothing else. Safe to re-run.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEXUS_REPO="${NEXUS_REPO:-Daniyal421/NEXUS}"
BASE="$HOME/Library/NEXUS"
NEXUS_DIR="$BASE/core"
WHISPER_DIR="$BASE/whisper.cpp"
OLLAMA_MODELS=(qwen3:4b-instruct qwen2.5-coder:3b nomic-embed-text gemma3:4b)
EXTRA_MODELS=(qwen3:4b qwen3:1.7b llama3.2:3b)
BREW_PACKAGES=(git python@3.12 uv cmake ollama mpv poppler portaudio ffmpeg qrencode)

YES=0 DRY=0 APP=0
for arg in "$@"; do
    case "$arg" in
        --yes|-y) YES=1 ;;
        --dry-run|-n) DRY=1 ;;
        --app) APP=1 YES=1; WANT_APP="${WANT_APP:-n}" ;;   # the app is already installed: it's running this
        --help|-h) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
    esac
done

c_head=$'\033[1;35m' c_ok=$'\033[1;32m' c_warn=$'\033[1;33m' c_err=$'\033[1;31m' c_dim=$'\033[2m' c_off=$'\033[0m'
if [[ $APP == 1 ]]; then c_head="" c_ok="" c_warn="" c_err="" c_dim="" c_off=""; fi
# In --app mode each line the Setup window cares about starts with @@ (the rest goes to its log).
step() { (( APP )) && printf '@@STEP %s\n' "$*"; printf '\n%s==>%s %s\n' "$c_head" "$c_off" "$*"; }
ok()   { (( APP )) && printf '@@OK %s\n' "$*"; printf '   %s✓%s %s\n' "$c_ok" "$c_off" "$*"; }
warn() { (( APP )) && printf '@@WARN %s\n' "$*"; printf '   %s!%s %s\n' "$c_warn" "$c_off" "$*" >&2; WARNINGS+=("$*"); }
die()  { (( APP )) && printf '@@FAIL %s\n' "$*"; printf '%sError:%s %s\n' "$c_err" "$c_off" "$*" >&2; exit 1; }
WARNINGS=()
run() { if (( DRY )); then printf '   %s$ %s%s\n' "$c_dim" "$*" "$c_off"; return 0; fi; "$@"; }
ask() {  # ask <var> <question> <default>
    local __var="$1" q="$2" def="${3:-}" ans
    if (( YES )); then printf -v "$__var" '%s' "${!__var:-$def}"; return; fi
    read -r -p "   $q ${def:+[$def] }" ans || true
    printf -v "$__var" '%s' "${ans:-$def}"
}
yn() { local v; ask v "$2 (y/n)" "$3"; [[ "$v" =~ ^[Yy] ]] && printf -v "$1" y || printf -v "$1" n; }
download() {  # download <url> <dest>: skip if present
    [[ -s "$2" ]] && return 0
    run mkdir -p "$(dirname "$2")"
    run curl -fL --retry 3 --progress-bar -o "$2.part" "$1" && run mv "$2.part" "$2"
}
write_secret() {  # write_secret <file> <value>: mode 600, never echoed
    [[ -z "$2" ]] && return 0
    if (( DRY )); then printf '   %s(would save a secret to %s)%s\n' "$c_dim" "$1" "$c_off"; return 0; fi
    (umask 177; printf '%s\n' "$2" > "$1")
}

# ── 0. checks ────────────────────────────────────────────────────────────
[[ "$(uname -s)" == Darwin ]] || die "This installer is for macOS. On Linux use NEXUS (Hyprland) or NEXUS-KDE."
MACOS="$(sw_vers -productVersion)"
[[ "${MACOS%%.*}" -ge 14 ]] || die "NEXUS needs macOS 14 (Sonoma) or later; this Mac has $MACOS."
ARCH="$(uname -m)"
[[ "$ARCH" == arm64 ]] || warn "Intel Mac: NEXUS works, but local models run on the CPU and are slower than on Apple silicon."

# ── 1. questions ─────────────────────────────────────────────────────────
(( APP )) || step "A few questions first (Enter = the default in brackets)"
ask NEXUS_CITY "Your city, for weather (optional):" "${NEXUS_CITY:-}"
yn WANT_CUTE "Do you want cute mode as well as the normal butler?" "${WANT_CUTE:-y}"
HAVE_KEY=n
if [[ -n "${ELEVENLABS_API_KEY:-}" || -s "$HOME/.config/nexus/secrets/elevenlabs.key" ]]; then
    HAVE_KEY=y
elif (( ! YES )); then
    yn HAVE_KEY "Do you have an ElevenLabs API key for the best voices? (otherwise local voices)" n
    if [[ $HAVE_KEY == y ]]; then
        read -r -s -p "   Paste the key (hidden): " ELEVENLABS_API_KEY; echo
        [[ -n "$ELEVENLABS_API_KEY" ]] || HAVE_KEY=n
    fi
fi
if [[ $HAVE_KEY == y ]]; then
    ask NORMAL_VOICE_ID "ElevenLabs voice ID for normal mode (Enter = Daniel, a stock voice):" "${NORMAL_VOICE_ID:-onwK4e9ZLuTAKqWW03F9}"
    [[ $WANT_CUTE == y ]] && ask ELEVENLABS_VOICE_ID "ElevenLabs voice ID for cute mode (optional):" "${ELEVENLABS_VOICE_ID:-}"
fi
yn WANT_EXTRA_MODELS "Download extra language models too (about 7 GB more)?" "${WANT_EXTRA_MODELS:-n}"
yn WANT_OLLAMA_AT_LOGIN "Start Ollama (the local model server) automatically when you log in?" "${WANT_OLLAMA_AT_LOGIN:-y}"
yn WANT_APP "Build the NEXUS menu-bar app and put it in /Applications? (needs Xcode or its Command Line Tools)" "${WANT_APP:-y}"
yn WANT_PHONON "Use Phonon 2.5 speech recognition (offline, runs on the Apple GPU via MLX)?" "${WANT_PHONON:-y}"

# ── 2. Homebrew packages ─────────────────────────────────────────────────
step "Homebrew packages"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"   # the app starts with a minimal PATH
if ! command -v brew >/dev/null; then
    (( APP )) && printf '@@NEEDBREW\n'
    die "Homebrew is needed: install it from https://brew.sh, then run this again."
fi
missing=()
for p in "${BREW_PACKAGES[@]}"; do brew list --formula "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
    yn OK_BREW "Install with Homebrew: ${missing[*]}?" y
    [[ $OK_BREW == y ]] || die "These packages are needed. Nothing was changed."
    run brew install "${missing[@]}"
fi
ok "Packages ready"

# ── 3. NEXUS ─────────────────────────────────────────────────────────────
step "NEXUS itself"
run mkdir -p "$BASE"
if [[ -d "$NEXUS_DIR/.git" ]]; then
    run git -C "$NEXUS_DIR" pull --ff-only || warn "couldn't update $NEXUS_DIR (local changes?)"
else
    run git clone "https://github.com/$NEXUS_REPO.git" "$NEXUS_DIR"
fi
PY="$(brew --prefix python@3.12)/bin/python3.12"
run uv venv --allow-existing --python "$PY" "$NEXUS_DIR/.venv"
run uv pip install --python "$NEXUS_DIR/.venv/bin/python" -e "${NEXUS_DIR}[voice,vision,companion,phone]"
ok "Python environment ready"

step "Speech recognition and voices"
if [[ -x "$WHISPER_DIR/build/bin/whisper-cli" && -x "$WHISPER_DIR/build/bin/whisper-server" ]]; then
    ok "whisper.cpp already built"
else
    [[ -d "$WHISPER_DIR/.git" ]] || run git clone --depth 1 https://github.com/ggml-org/whisper.cpp.git "$WHISPER_DIR"
    flags=(-DCMAKE_BUILD_TYPE=Release)
    [[ "$ARCH" == arm64 ]] && flags+=(-DGGML_METAL=ON)
    run cmake -S "$WHISPER_DIR" -B "$WHISPER_DIR/build" "${flags[@]}"
    run cmake --build "$WHISPER_DIR/build" -j "$(sysctl -n hw.ncpu)" --config Release --target whisper-cli whisper-server
    ok "whisper.cpp built$([[ "$ARCH" == arm64 ]] && echo ' (Metal)')"
fi
for m in small.en-q5_1 base.en; do
    download "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$m.bin" "$WHISPER_DIR/models/ggml-$m.bin"
done
voices="$HOME/.local/share/nexus/voices"
for f in kokoro-v1.0.onnx voices-v1.0.bin; do
    download "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/$f" "$voices/kokoro/$f"
done
ok "Speech models and voices"

step "Language models (the biggest download, about 8 GB)"
if [[ $WANT_OLLAMA_AT_LOGIN == y ]]; then
    run brew services start ollama || warn "couldn't register Ollama with brew services"
elif ! curl -fs http://127.0.0.1:11434/api/version >/dev/null 2>&1; then
    (( DRY )) || (nohup ollama serve >/dev/null 2>&1 &)
fi
if (( ! DRY )); then for _ in $(seq 30); do curl -fs http://127.0.0.1:11434/api/version >/dev/null && break; sleep 1; done; fi
models=("${OLLAMA_MODELS[@]}")
[[ $WANT_EXTRA_MODELS == y ]] && models+=("${EXTRA_MODELS[@]}")
for m in "${models[@]}"; do run ollama pull "$m" || warn "couldn't download $m; later: ollama pull $m"; done
ok "Language models"

# ── 4. settings ──────────────────────────────────────────────────────────
step "Settings"
cfg="$HOME/.config/nexus/config.toml"
run mkdir -p "$HOME/.config/nexus/secrets"
run chmod 700 "$HOME/.config/nexus" "$HOME/.config/nexus/secrets"
engine=kokoro
[[ $HAVE_KEY == y ]] && engine=elevenlabs
if [[ -f "$cfg" ]]; then
    ok "Kept your existing $cfg"
elif (( ! DRY )); then
    sed -e "s#@LOCATION@#${NEXUS_CITY:-}#" -e "s#@ELEVENLABS_VOICE_ID@#${ELEVENLABS_VOICE_ID:-}#" \
        -e "s#onwK4e9ZLuTAKqWW03F9#${NORMAL_VOICE_ID:-onwK4e9ZLuTAKqWW03F9}#g" \
        -e "s#@NORMAL_ENGINE@#$engine#g" -e "s#@CUTE_ENGINE@#$([[ -n ${ELEVENLABS_VOICE_ID:-} ]] && echo elevenlabs || echo kokoro)#" \
        -e "s#@CUTE_ENABLED@#$([[ $WANT_CUTE == y ]] && echo true || echo false)#" \
        "$REPO/templates/config.toml" > "$cfg"
    chmod 600 "$cfg"
    ok "Wrote $cfg"
fi
write_secret "$HOME/.config/nexus/secrets/elevenlabs.key" "${ELEVENLABS_API_KEY:-}"
unset ELEVENLABS_API_KEY
run mkdir -p "$HOME/.local/bin"
run ln -sfn "$NEXUS_DIR/.venv/bin/nexus" "$HOME/.local/bin/nexus"
ok "'nexus' command in ~/.local/bin"
if [[ $WANT_PHONON == y ]]; then
    step "Phonon speech recognition"
    run "$NEXUS_DIR/.venv/bin/nexus" --setup-phonon --yes || warn "Phonon didn't install; whisper.cpp is used. Later: nexus --setup-phonon"
fi

# ── 5. the app ───────────────────────────────────────────────────────────
if [[ $WANT_APP == y ]]; then
    step "NEXUS.app"
    if ! xcrun --find swift >/dev/null 2>&1; then
        warn "Swift isn't installed: run 'xcode-select --install', then 'scripts/build-app.sh', or download NEXUS.dmg from the repo's Releases."
    else
        (cd "$REPO" && run env ARCHS="$ARCH" scripts/build-app.sh)
        if [[ -d /Applications/NEXUS.app ]]; then run rm -rf /Applications/NEXUS.app; fi
        run cp -R "$REPO/dist/NEXUS.app" /Applications/
        ok "Installed /Applications/NEXUS.app"
    fi
fi

(( APP )) && { printf '@@DONE\n'; exit 0; }
step "Done"
echo "   Open NEXUS from Applications (the first time: right-click → Open, since it isn't notarised)."
echo "   It asks for Microphone, Accessibility, Screen Recording and Automation, then lives in the menu bar."
echo "   ⌥Space opens it · ⌃⌥Space talks · or just say “Nexus”."
if (( ${#WARNINGS[@]} )); then
    printf '\n%sWarnings:%s\n' "$c_warn" "$c_off"
    printf '   - %s\n' "${WARNINGS[@]}"
fi
