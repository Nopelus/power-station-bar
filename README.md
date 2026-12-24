<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Power Station Bar icon">
</p>

<h1 align="center">Power Station Bar</h1>

<p align="center">
  The charge and power of your EcoFlow or Anker SOLIX portable power station, in the Mac menu bar.
</p>

<p align="center">
  English | <a href="README.ru.md">Русский</a>
</p>

<p align="center">
  <img src="docs/images/menubar.png" alt="The station's charge in the menu bar">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
    <img src="docs/images/panel-light.png" alt="The panel with charge, input and output">
  </picture>
</p>

## What it does

- Shows the charge in the menu bar, like the Mac's own battery
- Shows power in and out, in total and by port, where the station reports it
- Draws a chart of power or charge for the last hour or day
- Can open at login
- Connects straight to the station over Bluetooth, without the internet
- Only reads. It never changes a setting on your station
- Has no analytics and no servers

## Supported stations

"Verified" means checked against a real station. "Untested" means the code comes from an open-source project that supports the model and passes tests with recorded or generated data, but nobody has compared it with the real thing yet.

| Brand | Models | Status |
| --- | --- | --- |
| EcoFlow | DELTA 3 | Verified |
| EcoFlow | DELTA 3 Classic, DELTA 3 1000 Air, DELTA 3 1000 Air (10ms UPS), DELTA 3 1500, DELTA 3 2000 Air, DELTA 3 Plus, DELTA 3 Max, DELTA 3 Max Plus, DELTA 3 Ultra, DELTA 3 Ultra Plus | Untested |
| EcoFlow | DELTA 2, DELTA 2 Black, DELTA 2 Max | Untested |
| EcoFlow | DELTA Pro, DELTA Pro 3, DELTA Pro Ultra, DELTA Pro Ultra X | Untested |
| EcoFlow | RIVER 2, RIVER 2 Max, RIVER 2 Pro | Untested |
| EcoFlow | RIVER 3, RIVER 3 UPS, RIVER 3 Plus, RIVER 3 Plus Wireless | Untested |
| Anker SOLIX | C300 and C300X, C300 DC, C800 and C800X, C1000 and C1000X, C1000 Gen 2, F3800 | Untested |

Do you own an untested one? [Tell us how it works](docs/reporting-a-model.md). It takes about ten minutes and no code.

## Install

You need macOS 14 or later and a Mac with Bluetooth, Apple silicon or Intel.

1. Download `PowerStationBar-<version>.zip` from the [latest release](https://github.com/Nopelus/power-station-bar/releases/latest) and open it.
2. Move **Power Station Bar** to the Applications folder.
3. Open it. macOS says that it can't check the app, because the app is not notarised by Apple. Close the message without moving the app to the Trash.
4. Open **System Settings › Privacy & Security**, scroll down to **Security** and click **Open Anyway**. The button is there for about an hour after you tried to open the app.
5. Confirm, and enter your Mac password.

You do this once for each version you download. On macOS 14, Control-clicking the app and choosing **Open** works too; from macOS 15 on it does not.

The rest of your Mac's protection stays on, and there is no need to turn anything off. If you would rather not trust a download, [build the app yourself](#build-from-source). To check the file, compare the output of `shasum -a 256 PowerStationBar-*.zip` with `SHA256SUMS.txt` in the release.

## First run

1. Allow Bluetooth when macOS asks.
2. Close the brand's app on your phone. A station accepts one Bluetooth connection at a time.
3. If the app asks which station to use, choose yours.
4. **Anker SOLIX:** no account is needed. Some stations ask you to press a button on them the first time you connect.
5. **EcoFlow:** the station only talks to its owner, so the app needs the numeric ID of your EcoFlow account, once. There are three ways:
   - **In the browser.** The app opens a short guide. You sign in on EcoFlow's own site, with Apple or any other way, and a bookmark from the guide passes the ID back to the app.
   - **By hand**, if you know the ID.
   - **With email and password.** They are sent to EcoFlow only and are not stored.

After that, everything happens between your Mac and the station. To start the app with your Mac, turn on **Open at Login** in its menu.

## Privacy

- The EcoFlow account ID is kept in your Mac's Keychain. The password is never saved.
- The app contacts EcoFlow only if you sign in with email and password. The browser guide opens EcoFlow's site in your browser.
- The app never changes a station's settings, but some Anker stations register it as a client while connecting.
- Readings, the chart's history and your choice of station stay on your Mac.

## Troubleshooting

**The app can't find or connect to the station.** Close the brand's app on your phone, because it may hold the only connection. Then check that the station is on, Bluetooth is on, and the Mac is within a few metres.

**The phone app can't connect.** That's the same limit from the other side. Choose **Pause for 10 Minutes** and the station is free for your phone.

**It says the station belongs to another account.** Sign in with the EcoFlow account the station is linked to in the EcoFlow app.

**macOS asks for access to the Keychain after an update.** The Keychain remembers which app saved an item by its signature. Without a paid Apple certificate, every version has a new signature, so to macOS the update looks like a different app. Check that the message names Power Station Bar, enter your Mac password and choose **Always Allow**. **Allow** works too, but macOS will ask again next time. If you choose **Deny**, the app can't read the ID, and you can sign in again.

**A number looks wrong.** On an untested model, please send a [model report](docs/reporting-a-model.md). Otherwise, open a [bug report](https://github.com/Nopelus/power-station-bar/issues/new?template=bug.yml).

**Is there a version for Windows or Linux?** No, the app is for macOS only.

**Can it turn outlets on and off?** No. It only reads, by design. To connect, it sends what the handshake needs: proof of the owner's account to an EcoFlow station, and the time and time zone of your Mac to an Anker one.

**Will you add my station?** Other brands are welcome, see [Adding a station](docs/adding-a-station.md). For EcoFlow, see the next section.

## About EcoFlow and this project

In autumn 2026 EcoFlow asked the authors of ha-ef-ble, the project the EcoFlow part of this app is based on, to stop, and named the safety of the Bluetooth protocol as the reason. They agreed that ha-ef-ble stays available and gets fixes, but no new devices after v1.3.0. The authors describe it in [discussion 521](https://github.com/rabits/ha-ef-ble/discussions/521).

Power Station Bar is a separate project and was not part of that agreement. It follows the same limit: it adds no EcoFlow models that ha-ef-ble lacks and declines pull requests that would. It also sends no commands that change a station's settings.

A firmware update from the maker can change the protocol and stop the app from working.

## Build from source

You need Swift 6, from Xcode 16 or later or its Command Line Tools.

```sh
git clone https://github.com/Nopelus/power-station-bar.git
cd power-station-bar
scripts/test.sh
scripts/build-app.sh
```

The app appears in `build/`. An app you built yourself opens without the step in System Settings.

[Architecture](docs/architecture.md) explains how it works inside, and [Contributing](CONTRIBUTING.md) how to help.

## Credits

This app exists thanks to people who worked out these protocols and shared the result:

- [ha-ef-ble](https://github.com/rabits/ha-ef-ble) by rabits and contributors, Apache License 2.0: the EcoFlow protocol
- [SolixBLE](https://github.com/flip-dots/SolixBLE) by Harvey Lelliott, MIT License: the Anker SOLIX protocol

Both were ported to Swift and changed. Details are in [NOTICE](NOTICE).

## Licence

[Apache License 2.0](LICENSE)

Power Station Bar is unofficial and is not affiliated with, endorsed by or sponsored by EcoFlow or Anker. Product names and trademarks belong to their owners.
