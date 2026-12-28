# Security

## Report a vulnerability

Please report it privately: [open a private report](https://github.com/Nopelus/power-station-bar/security/advisories/new). Do not open a public issue.

Tell us what an attacker could do, how to reproduce it, and the versions of the app and macOS. Leave out your real serial number and account ID; made-up values are fine.

This is a volunteer project. We will answer as soon as we can, keep you posted, and credit you in the release notes if you wish.

## Supported versions

Fixes go into the latest release only.

## What is in scope

- Leaking the account ID, email, password or serial number, for example into logs or diagnostics
- Data from a nearby Bluetooth device that crashes the app or makes it do something it should not
- The sign-in guide and the way the account ID gets back to the app
- The build scripts and the published archives

Weaknesses in a station's firmware or in a brand's cloud belong to its maker. If Power Station Bar makes one worse, we want to know.

## What the app sends to a station

To connect, the app sends an EcoFlow station a token derived from your account ID and the station's serial number. A stranger's station would receive it too. That is why the app asks before the first connection to any station, even when only one is in range.

## What the app stores

- The EcoFlow account ID, in your Mac's Keychain
- Which station you use, which can include its serial number, and the history for the chart, in files on your Mac
- No email and no password. If you sign in with them, they go to EcoFlow only and are then forgotten

Releases are signed ad hoc and are not notarised by Apple. Each one comes with a SHA-256 checksum, and you can always [build from source](README.md#build-from-source).
