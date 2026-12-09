// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "automail",
    
    
    platforms: [
        .macOS(.v15),
        .custom("CachyOS", versionString: "26"),
    ],
    
    
    products: [
        .executable(name: "automail", targets: ["automail"]),
        .library(name: "AutomailCore", targets: ["AutomailCore"]),
    ],
    
    
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml.git", from: "2.3.1"),
        .package(url: "https://github.com/apple/swift-nio-imap.git", .upToNextMinor(from: "0.5.0")),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.64.0"),
        .package(url: "https://github.com/apple/swift-nio-extras.git", from: "1.0.0"),
    ],
    
    
    targets: [
        .target(
            name: "AutomailCore",
            dependencies: [
                .product(name: "TOML", package: "swift-toml"),
            ],
        ),
        
        .target(
            name: "AutomailImap",
            dependencies: [
                "AutomailCore",
                .product(name: "IMAPCommands", package: "swift-nio-imap"),
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
            ],
        ),
        
        .target(
            name: "AutomailPlatform",
            dependencies: [
                "AutomailCore",
            ],
        ),
        
        .executableTarget(
            name: "automail",
            dependencies: [
                "AutomailCore",
                "AutomailImap",
                "AutomailPlatform",
            ],
        ),
        
        .testTarget(name: "AutomailCoreTests", dependencies: ["AutomailCore"]),
        
        .testTarget(name: "AutomailPlatformTests", dependencies: ["AutomailCore", "AutomailPlatform"]),
        
        .testTarget(
            name: "AutomailImapTests",
            dependencies: [
                "AutomailCore",
                "AutomailImap",
                .product(name: "IMAPCommands", package: "swift-nio-imap"),
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOExtras", package: "swift-nio-extras"),
            ],
        ),
    ],
)
