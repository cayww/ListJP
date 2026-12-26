// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NihonList",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // Main app library bundled by xtool / SweetPad.
        .library(
            name: "NihonList",
            targets: ["NihonList"]
        ),
    ],
    targets: [
        .target(
            name: "NihonList",
            resources: [
                .process("Resources"),
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .testTarget(
            name: "NihonListTests",
            dependencies: ["NihonList"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
