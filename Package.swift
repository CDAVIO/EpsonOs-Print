// swift-tools-version:5.9
// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

import PackageDescription

let package = Package(
    name: "EpsonPrint",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "EpsonPrintCore", path: "Sources/EpsonPrintCore"),
        .executableTarget(
            name: "EpsonPrint",
            dependencies: ["EpsonPrintCore"],
            path: "Sources/EpsonPrint"
        ),
        .testTarget(
            name: "EpsonPrintCoreTests",
            dependencies: ["EpsonPrintCore"],
            path: "Tests/EpsonPrintCoreTests"
        ),
    ]
)
