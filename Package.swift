// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "macOsHWstats",
    platforms: [.macOS(.v27)],
    targets: [
        .target(name: "HWCore"),
        .executableTarget(name: "HWStats", dependencies: ["HWCore"]),
        .executableTarget(name: "HWStatsHelper", dependencies: ["HWCore"]),
        .executableTarget(name: "hwprobe", dependencies: ["HWCore"]),
        .testTarget(name: "HWCoreTests", dependencies: ["HWCore"]),
    ],
    swiftLanguageModes: [.v6]
)
