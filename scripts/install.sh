#!/usr/bin/env bash
# NEXUS for macOS: the local voice assistant. No Homebrew, no Xcode, no questions.
#
#   scripts/install.sh              install (asks once to confirm)
#   scripts/install.sh --yes        don't ask
#   scripts/install.sh --dry-run    show what would happen, change nothing
#   scripts/install.sh --help
#   scripts/install.sh --app        run by NEXUS.app's Setup window: progress markers, no prompt
#
# Defaults can be changed in the environment (the Setup window's "Customise" section sets them):
#   WANT_CUTE=y          cute mode as well as the normal butler
#   WANT_PHONON=y        Phonon 2.5 speech recognition (offline; Apple GPU on Apple silicon)
#   WANT_MODELS=y        download the language models (about 8 GB)
#   WANT_EXTRA_MODELS=n  three more models (about 7 GB more)
#   WANT_APP=y           terminal only: build NEXUS.app and put it in /Applications (needs Swift)
#   NEXUS_CITY, ELEVENLABS_API_KEY, NORMAL_VOICE_ID, ELEVENLABS_VOICE_ID (cute mode)
#
# Everything it downloads is checked (uv and Ollama against their published SHA-256 sums) and goes
# in folders of its own:
#   ~/Library/NEXUS        NEXUS, uv and Ollama
#   ~/.local/share/uv      the Python uv manages for NEXUS
#   ~/.ollama              language models
#   ~/.local/share/nexus   voices and Phonon speech recognition
#   ~/.config/nexus        settings (an ElevenLabs key goes in secrets/, mode 600)
#   ~/.local/bin/nexus     the `nexus` command
# It doesn't use sudo, change your login items or touch anything else. Safe to re-run: it
# updates NEXUS and keeps your settings.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEXUS_REPO="${NEXUS_REPO:-Daniyal421/NEXUS}"
NEXUS_BRANCH="${NEXUS_BRANCH:-master}"
BASE="$HOME/Library/NEXUS"
BIN="$BASE/bin"
NEXUS_DIR="$BASE/core"
OLLAMA_DIR="$BASE/ollama"
OLLAMA_MODELS=(qwen3:4b-instruct qwen2.5-coder:3b nomic-embed-text gemma3:4b)
EXTRA_MODELS=(qwen3:4b qwen3:1.7b llama3.2:3b)

WANT_CUTE="${WANT_CUTE:-y}"
WANT_PHONON="${WANT_PHONON:-y}"
WANT_MODELS="${WANT_MODELS:-y}"
WANT_EXTRA_MODELS="${WANT_EXTRA_MODELS:-n}"

YES=0 DRY=0 APP=0
for arg in "$@"; do
    case "$arg" in
        --yes|-y) YES=1 ;;
        --dry-run|-n) DRY=1 ;;
        --app) APP=1 YES=1 ;;
        --help|-h) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
    esac
done
WANT_APP="${WANT_APP:-$([[ $APP == 1 ]] && echo n || echo y)}"   # the app is running this in --app mode

