#!/bin/bash
# Renders the panel and the menu bar icon with sample data.
#
#   scripts/preview.sh            every state into build/preview
#   scripts/preview.sh --readme   the pictures of the README into docs/images
#
# BUILD_PATH sets the folder for intermediate files, .build by default.
set -euo pipefail
cd "$(dirname "$0")/.."

build_path="${BUILD_PATH:-.build}"
swift build --target StationUI --scratch-path "$build_path"
swift build --target EcoFlow --scratch-path "$build_path"
products="$(swift build --show-bin-path --scratch-path "$build_path")"

# Not a target of the package, because it is of no use to anyone but this script.
swiftc -swift-version 6 -target "$(uname -m)-apple-macosx14.0" -I "$products/Modules" scripts/preview/main.swift \
    Sources/PowerStationBar/SignIn/*.swift Sources/PowerStationBar/SignIn/EcoFlow/*.swift Sources/PowerStationBar/Storage/CredentialStore.swift \
    "$products"/StationKit.build/*.o "$products"/StationUI.build/*.o "$products"/EcoFlow.build/*.o -o "$products/preview"

if [[ "${1:-}" == --readme ]]; then folder=docs/images; else folder=build/preview; fi
mkdir -p "$folder"
"$products/preview" Resources "$folder" "$@"
