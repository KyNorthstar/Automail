// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "automail",
    
    
    platforms: [
        .macOS(.v13),
        .custom("CachyOS", versionString: "26"),
    ],
    
    
    products: [
        .executable(name: "automail", targets: ["automail"]),
        .library(name: "AutomailCore", targets: ["AutomailCore"]),
    ],
    
    
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml.git", from: "2.3.1"),
    ],
    
    
    targets: [
        .target(
            name: "AutomailCore",
            dependencies: [
                .product(name: "TOML", package: "swift-toml"),
            ],
        ),
        
        .executableTarget(
            name: "automail",
            dependencies: [
                "AutomailCore"
            ],
        ),
        
        .testTarget(name: "AutomailCoreTests", dependencies: ["AutomailCore"]),
    ],
)
