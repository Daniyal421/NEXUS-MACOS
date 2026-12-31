#!/usr/bin/env bash
# Builds NEXUS.app and NEXUS-<version>.dmg in dist/.
#
#   scripts/build-app.sh                  Apple silicon + Intel (universal), release
#   ARCHS="arm64" scripts/build-app.sh    Apple silicon only
#   VERSION=1.2.0 scripts/build-app.sh
#
# Needs Xcode (or the Command Line Tools with Swift 5.9+) on macOS 14 or later.
# The app is signed ad hoc (no Apple Developer ID), so the first time you open it, right-click →
# Open, or allow it in System Settings → Privacy & Security.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCHS="${ARCHS:-arm64 x86_64}"
DIST="dist"
APP="$DIST/NEXUS.app"

arch_flags=()
for a in $ARCHS; do arch_flags+=(--arch "$a"); done

echo "==> Building NEXUS $VERSION ($BUILD) for: $ARCHS"
swift build -c release "${arch_flags[@]}"
BIN="$(swift build -c release "${arch_flags[@]}" --show-bin-path)/NEXUS"
[[ -x "$BIN" ]] || { echo "build produced no binary at $BIN" >&2; exit 1; }

echo "==> Assembling $APP"
rm -rf dist/NEXUS.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NEXUS"
sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
# the installer the Setup window runs on first launch (and its config template)
mkdir -p "$APP/Contents/Resources/setup/scripts" "$APP/Contents/Resources/setup/templates"
cp scripts/install.sh "$APP/Contents/Resources/setup/scripts/"
cp templates/config.toml "$APP/Contents/Resources/setup/templates/"
cp -R Resources/sounds "$APP/Contents/Resources/"   # the HUD's sound effects (original, synthesised)

# icon: AppIcon.png → AppIcon.icns
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Signing (ad hoc)"
codesign --force --deep --sign - --entitlements Resources/NEXUS.entitlements "$APP"
codesign --verify --strict "$APP"
lipo -info "$APP/Contents/MacOS/NEXUS"

echo "==> Making the disk image"
DMG="$DIST/NEXUS-$VERSION.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "NEXUS" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "==> Done: $APP and $DMG"
