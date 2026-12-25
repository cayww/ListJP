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
        // WidgetKit extension for the home screen and lock screen.
        .library(
            name: "NihonListWidget",
            targets: ["NihonListWidget"]
        ),
    ],
    targets: [
        .target(
            name: "NihonListShared"
        ),
        .target(
            name: "NihonList",
            dependencies: ["NihonListShared"],
            resources: [
                .process("Resources"),
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "NihonListWidget",
            dependencies: ["NihonListShared"]
        ),
    ],
    swiftLanguageModes: [.v5]
)