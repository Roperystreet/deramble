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

# macOS ties permissions to the signature. An Apple Development certificate keeps them across rebuilds;
# an ad-hoc signature (-) loses the Accessibility permission every time.
identity="$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')"
if [[ -z "$identity" ]]; then
  identity="-"
  echo "warning: no Apple Development certificate found. Accessibility access must be granted again after every build." >&2
fi
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(du -sh "$app" | cut -f1 | xargs))"

if [[ "${1:-}" == "--install" ]]; then
  if pgrep -xq Deramble; then osascript -e 'quit app id "io.github.roperystreet.deramble"'; sleep 1; fi
  rm -rf /Applications/Deramble.app
  ditto "$app" /Applications/Deramble.app
  open /Applications/Deramble.app
  echo "Installed to /Applications"
fi
