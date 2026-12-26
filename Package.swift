// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "iPhoneKeyBridge",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KeyBridgeCore", targets: ["KeyBridgeCore"]),
        .executable(name: "iPhoneKeyBridge", targets: ["iPhoneKeyBridgeApp"]),
        .executable(name: "KeyBridgeSelfTest", targets: ["KeyBridgeSelfTest"])
    ],
    targets: [
        .target(
            name: "KeyBridgeCore",
            linkerSettings: [
                .linkedFramework("Network"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("SystemConfiguration")
            ]
        ),
        .executableTarget(
            name: "iPhoneKeyBridgeApp",
            dependencies: ["KeyBridgeCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "KeyBridgeSelfTest",
            dependencies: ["KeyBridgeCore"]
        )
    ]
)
