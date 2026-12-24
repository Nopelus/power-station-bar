// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Joulebar",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Joulebar", targets: ["Joulebar"])],
    targets: [
        // What a power station is. No Bluetooth, no brands, no UI.
        .target(name: "StationKit"),
        // One target per brand. Each depends on StationKit only.
        .target(name: "EcoFlow", dependencies: ["StationKit"]),
        .target(name: "AnkerSolix", dependencies: ["StationKit"]),
        // Views and the menu bar icon. Knows readings, not protocols.
        .target(name: "JoulebarUI", dependencies: ["StationKit"]),
        // The app: Bluetooth, storage, sign-in. The only place that lists the brands.
        .executableTarget(name: "Joulebar", dependencies: ["StationKit", "EcoFlow", "AnkerSolix", "JoulebarUI"]),

        .testTarget(name: "StationKitTests", dependencies: ["StationKit"]),
        .testTarget(name: "EcoFlowTests", dependencies: ["EcoFlow"]),
        .testTarget(name: "AnkerSolixTests", dependencies: ["AnkerSolix"]),
        .testTarget(name: "JoulebarUITests", dependencies: ["JoulebarUI"]),
    ]
)
