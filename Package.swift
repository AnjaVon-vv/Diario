// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Diario",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "DiarioCore", targets: ["DiarioCore"]),
        .executable(name: "diario", targets: ["DiarioCLI"]),
        .executable(name: "DiarioApp", targets: ["DiarioApp"]),
    ],
    targets: [
        .target(
            name: "DiarioCore",
            path: "Sources/DiarioCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "DiarioCLI",
            dependencies: ["DiarioCore"],
            path: "Sources/DiarioCLI"
        ),
        .executableTarget(
            name: "DiarioApp",
            dependencies: ["DiarioCore"],
            path: "Sources/DiarioApp"
        ),
        .testTarget(
            name: "DiarioCoreTests",
            dependencies: ["DiarioCore"],
            path: "Tests/DiarioCoreTests",
            swiftSettings: [
                .unsafeFlags([
                    "-load-plugin-library",
                    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib",
                ])
            ]
        ),
    ]
)
