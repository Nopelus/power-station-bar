// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// Every supported station. A new model of a known family is one more entry.
///
/// Only models that ha-ef-ble supports belong here: its authors agreed with EcoFlow not to add new ones,
/// and this project follows the same agreement.
enum ModelCatalogue {
    static func model(serial: String) -> StationModel? {
        models.first { $0.serialPrefixes.contains(where: serial.hasPrefix) }
    }

    static let models: [StationModel] = [
        // DELTA 3
        StationModel(name: "DELTA 3", serialPrefixes: ["P231"], support: .verified,
                     profile: .version3, telemetry: .protobuf(.delta3())),
        StationModel(name: "DELTA 3 Classic", serialPrefixes: ["P321", "P322"],
                     profile: .version3, telemetry: .protobuf(.delta3())),
        StationModel(name: "DELTA 3 1000 Air", serialPrefixes: ["PR11"],
                     profile: .version3, telemetry: .protobuf(.delta3(hasCarSocket: false))),
        StationModel(name: "DELTA 3 1000 Air (10ms UPS)", serialPrefixes: ["PR12"],
                     profile: .version3, telemetry: .protobuf(.delta3(hasCarSocket: false))),
        StationModel(name: "DELTA 3 2000 Air", serialPrefixes: ["PR21"],
                     profile: .version3, telemetry: .protobuf(.delta3(hasCarSocket: false))),
        StationModel(name: "DELTA 3 Plus", serialPrefixes: ["P351"],
                     profile: .version3, telemetry: .protobuf(.delta3(hasSecondDCInput: true))),
        StationModel(name: "DELTA 3 Max", serialPrefixes: ["D3N1"],
                     profile: .version3, telemetry: .protobuf(.delta3())),
        StationModel(name: "DELTA 3 Max Plus", serialPrefixes: ["D3M1"], profile: .version3,
                     telemetry: .protobuf(.delta3(hasSecondDCInput: true, hasThirdUSBC: true))),
        StationModel(name: "DELTA 3 Ultra", serialPrefixes: ["D751"],
                     profile: .version3, telemetry: .protobuf(.delta3())),
        StationModel(name: "DELTA 3 Ultra Plus", serialPrefixes: ["D511"], profile: .version3,
                     telemetry: .protobuf(.delta3(hasSecondDCInput: true, hasThirdUSBC: true))),

        // DELTA 2. The DELTA 3 1500 is one of them inside.
        StationModel(name: "DELTA 2", serialPrefixes: ["R331", "R335"],
                     profile: .version2, telemetry: .heartbeats(.delta2)),
        StationModel(name: "DELTA 2 Black", serialPrefixes: ["R701"],
                     profile: .version2, telemetry: .heartbeats(.delta2)),
        StationModel(name: "DELTA 3 1500", serialPrefixes: ["D361", "D365"],
                     profile: .version2, telemetry: .heartbeats(.delta2)),
        StationModel(name: "DELTA 2 Max", serialPrefixes: ["R351", "R354"],
                     profile: .version2Unmasked, telemetry: .heartbeats(.delta2Max)),

        // DELTA Pro
        StationModel(name: "DELTA Pro",
                     serialPrefixes: ["DCA", "DCC", "DCE", "DCF", "DCG", "DCJ", "DCK", "DCS", "DCT", "DCU", "Z1"],
                     profile: .deltaPro, telemetry: .heartbeats(.deltaPro())),
        StationModel(name: "DELTA Pro", serialPrefixes: ["R511"],
                     profile: .deltaPro, telemetry: .heartbeats(.deltaPro(solarModule: 0x07))),
        StationModel(name: "DELTA Pro 3", serialPrefixes: ["MR51", "MR54"],
                     profile: .version3, telemetry: .protobuf(.deltaPro3)),
        StationModel(name: "DELTA Pro Ultra", serialPrefixes: ["Y711"],
                     profile: .version3, telemetry: .protobuf(.deltaProUltra)),
        StationModel(name: "DELTA Pro Ultra X", serialPrefixes: ["P101"],
                     profile: .version3, telemetry: .protobuf(.deltaProUltraX)),

        // RIVER 2
        StationModel(name: "RIVER 2", serialPrefixes: ["R601", "R603"],
                     profile: .version2Unmasked, telemetry: .heartbeats(.river2)),
        StationModel(name: "RIVER 2 Max", serialPrefixes: ["R611", "R613"],
                     profile: .version2Unmasked, telemetry: .heartbeats(.river2)),
        StationModel(name: "RIVER 2 Pro", serialPrefixes: ["R621", "R623"],
                     profile: .version2Unmasked, telemetry: .heartbeats(.river2)),

        // RIVER 3
        StationModel(name: "RIVER 3", serialPrefixes: ["R651", "R653"],
                     profile: .version3, telemetry: .protobuf(.river3)),
        StationModel(name: "RIVER 3 UPS", serialPrefixes: ["R654", "R655"],
                     profile: .version3, telemetry: .protobuf(.river3)),
        StationModel(name: "RIVER 3 Plus", serialPrefixes: ["R631", "R634"],
                     profile: .version3, telemetry: .protobuf(.river3)),
        StationModel(name: "RIVER 3 Plus Wireless", serialPrefixes: ["R635"],
                     profile: .version3, telemetry: .protobuf(.river3)),
    ]
}
