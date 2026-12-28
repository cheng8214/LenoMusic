// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LenoMusic",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LenoMusic", targets: ["LenoMusic"])
    ],
    targets: [
        .executableTarget(
            name: "LenoMusic",
            path: "Sources/LenoMusic",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
                .linkedLibrary("z")
            ]
        )
    ]
)
