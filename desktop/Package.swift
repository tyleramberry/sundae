// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sundae",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Sundae", targets: ["Sundae"]),
    ],
    targets: [
        .target(
            name: "SundaeCore",
            path: "Sources/SundaeCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Sundae",
            dependencies: ["SundaeCore"],
            path: "Sources/Sundae",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SundaeCoreTests",
            dependencies: ["SundaeCore"],
            path: "Tests/SundaeCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
