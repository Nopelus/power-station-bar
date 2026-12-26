#!/bin/bash
# Creates a signing key of your own, which build-app.sh then uses for every build. macOS then sees each build as
# the same app, and access to Bluetooth, once allowed, stays allowed after an update. The Keychain still asks: without
# a certificate from Apple it also compares the hash of the build.
#
# The key stays in one folder on this Mac. Nothing is added to your login keychain, and nothing is marked as trusted.
# Never share the folder: whoever has the key can sign an app that macOS takes for this one. The password of the key
# is in the same folder, so any program that runs under your account can use the key too.
# SIGNING_PATH sets the folder. To undo, delete it.
set -euo pipefail

folder="${SIGNING_PATH:-$HOME/Library/Application Support/Power Station Bar Signing}"
if [[ -e "$folder" ]]; then echo "Already there: $folder" >&2; exit 1; fi

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
password="$(/usr/bin/openssl rand -hex 24)"
cat > "$work/certificate.cnf" <<CONFIG
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = Power Station Bar (local build)
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/certificate.cnf" \
    -keyout "$work/key.pem" -out "$work/certificate.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/certificate.pem" \
    -out "$work/identity.p12" -passout "pass:$password"

# A home folder of its own, so that codesign finds the key without a change to your list of keychains.
new="$work/signing"
mkdir -p "$new/Library/Preferences" "$new/Library/Keychains"
keychain="$new/signing.keychain-db"
printf '%s' "$password" > "$new/password"
/usr/bin/openssl x509 -in "$work/certificate.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > "$new/identity"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
mkdir -p "$(dirname "$folder")"
mv "$new" "$folder"
echo "$folder"
