// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GQuotaCore",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "GQuotaCore",
            targets: ["GQuotaCore"]
        ),
        .library(
            name: "GQuotaUI",
            targets: ["GQuotaUI"]
        )
    ],
    targets: [
        .target(
            name: "GQuotaCore",
            path: "Sources/GQuotaCore",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "GQuotaUI",
            dependencies: ["GQuotaCore"],
            path: "Sources/GQuotaUI",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "GQuotaCoreTests",
            dependencies: ["GQuotaCore", "GQuotaUI"],
            path: "Tests/GQuotaCoreTests"
        )
    ]
)
