#!/bin/bash
# Runs the unit tests. Without Xcode, the command line tools need to be told where Swift Testing lives.
set -euo pipefail
cd "$(dirname "$0")/.."

developer="$(xcode-select -p)"
flags=()
if [[ "$developer" == */CommandLineTools ]]; then
  frameworks="$developer/Library/Developer/Frameworks"
  flags=(
    -Xswiftc -F -Xswiftc "$frameworks"
    -Xlinker -F -Xlinker "$frameworks"
    -Xlinker -rpath -Xlinker "$frameworks"
    -Xlinker -rpath -Xlinker "$developer/Library/Developer/usr/lib"
  )
fi
swift test ${flags[@]+"${flags[@]}"}
