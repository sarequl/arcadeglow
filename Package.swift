// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Afterglow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Afterglow", targets: ["Afterglow"])
    ],
    targets: [
        .target(
            name: "CLibretro",
            path: "Sources/CLibretro",
            linkerSettings: [.linkedFramework("OpenGL")]
        ),
        .executableTarget(
            name: "Afterglow",
            dependencies: ["CLibretro"],
            path: "Sources/Afterglow",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
