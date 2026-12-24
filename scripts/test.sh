#!/bin/bash
# Runs the tests with Xcode or with the Command Line Tools alone. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."
tools="$(xcode-select -p)"
flags=()
if [[ "$tools" == *CommandLineTools* ]]; then
    # The Command Line Tools ship Swift Testing outside the default search paths.
    frameworks="$tools/Library/Developer/Frameworks"
    libraries="$tools/Library/Developer/usr/lib"
    flags=(-Xswiftc -F -Xswiftc "$frameworks" -Xlinker -F -Xlinker "$frameworks"
           -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$libraries")
fi
exec swift test ${flags[@]+"${flags[@]}"} "$@"
