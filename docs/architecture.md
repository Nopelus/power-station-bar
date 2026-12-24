# Architecture

Power Station Bar is one Swift package with no outside dependencies. Each target knows as little as it can.

| Target | Knows about | Does not know about |
| --- | --- | --- |
| `StationKit` | What a station, a reading and a driver are | Bluetooth, brands, UI |
| `EcoFlow`, `AnkerSolix` | One brand's protocol each | Bluetooth, UI, each other |
| `StationUI` | The menu bar item, the panel, and the rules for connecting, pausing and retrying | Protocols, Bluetooth |
| `PowerStationBar` | Everything else: Bluetooth, storage, sign-in, and the list of brands | Message formats |

```mermaid
flowchart LR
    Station([Power station])
    subgraph App[Power Station Bar]
        Bluetooth[Bluetooth connection]
        Session[Brand session]
        UI[Menu bar and panel]
    end
    Station -- notifications --> Bluetooth
    Bluetooth -- bytes in --> Session
    Session -- "send" --> Bluetooth
    Bluetooth -- writes --> Station
    Session -- "confirmationNeeded, ready, reading" --> UI
```

## Bytes in, events out

A brand is a `StationDriver`. It does two things: it recognises its stations by their Bluetooth advertisement, and it makes a `StationSession` for each connection.

A session never touches Bluetooth. The app hands it the bytes that arrived, and it answers with a list of events:

- `send`: write these bytes to the station
- `confirmationNeeded`: the station waits for its owner to press a button on it, so the app should wait longer
- `ready`: the handshake is done and the station accepted us
- `reading`: the latest known state, complete, not only what changed

That makes a session plain logic. A test can replay a whole conversation, byte by byte, without a station or a Bluetooth radio.

The app keeps these promises to a session:

1. One session lives for one connection. A reconnect gets a new one, so nothing old can leak into it.
2. `start()` is called once, when notifications are on.
3. `receive(_:)` is called for every notification, in order. A notification can hold a part of a message or several of them, so sessions keep their own buffer.
4. `poll()` is called every `pollInterval` seconds, if the session sets one.
5. Writes wait for the station's confirmation, unless the session says with `acknowledgesWrites` that the station sends none.

Whatever else a driver needs from the advertisement travels in the `connectionHint` of the `Station`. The app passes it back unread.

## Errors

A session throws a `SessionError` when it cannot go on:

- `wrongAccount`: the station belongs to another account. Trying again will not help.
- `refused`: the station said no. The error carries its code.
- `protocolViolation`: the data makes no sense. A new connection may help.

## Readings

In a `Reading`, `nil` means "the station has not told us", and it is never shown as zero. Power is always positive; the direction comes from the field or the port. Values are in watts, percent, minutes and °C.

## Rules that hold everywhere

- **Read only.** Sessions send what is needed to connect and to ask for data. They never change a setting. The Anker handshake includes the Mac's time and time zone, because the station expects them, and some Anker stations register the app as a client.
- **Private by default.** A station's `id` can be its serial number or Bluetooth address. It is never logged in full.
- **Ask first.** The app never connects to a station the person has not chosen. It could be a neighbour's, and connecting can send something derived from the account.
- **Brands stay apart.** A brand target depends on `StationKit` only. The app is the one place that lists the brands.

To add a model or a brand, see [Adding a station](adding-a-station.md).

## Other systems

The app is for macOS only. `StationKit` and the brand drivers contain no UI or Bluetooth code, so an app for another system could reuse their logic. It would need its own Bluetooth connection, its own tray UI, and a replacement for the Apple crypto frameworks the drivers use, CryptoKit and CommonCrypto.
