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
    
    
    targets: [
        .target(name: "AutomailCore"),
        
        .executableTarget(
            name: "automail",
            dependencies: [
                "AutomailCore"
            ],
        ),
        
        .testTarget(name: "AutomailCoreTests", dependencies: ["AutomailCore"]),
    ],
)
