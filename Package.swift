// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NanoGPG",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "NanoGPG", targets: ["NanoGPG"])],
    targets: [
        .target(name: "NanoGPGCore", linkerSettings: [.linkedFramework("Security")]),
        .executableTarget(name: "NanoGPG", dependencies: ["NanoGPGCore"]),
        .testTarget(name: "NanoGPGCoreTests", dependencies: ["NanoGPGCore"]),
    ]
)
