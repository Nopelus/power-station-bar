#!/bin/bash
# Builds "build/Power Station Bar.app" for Apple silicon and Intel. The Command Line Tools are enough.
#
#   scripts/build-app.sh [version] [--zip]
#
# The version comes from the argument, else from the latest git tag, else it is 0.0.0.
# BUILD_PATH sets the folder for intermediate files, .build by default.
# Signs with the key from scripts/create-signing-identity.sh when there is one. SIGNING_PATH sets its folder.
# Never with --zip: that build is for other people, and a stolen key must not matter to them.
set -euo pipefail
cd "$(dirname "$0")/.."

name="Power Station Bar"
binary="PowerStationBar"
identifier="io.github.nopelus.power-station-bar"
build_path="${BUILD_PATH:-.build}"
version=""
zip=false
for argument in "$@"; do
    case "$argument" in
        --zip) zip=true ;;
        -*) echo "Unknown option: $argument" >&2; exit 2 ;;
        *) version="${argument#v}" ;;
    esac
done
if [[ -z "$version" ]]; then version="$(git describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)"; version="${version#v}"; fi
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then echo "Not a version: $version" >&2; exit 2; fi

# `swift build --arch arm64 --arch x86_64` needs Xcode, so build each architecture and join them.
slices=()
for architecture in arm64 x86_64; do
    options=(-c release --product "$binary" --triple "$architecture-apple-macosx14.0" --scratch-path "$build_path")
    swift build "${options[@]}"
    slices+=("$(swift build "${options[@]}" --show-bin-path)/$binary")
done

app="build/$name.app"
contents="$app/Contents"
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources"
lipo -create "${slices[@]}" -output "$contents/MacOS/$binary"
strip -x "$contents/MacOS/$binary"

# Loaded with Bundle.main: the resource bundles of SwiftPM would break the signature of the app.
cp -R Resources/*.lproj "$contents/Resources/"
for file in LICENSE* NOTICE* Resources/AppIcon.icns; do
    if [[ -f "$file" ]]; then cp "$file" "$contents/Resources/"; fi
done

cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$identifier</string>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleExecutable</key><string>$binary</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSBluetoothAlwaysUsageDescription</key><string>Shows the charge and power of your power station.</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>$identifier</string>
            <key>CFBundleURLSchemes</key><array><string>powerstationbar</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST
plutil -lint -s "$contents/Info.plist"

# The hardened runtime keeps other programs from loading their code into the app and reading the account ID as the app.
signing="${SIGNING_PATH:-$HOME/Library/Application Support/Power Station Bar Signing}"
if ! $zip && [[ -f "$signing/identity" ]]; then
    # The same key every time, so macOS keeps what was allowed to the previous build.
    keychain="$signing/signing.keychain-db"
    security unlock-keychain -p "$(cat "$signing/password")" "$keychain"
    HOME="$signing" security list-keychains -s "$keychain"
    HOME="$signing" codesign --force --options runtime --sign "$(cat "$signing/identity")" --keychain "$keychain" "$app"
else
    # Ad-hoc: enough for the system to run the app, but macOS takes every build for a different app.
    codesign --force --options runtime --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app $version"

if $zip; then
    archive="build/$binary-$version.zip"
    rm -f "$archive"
    ditto -c -k --keepParent "$app" "$archive"
    echo "$archive"
fi
