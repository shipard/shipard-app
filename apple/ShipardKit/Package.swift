// swift-tools-version: 6.2

import PackageDescription

// Veškerá logika aplikace (#177 D35): originy, most, identita zařízení, klient
// serveru. Bez závislostí třetích stran; testuje se `swift test` bez simulátoru.
let package = Package(
    name: "ShipardKit",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "ShipardKit", targets: ["ShipardKit"]),
    ],
    targets: [
        .target(
            name: "ShipardKit",
            resources: [.copy("Resources/bridge.js")]
        ),
        // Generátor fixture podpisu pro server (#177 U48) — viz testing/fixtures/devices/.
        .executableTarget(name: "make-device-fixture", dependencies: ["ShipardKit"]),
        .testTarget(name: "ShipardKitTests", dependencies: ["ShipardKit"]),
    ]
)
