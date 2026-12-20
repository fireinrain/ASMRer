// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ASMRer",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ASMRer", targets: ["ASMRer"])
    ],
    targets: [
        .executableTarget(
            name: "ASMRer",
            path: "Sources/ASMRer",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ASMRerTests",
            dependencies: ["ASMRer"],
            path: "Tests/ASMRerTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