c_head=$'\033[1m' c_ok=$'\033[32m' c_warn=$'\033[33m' c_err=$'\033[31m' c_dim=$'\033[2m' c_off=$'\033[0m'
if [[ $APP == 1 || ! -t 1 ]]; then c_head="" c_ok="" c_warn="" c_err="" c_dim="" c_off=""; fi
# In --app mode each line the Setup window cares about starts with @@ (the rest goes to its log).
step() { (( APP )) && printf '@@STEP %s\n' "$*"; printf '\n%s==> %s%s\n' "$c_head" "$*" "$c_off"; }
ok()   { (( APP )) && printf '@@OK %s\n' "$*"; printf '   %s✓%s %s\n' "$c_ok" "$c_off" "$*"; }
warn() { (( APP )) && printf '@@WARN %s\n' "$*"; printf '   %s!%s %s\n' "$c_warn" "$c_off" "$*" >&2; }
die()  { (( APP )) && printf '@@FAIL %s\n' "$*"; printf '%sError:%s %s\n' "$c_err" "$c_off" "$*" >&2; exit 1; }
run() { if (( DRY )); then printf '   %s$ %s%s\n' "$c_dim" "$*" "$c_off"; return 0; fi; "$@"; }
fetch() {  # fetch <url> <dest>
    run mkdir -p "$(dirname "$2")"
    run curl -fL --retry 3 --silent --show-error -o "$2.part" "$1" && run mv "$2.part" "$2"
}
verify() {  # verify <file> <expected sha256>
    (( DRY )) && return 0
    local got
    got="$(shasum -a 256 "$1" | awk '{print $1}')"
    [[ -n "$2" && "$got" == "$2" ]] || die "$(basename "$1") didn't match its published checksum; nothing was installed from it."
}
write_secret() {  # write_secret <file> <value>: mode 600, never echoed
    [[ -z "$2" ]] && return 0
    if (( DRY )); then printf '   %s(would save a secret to %s)%s\n' "$c_dim" "$1" "$c_off"; return 0; fi
    (umask 177; printf '%s\n' "$2" > "$1")
}
TMP="$(mktemp -d)"
OLLAMA_PID=""
cleanup() {
    [[ -n "$OLLAMA_PID" ]] && kill "$OLLAMA_PID" 2>/dev/null || true   # only the server this run started
    rm -rf "$TMP"
}
trap cleanup EXIT

# ── checks ───────────────────────────────────────────────────────────────
[[ "$(uname -s)" == Darwin ]] || die "This installer is for macOS. On Linux use NEXUS (Hyprland) or NEXUS-KDE."
MACOS="$(sw_vers -productVersion)"
[[ "${MACOS%%.*}" -ge 14 ]] || die "NEXUS needs macOS 14 (Sonoma) or later; this Mac has $MACOS."
ARCH="$(uname -m)"
[[ "$ARCH" == arm64 ]] || warn "Intel Mac: NEXUS works, but local models run on the CPU and are slower than on Apple silicon."
free_gb="$(df -g "$HOME" | awk 'NR == 2 {print $4}')"
need_gb=$([[ $WANT_MODELS == y ]] && echo 14 || echo 4)
if [[ "${free_gb:-999}" -lt "$need_gb" ]]; then
    (( DRY )) && warn "NEXUS needs about $need_gb GB free; this Mac has ${free_gb} GB." \
             || die "NEXUS needs about $need_gb GB free; this Mac has ${free_gb} GB."
fi

if (( ! YES )); then
    echo "This installs NEXUS in ~/Library/NEXUS with its own Python, Ollama and local models"
    echo "(about $need_gb GB). No sudo, nothing outside the folders listed in --help."
    read -r -p "Go ahead? [Y/n] " ans || true
    [[ -z "$ans" || "$ans" =~ ^[Yy] ]] || exit 0
fi

# ── tools: uv (Python and packages) ──────────────────────────────────────
step "Tools"
run mkdir -p "$BIN" "$HOME/Library/Logs/NEXUS"
uv_target="$([[ "$ARCH" == arm64 ]] && echo aarch64 || echo x86_64)-apple-darwin"
if [[ -x "$BIN/uv" ]]; then
    ok "uv $("$BIN/uv" --version 2>/dev/null | awk '{print $2}')"
else
    url="https://github.com/astral-sh/uv/releases/latest/download/uv-$uv_target.tar.gz"
    fetch "$url" "$TMP/uv.tar.gz"
    fetch "$url.sha256" "$TMP/uv.sha256"
    (( DRY )) || verify "$TMP/uv.tar.gz" "$(awk '{print $1}' "$TMP/uv.sha256")"
    run tar -xzf "$TMP/uv.tar.gz" -C "$TMP"
    run cp "$TMP/uv-$uv_target/uv" "$TMP/uv-$uv_target/uvx" "$BIN/"
    ok "uv installed (checksum verified)"
fi
UV="$BIN/uv"
export PATH="$BIN:$PATH"

