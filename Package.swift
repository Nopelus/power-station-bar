// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PowerStationBar",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PowerStationBar", targets: ["PowerStationBar"])],
    targets: [
        // What a power station is. No Bluetooth, no brands, no UI.
        .target(name: "StationKit"),
        // One target per brand. Each depends on StationKit only.
        .target(name: "EcoFlow", dependencies: ["StationKit"]),
        .target(name: "AnkerSolix", dependencies: ["StationKit"]),
        // Views, the menu bar icon and the connection logic. No Bluetooth, no brands.
        .target(name: "StationUI", dependencies: ["StationKit"]),
        // The app: Bluetooth, storage, sign-in. The only place that lists the brands.
        .executableTarget(name: "PowerStationBar", dependencies: ["StationKit", "EcoFlow", "AnkerSolix", "StationUI"]),

        .testTarget(name: "StationKitTests", dependencies: ["StationKit"]),
        .testTarget(name: "EcoFlowTests", dependencies: ["EcoFlow"]),
        .testTarget(name: "AnkerSolixTests", dependencies: ["AnkerSolix"]),
        .testTarget(name: "StationUITests", dependencies: ["StationUI"]),
        .testTarget(name: "PowerStationBarTests", dependencies: ["PowerStationBar"]),
    ]
)
