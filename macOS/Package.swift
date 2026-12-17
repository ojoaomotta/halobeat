// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lumn",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Lumn", targets: ["Lumn"])
    ],
    targets: [
        .executableTarget(
            name: "Lumn",
            path: "Sources/Lumn",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Accelerate"),
                .linkedFramework("CoreImage"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
