#!/bin/bash
# Builds build/Holdfast.app. Pass --install to also copy it to /Applications and open it.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Holdfast.app"
swift build -c release --product Holdfast
binary="$(swift build -c release --show-bin-path)/Holdfast"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$binary" "$app/Contents/MacOS/Holdfast"
strip -x "$app/Contents/MacOS/Holdfast"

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
  if pgrep -xq Holdfast; then osascript -e 'quit app id "dev.holdfast.app"'; sleep 1; fi
  rm -rf /Applications/Holdfast.app
  ditto "$app" /Applications/Holdfast.app
  open /Applications/Holdfast.app
  echo "Installed to /Applications"
fi
