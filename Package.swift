// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumenTex",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LumenTexCore", targets: ["LumenTexCore"]),
        .executable(name: "LumenTex", targets: ["LumenTex"])
    ],
    targets: [
        .target(
            name: "LumenTexCore",
            path: "Sources/LumenTexCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedLibrary("z")
            ]
        ),
        .executableTarget(
            name: "LumenTex",
            dependencies: ["LumenTexCore"],
            path: "Sources/LumenTex",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "LumenTexTests",
            dependencies: ["LumenTexCore"],
            path: "Tests/LumenTexTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
