// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "automail",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AutomailCore", targets: ["AutomailCore"]),
    ],
    targets: [
        .target(name: "AutomailCore"),
        .testTarget(name: "AutomailCoreTests", dependencies: ["AutomailCore"]),
    ]
)