# ── NEXUS ────────────────────────────────────────────────────────────────
step "NEXUS itself"
# git only if it's really there: on a Mac without the developer tools, /usr/bin/git pops up an
# "install the command line developer tools" dialog instead of running.
if [[ -d "$NEXUS_DIR/.git" ]] && xcode-select -p >/dev/null 2>&1; then
    run git -C "$NEXUS_DIR" pull --ff-only --quiet || warn "couldn't update $NEXUS_DIR (local changes?); using it as it is"
else
    fetch "https://codeload.github.com/$NEXUS_REPO/tar.gz/refs/heads/$NEXUS_BRANCH" "$TMP/nexus.tar.gz"
    run mkdir -p "$TMP/src"
    run tar -xzf "$TMP/nexus.tar.gz" -C "$TMP/src" --strip-components 1
    if (( ! DRY )); then
        [[ -f "$TMP/src/pyproject.toml" ]] || die "the NEXUS download looks incomplete; try again"
        [[ -d "$NEXUS_DIR/.venv" ]] && mv "$NEXUS_DIR/.venv" "$TMP/src/.venv"   # keep the environment
        rm -rf "$NEXUS_DIR.old"
        [[ -d "$NEXUS_DIR" ]] && mv "$NEXUS_DIR" "$NEXUS_DIR.old"
        mv "$TMP/src" "$NEXUS_DIR"
        rm -rf "$NEXUS_DIR.old"
    fi
fi
run "$UV" venv --quiet --allow-existing --python 3.12 "$NEXUS_DIR/.venv"
run "$UV" pip install --quiet --python "$NEXUS_DIR/.venv/bin/python" -e "${NEXUS_DIR}[voice,vision,companion,phone,mac]"
run mkdir -p "$HOME/.local/bin"
run ln -sfn "$NEXUS_DIR/.venv/bin/nexus" "$HOME/.local/bin/nexus"
ok "NEXUS $( (( DRY )) || "$NEXUS_DIR/.venv/bin/python" -c 'import importlib.metadata as m; print(m.version("nexus"))' 2>/dev/null) with its own Python"

# ── Ollama, the local model server ───────────────────────────────────────
step "Model server"
OLLAMA=""
for c in "$(command -v ollama 2>/dev/null || true)" /Applications/Ollama.app/Contents/Resources/ollama "$OLLAMA_DIR/ollama"; do
    [[ -n "$c" && -x "$c" ]] && { OLLAMA="$c"; break; }
done
if [[ -n "$OLLAMA" ]]; then
    ok "Using Ollama at $OLLAMA"
else
    url="https://github.com/ollama/ollama/releases/latest/download"
    fetch "$url/ollama-darwin.tgz" "$TMP/ollama-darwin.tgz"
    fetch "$url/sha256sum.txt" "$TMP/ollama.sha256"
    (( DRY )) || verify "$TMP/ollama-darwin.tgz" "$(awk '$2 ~ /ollama-darwin\.tgz$/ {print $1}' "$TMP/ollama.sha256")"
    run mkdir -p "$OLLAMA_DIR"
    run tar -xzf "$TMP/ollama-darwin.tgz" -C "$OLLAMA_DIR"
    OLLAMA="$OLLAMA_DIR/ollama"
    ok "Ollama installed in $OLLAMA_DIR (checksum verified)"
