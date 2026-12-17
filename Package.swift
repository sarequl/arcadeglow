// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ArcadeGlow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ArcadeGlow", targets: ["ArcadeGlow"])
    ],
    targets: [
        .target(
            name: "CLibretro",
            path: "Sources/CLibretro",
            linkerSettings: [.linkedFramework("OpenGL")]
        ),
        .executableTarget(
            name: "ArcadeGlow",
            dependencies: ["CLibretro"],
            path: "Sources/ArcadeGlow",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
