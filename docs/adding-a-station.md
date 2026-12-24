# Adding a station

First, the shape of the code: [Architecture](architecture.md) is a five-minute read.

## What can be added

- **Portable power stations** that report their state over Bluetooth.
- **EcoFlow: only models that [ha-ef-ble](https://github.com/rabits/ha-ef-ble) already supports.** EcoFlow and the authors of that project agreed that it adds no new devices after v1.3.0 ([discussion 521](https://github.com/rabits/ha-ef-ble/discussions/521)). Power Station Bar follows the same line, and pull requests with other EcoFlow models are declined.
- **Reading only.** Code that changes a station's settings is not accepted.

## Evidence for a mapping

A wrong number looks as believable as a right one. So every field needs a source:

1. Link where the mapping comes from: a file in an open-source project at a fixed commit, or your own captures compared with the station's screen.
2. Check that the source's licence allows the port, and add it to [NOTICE](../NOTICE).
3. State the unit, the scale and the sign. If the source leaves them open, say so.
4. If you are not sure what a field means, leave it out. `nil` is better than a guess.
5. Do not copy a mapping from a sibling model because the names look alike. Show that both use it.

A new model starts as `.untested`. It becomes `.verified` only when someone has compared it with a real station, as described in [Reporting a model](reporting-a-model.md). Link that report in the pull request.

## A model of a known brand

1. Add the model to the brand's catalogue: [EcoFlow](../Sources/EcoFlow/Models/ModelCatalogue.swift) or [Anker SOLIX](../Sources/AnkerSolix/ModelCatalogue.swift). New entries are untested unless they say otherwise.
2. Reuse an existing message layout only if the evidence shows it is the same. Otherwise add a new one.
3. Add tests (see below).
4. Add a row to the table in [README.md](../README.md) and [README.ru.md](../README.ru.md), and a line to [CHANGELOG.md](../CHANGELOG.md).

## A new brand

1. Add a target and a test target to `Package.swift`, and add the target to the dependencies of `PowerStationBar`. The new target depends on `StationKit` only.
2. Write a driver and a session.
3. Add the driver to the app's list of brands in [Brands.swift](../Sources/PowerStationBar/Brands.swift). Nothing else in the app should need to change. If it does, open an issue first so we can talk about it.
4. Add tests, the README rows, the NOTICE entry and a changelog line.

Here is a complete driver for "Voltbox", a brand we made up:

```swift
import Foundation
import StationKit

public struct VoltboxDriver: StationDriver {
    public let id = "voltbox"
    public let brand = "Voltbox"
    public let credential = Credential.none
    public let channels = [Channel(notify: "FFF1", write: "FFF2")]

    public init() {}

    /// Manufacturer data: company 0xFFFF, model byte, then a six-byte unit ID.
    public func identify(_ advertisement: Advertisement) -> Station? {
        guard let data = advertisement.manufacturerData.map([UInt8].init),
              data.count == 9, data[0] == 0xFF, data[1] == 0xFF,
              let model = Self.models[data[2]] else { return nil }
        let unit = data[3...].map { String(format: "%02x", $0) }.joined()
        return Station(driverID: id, id: unit, model: model, support: .untested)
    }

    public func makeSession(for station: Station, credential: String?) -> any StationSession {
        VoltboxSession()
    }

    private static let models: [UInt8: String] = [0x01: "Voltbox 500", 0x02: "Voltbox 1000"]
}

/// A status message is `56`, charge in percent, then input and output in watts (UInt16, little-endian).
final class VoltboxSession: StationSession {
    let pollInterval: TimeInterval? = 5
    private var buffer: [UInt8] = []
    private var isReady = false

    func start() throws -> [SessionEvent] { [.send(Self.statusRequest)] }
    func poll() throws -> [SessionEvent] { [.send(Self.statusRequest)] }

    func receive(_ data: Data) throws -> [SessionEvent] {
        buffer += data
        var events: [SessionEvent] = []
        while buffer.count >= 6 {
            let message = Array(buffer.prefix(6))
            buffer.removeFirst(6)
            guard message[0] == 0x56 else { throw SessionError.protocolViolation("unknown message") }
            if !isReady {
                isReady = true
                events.append(.ready)
            }
            var reading = Reading()
            reading.battery = Double(message[1])
            reading.input = Double(UInt16(message[2]) | UInt16(message[3]) << 8)
            reading.output = Double(UInt16(message[4]) | UInt16(message[5]) << 8)
            events.append(.reading(reading))
        }
        return events
    }

    private static let statusRequest = Data([0x55])
}
```

Some details that matter:

- `identify` returns `nil` for anything it does not know for sure. It sees every Bluetooth device nearby.
- `Station.id` has to stay the same for one unit. macOS hides the Bluetooth address, so take the ID from the advertisement. If the station broadcasts nothing unique, use `advertisement.peripheralID`, which is valid on this Mac only.
- `receive` handles a message that arrives in pieces, and several messages at once.
- If the station waits for a button press, send `.confirmationNeeded`, so the app gives the owner more time.
- `.ready` is sent once. Every `.reading` holds the full state, so a brand that reports only changes has to merge them.
- Check lengths before you read. Bytes from the air can be anything, and a bad message must throw, not crash.

If a station needs its owner's account ID, return `Credential.accountID` and use the `credential` passed to `makeSession`. The app then also needs a sign-in for the brand; `Sources/PowerStationBar/SignIn` has the EcoFlow one.

## Tests

Tests use Swift Testing and never need a station. A new model or brand needs at least:

- its advertisement, and one from another device that must be ignored
- a full session from `start()` to the first `.reading`
- a message split across notifications, and two messages in one
- a damaged message that throws
- each mapped field, with a value that would show a wrong scale or sign

Two of them for Voltbox:

```swift
import Foundation
import StationKit
import Testing
@testable import Voltbox

@Test func readsAStatusSplitAcrossNotifications() throws {
    let session = VoltboxSession()
    #expect(try session.start() == [.send(Data([0x55]))])
    #expect(try session.receive(Data([0x56, 80, 0x2C])) == [])

    var expected = Reading()
    expected.battery = 80
    expected.input = 300
    expected.output = 45
    #expect(try session.receive(Data([0x01, 45, 0])) == [.ready, .reading(expected)])
}

@Test func ignoresOtherDevices() {
    #expect(VoltboxDriver().identify(Advertisement(peripheralID: "1", name: "Headphones")) == nil)
}
```

Data can be recorded or generated. Say which in the test. In recorded data, replace the serial number, account ID, Bluetooth address and any keys with made-up values first, because the repository is public. Encrypted captures hide such values but still contain them, so generate those instead.

Run everything with:

```sh
scripts/test.sh
```
