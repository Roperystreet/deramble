#!/bin/bash
# Builds build/Deramble.app. Pass --install to also copy it to /Applications and open it.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Deramble.app"
swift build -c release --product Deramble
binary="$(swift build -c release --show-bin-path)/Deramble"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/*.example.json "$app/Contents/Resources/"
cp "$binary" "$app/Contents/MacOS/Deramble"
strip -x "$app/Contents/MacOS/Deramble"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Deramble" 2>/dev/null

# The runtime ships for Intel too, and with headers. Keep only what this app uses.
framework="$app/Contents/Frameworks/llama.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$(dirname "$binary")/llama.framework" "$framework"
rm -rf "$framework/Headers" "$framework/Modules" "$framework/Versions/A/Headers" "$framework/Versions/A/Modules"
lipo -thin arm64 "$framework/Versions/A/llama" -output "$framework/Versions/A/llama.arm64"
mv "$framework/Versions/A/llama.arm64" "$framework/Versions/A/llama"
strip -x "$framework/Versions/A/llama" 2>/dev/null

# macOS ties permissions to the signature. An Apple Development certificate keeps them across rebuilds;
# an ad-hoc signature (-) loses the Accessibility permission every time.
identity="$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')"
if [[ -z "$identity" ]]; then
  identity="-"
  echo "warning: no Apple Development certificate found. Accessibility access must be granted again after every build." >&2
fi

# The hardened runtime stops other programs loading code into Deramble and using its permissions.
entitlements="$(mktemp)"
trap 'rm -f "$entitlements"' EXIT
cp Resources/Deramble.entitlements "$entitlements"
if [[ "$identity" == "-" ]]; then
  # Without a certificate, macOS can't tell that the app and its own framework belong together.
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$entitlements" >/dev/null
fi
codesign --force --options runtime --sign "$identity" "$framework"
codesign --force --options runtime --entitlements "$entitlements" --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app ($(du -sh "$app" | cut -f1 | xargs))"

if [[ "${1:-}" == "--install" ]]; then
  if pgrep -xq Deramble; then osascript -e 'quit app id "io.github.roperystreet.deramble"'; sleep 1; fi
  rm -rf /Applications/Deramble.app
  ditto "$app" /Applications/Deramble.app
  open /Applications/Deramble.app
  echo "Installed to /Applications"
fi
