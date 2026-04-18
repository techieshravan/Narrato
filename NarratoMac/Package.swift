// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "NarratoMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Narrato", targets: ["NarratoMac"])
    ],
    targets: [
        .executableTarget(
            name: "NarratoMac",
            path: "Sources/NarratoMac",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("PDFKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
