// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lisentme",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Lisentme", targets: ["Lisentme"])
    ],
    targets: [
        .executableTarget(
            name: "Lisentme",
            path: "Sources/Lisentme",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "LisentmeTests",
            dependencies: ["Lisentme"],
            path: "Tests/LisentmeTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
