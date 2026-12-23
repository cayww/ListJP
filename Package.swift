// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NihonList",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // An xtool project should contain exactly one library product,
        // representing the main app.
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
    ],
    swiftLanguageModes: [.v5]
)
