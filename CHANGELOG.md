# Changelog

All notable changes to this project are written here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - Unreleased

The first version.

### Added

- Charge in the menu bar, and a panel with power in and out, over Bluetooth
- A chart of power or charge for the last hour or day
- A quiet light in the menu bar icon while the app connects, and a short glow when the station answers
- Open at login
- A notification when the charge falls to 20% and to 10%, off until you turn it on
- EcoFlow portable power stations. DELTA 3 is verified on a real station, the other models are untested
- Anker SOLIX portable power stations, all untested
- Sign-in to EcoFlow with Apple or with email and password: the app takes the account ID by itself. A guide for the browser and entering the ID by hand are there too
- "Pause for 10 Minutes", which frees the station for the phone app
- "Copy Diagnostics", for reports about a model or a bug
- The hardened runtime, which keeps other programs from loading their code into the app
- `scripts/create-signing-identity.sh`, so that macOS keeps the Bluetooth access you allowed when you build a new version yourself

[Unreleased]: https://github.com/Nopelus/power-station-bar/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/Nopelus/power-station-bar/releases/tag/v0.1.0
