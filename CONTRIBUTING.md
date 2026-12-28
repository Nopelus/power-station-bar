# Contributing

Thank you for helping. The most useful thing right now needs no code: if you own a station marked "untested", [tell us how it works](docs/reporting-a-model.md).

## Before you start

- For a bug, open an issue with the form. For a vulnerability, follow [SECURITY.md](SECURITY.md) instead.
- For a small fix, send a pull request. For anything bigger, open an issue first so nobody works for nothing.

## What we don't accept

- **EcoFlow models that [ha-ef-ble](https://github.com/rabits/ha-ef-ble) lacks.** Its authors agreed with EcoFlow to add no new devices after v1.3.0 ([discussion 521](https://github.com/rabits/ha-ef-ble/discussions/521)), and Power Station Bar follows the same line.
- **Code that changes a station's settings.** The app only reads.
- **Analytics, servers or new dependencies.**

## Set up

You need macOS 14 or later and Swift 6, from Xcode 16 or later or its Command Line Tools.

```sh
git clone https://github.com/Nopelus/power-station-bar.git
cd power-station-bar
scripts/test.sh        # run the tests
scripts/build-app.sh   # build the app into build/
scripts/create-signing-identity.sh   # optional, once: macOS stops asking for Bluetooth after every build
```

`scripts/test.sh` passes extra arguments to `swift test`, for example `scripts/test.sh --filter EcoFlowTests`.

[Architecture](docs/architecture.md) explains how the parts fit together. [Adding a station](docs/adding-a-station.md) covers new models and brands.

## Code

- Keep the layers apart: brands know `StationKit` only, and views know readings, not protocols.
- Prefer the simplest thing that works. Comments say why, not what.
- New behaviour comes with a test. Tests must not need a station, a network or a Bluetooth radio.
- Never commit or log serial numbers, account IDs or passwords.
- If you port code, make sure its licence allows it, credit it in [NOTICE](NOTICE) and say in the file that it was changed.

## Pull requests

Keep each one to a single change, fill in the template, and add a line to [CHANGELOG.md](CHANGELOG.md) if users will notice. CI has to pass.

By contributing you agree that your work is licensed under the [Apache License 2.0](LICENSE).

## Releases

For maintainers: move the changelog entries to a section named after the version, run `scripts/test.sh` and `scripts/build-app.sh 0.1.0 --zip`, push a tag such as `v0.1.0`, and publish the archive as a GitHub release together with `SHA256SUMS.txt`, the output of `shasum -a 256` for it.
