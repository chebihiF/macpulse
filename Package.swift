// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacPulse",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MacPulseCore", targets: ["MacPulseCore"]),
        .executable(name: "macpulse", targets: ["MacPulseCLI"]),
        .executable(name: "MacPulseApp", targets: ["MacPulseApp"]),
    ],
    targets: [
        .target(name: "MacPulseCore"),
        .executableTarget(name: "MacPulseCLI", dependencies: ["MacPulseCore"]),
        .executableTarget(name: "MacPulseApp", dependencies: ["MacPulseCore"]),
        .testTarget(name: "MacPulseCoreTests", dependencies: ["MacPulseCore"]),
    ]
)