fi
ollama_up() { curl -fs http://127.0.0.1:11434/api/version >/dev/null 2>&1; }
if (( ! DRY )) && ! ollama_up; then
    "$OLLAMA" serve >>"$HOME/Library/Logs/NEXUS/ollama.log" 2>&1 &
    OLLAMA_PID=$!
    for _ in $(seq 40); do ollama_up && break; sleep 0.5; done
    ollama_up || die "the model server didn't start (log: ~/Library/Logs/NEXUS/ollama.log)"
fi
ok "NEXUS.app starts the model server by itself; nothing is added to your login items"

# ── language models ──────────────────────────────────────────────────────
step "Language models"
if [[ $WANT_MODELS == y ]]; then
    models=("${OLLAMA_MODELS[@]}")
    [[ $WANT_EXTRA_MODELS == y ]] && models+=("${EXTRA_MODELS[@]}")
    i=0
    for m in "${models[@]}"; do
        i=$((i + 1))
        (( APP )) && printf '@@OK Downloading %s (%d of %d)\n' "$m" "$i" "${#models[@]}"
        printf '   %s\n' "$m"
        if (( DRY )); then run "$OLLAMA" pull "$m"
        else "$OLLAMA" pull "$m" >/dev/null 2>&1 || warn "couldn't download $m; later: ollama pull $m"; fi
    done
    ok "${#models[@]} models"
else
    ok "Skipped (WANT_MODELS=n)"
fi

# ── voices ───────────────────────────────────────────────────────────────
step "Voices"
voices="$HOME/.local/share/nexus/voices/kokoro"
for f in kokoro-v1.0.onnx voices-v1.0.bin; do
    [[ -s "$voices/$f" ]] || fetch "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/$f" "$voices/$f"
done
ok "Kokoro voices (local)"

# ── settings (before Phonon, which records itself in them) ───────────────
step "Settings"
cfg="$HOME/.config/nexus/config.toml"
run mkdir -p "$HOME/.config/nexus/secrets"
run chmod 700 "$HOME/.config/nexus" "$HOME/.config/nexus/secrets"
engine=kokoro
[[ -n "${ELEVENLABS_API_KEY:-}" ]] && engine=elevenlabs
if [[ -f "$cfg" ]]; then
    ok "Kept your settings ($cfg)"
elif (( ! DRY )); then
    sed -e "s#@LOCATION@#${NEXUS_CITY:-}#" -e "s#@ELEVENLABS_VOICE_ID@#${ELEVENLABS_VOICE_ID:-}#" \
        -e "s#onwK4e9ZLuTAKqWW03F9#${NORMAL_VOICE_ID:-onwK4e9ZLuTAKqWW03F9}#g" \
        -e "s#@NORMAL_ENGINE@#$engine#g" \
        -e "s#@CUTE_ENGINE@#$([[ -n ${ELEVENLABS_API_KEY:-} && -n ${ELEVENLABS_VOICE_ID:-} ]] && echo elevenlabs || echo kokoro)#" \
        -e "s#@CUTE_ENABLED@#$([[ $WANT_CUTE == y ]] && echo true || echo false)#" \
        "$REPO/templates/config.toml" > "$cfg"
    chmod 600 "$cfg"
    ok "Wrote $cfg"
fi
write_secret "$HOME/.config/nexus/secrets/elevenlabs.key" "${ELEVENLABS_API_KEY:-}"
unset ELEVENLABS_API_KEY

# ── speech recognition ───────────────────────────────────────────────────
step "Speech recognition"
if [[ $WANT_PHONON == y ]]; then
    if [[ -x "$HOME/.local/share/nexus/phonon/.venv/bin/fermion" ]]; then
        ok "Phonon 2.5 already installed"
    elif run "$NEXUS_DIR/.venv/bin/nexus" --setup-phonon --yes >/dev/null; then
        ok "Phonon 2.5 (offline$([[ "$ARCH" == arm64 ]] && echo ', Apple GPU'))"
    else
        warn "Phonon didn't install, so NEXUS can't hear you yet. Try again later from Settings → Update NEXUS, or run: nexus --setup-phonon"
    fi
else
    warn "Skipped (WANT_PHONON=n): NEXUS won't hear spoken requests until speech recognition is installed."
fi

# ── the app (terminal installs only) ─────────────────────────────────────
if [[ $WANT_APP == y ]]; then
    step "NEXUS.app"
    if ! xcrun --find swift >/dev/null 2>&1; then
        warn "Swift isn't installed, so the app wasn't built: download NEXUS.dmg from the Releases page instead."
    else
        (cd "$REPO" && run env ARCHS="$ARCH" scripts/build-app.sh)
        [[ -d /Applications/NEXUS.app ]] && run rm -rf /Applications/NEXUS.app
        run cp -R "$REPO/dist/NEXUS.app" /Applications/
        ok "Installed /Applications/NEXUS.app"
    fi
fi

(( APP )) && { printf '@@DONE\n'; exit 0; }
step "Done"
echo "   Open NEXUS from Applications. It lives in the menu bar: ⌥Space opens it, or say “Nexus”."
