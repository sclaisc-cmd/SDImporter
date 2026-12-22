// swift-tools-version: 5.8

import PackageDescription

let package = Package(
    name: "SDImporter",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SDImporterCore", targets: ["SDImporterCore"]),
        .executable(name: "SDImporterApp", targets: ["SDImporterApp"])
    ],
    targets: [
        .target(
            name: "SDImporterCore",
            dependencies: [],
            path: "Sources/SDImporterCore"
        ),
        .executableTarget(
            name: "SDImporterApp",
            dependencies: ["SDImporterCore"],
            path: "Sources/SDImporterApp"
        ),
        .testTarget(
            name: "SDImporterCoreTests",
            dependencies: ["SDImporterCore"],
            path: "Tests/SDImporterCoreTests"
        )
    ]
)
