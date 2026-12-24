// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import StationKit

/// Every supported model. Each address comes from the device classes of SolixBLE.
///
/// The F2000 and F2600 are absent: SolixBLE does not tell how to recognise them by their advertisements.
extension Model {
    static let catalogue = [c300, c300DC, c800, c1000, c1000Gen2, f3800]

    /// Also the C300X.
    static let c300 = Model(
        name: "C300",
        recognition: .init(namePattern: .init(contains: "C300", excludes: "DC")),
        stream: .firstGeneration,
        telemetry: TelemetryMap(
            battery: 0xbb,
            input: 0xad,
            output: 0xae,
            ports: [
                .acIn: [0xa5],
                .solarIn: [0xac],
                .acOut: [0xa6],
                .usbOut: [
                    .init(0xa7, direction: 0xbd), .init(0xa8, direction: 0xbe),
                    .init(0xa9, direction: 0xbf), .init(0xaa, direction: 0xc0),
                ],
                .dcOut: [0xab],
            ],
            temperature: 0xb9,
            remaining: 0xa4,
            activity: .reported(0xba, [0: .idle, 1: .discharging, 2: .charging])
        )
    )

    static let c300DC = Model(
        name: "C300 DC",
        recognition: .init(names: ["Anker SOLIX C300 DC"]),
        stream: .firstGenerationWithoutRequest,
        telemetry: TelemetryMap(
            battery: 0xb7,
            input: 0xac,
            output: 0xad,
            ports: [
                .solarIn: [0xab],
                .usbOut: [
                    .init(0xa4, direction: 0xb9), .init(0xa5, direction: 0xba),
                    .init(0xa6, direction: 0xbb), .init(0xa7, direction: 0xbc),
                    .init(0xa8, direction: 0xbd), .init(0xa9, direction: 0xbe),
                ],
                .dcOut: [0xaa],
            ],
            temperature: 0xb5,
            remaining: 0xa3,
            activity: .reported(0xb6, [0: .idle, 1: .discharging, 2: .charging])
        )
    )

    /// Also the C800X. SolixBLE does not know where the 12 V output is.
    static let c800 = Model(
        name: "C800",
        recognition: .init(productTypes: [0xb103]),
        stream: .firstGeneration,
        telemetry: midSize()
    )

    /// Probably the C1000X too, if it advertises this name. The 12 V output has a status byte and then one byte of watts.
    static let c1000 = Model(
        name: "C1000",
        recognition: .init(names: ["Anker SOLIX C1000"]),
        stream: .firstGeneration,
        telemetry: midSize(dcOut: [.init(.init(0xb2, 2..<3))])
    )

    /// The layout the C800 and C1000 share.
    private static func midSize(dcOut: [TelemetryMap.Socket]? = nil) -> TelemetryMap {
        var map = TelemetryMap(
            battery: 0xc1,
            input: 0xaf,
            output: 0xb0,
            ports: [
                .acIn: [0xa5],
                .solarIn: [0xae],
                .acOut: [0xa6],
                .usbOut: [0xa7, 0xa8, 0xa9, 0xaa],
            ],
            temperature: 0xbd,
            remaining: 0xa4,
            activity: .balance
        )
        map.ports[.dcOut] = dcOut
        return map
    }

    /// Reports no total input.
    static let c1000Gen2 = Model(
        name: "C1000 Gen 2",
        recognition: .init(
            productTypes: [0xb118, 0xb119],
            names: ["SOLIX C1000 Gen 2", "SOLIX C1000 Plus", "SOLIX C1000X Gen 2"]
        ),
        stream: .secondGeneration,
        telemetry: TelemetryMap(
            battery: .init(0xa5, 3..<4),
            output: .init(0xa6, 1..<3),
            ports: [
                .acIn: [.init(.init(0xa6, 3..<5))],
                .solarIn: [secondGenerationSocket(0xa8)],
                .acOut: [secondGenerationSocket(0xa7)],
                .usbOut: [0xaa, 0xab, 0xac, 0xae].map(secondGenerationUSB),
                .dcOut: [secondGenerationSocket(0xb2)],
            ],
            temperature: .init(0xa5, 1..<2),
            activity: .balance
        )
    )

    /// `type | status | watts (2)`.
    private static func secondGenerationSocket(_ tag: UInt8) -> TelemetryMap.Socket {
        .init(.init(tag, 2..<4))
    }

    private static func secondGenerationUSB(_ tag: UInt8) -> TelemetryMap.Socket {
        .init(.init(tag, 2..<4), direction: .init(tag, 1..<2))
    }

    /// Also the F3800 Plus. Reports no total input. SolixBLE does not know where the
    /// DC output power is.
    static let f3800 = Model(
        name: "F3800",
        recognition: .init(productTypes: [0xb106, 0xb112], names: ["Anker SOLIX F3800", "Anker SOLIX F3800 Plus"]),
        stream: .firstGeneration,
        telemetry: TelemetryMap(
            battery: 0xad,
            output: 0xb2,
            ports: [
                .acIn: [0xa5],
                .solarIn: [0xae],
                .acOut: [0xa6],
                .usbOut: [
                    .init(0xa7, direction: 0xc2), .init(0xa8, direction: 0xc3), .init(0xa9, direction: 0xc4),
                    .init(0xaa, direction: 0xc5), .init(0xab, direction: 0xc6),
                ],
            ],
            temperature: 0xbe,
            remaining: 0xa4,
            // The source: solar, AC or both.
            activity: .reported(0xbd, [1: .charging, 2: .charging, 3: .charging], unplugged: 0)
        )
    )
}
