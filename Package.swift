// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClearMyMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ScanningCore", targets: ["ScanningCore"]),
        .library(name: "JunkScanning", targets: ["JunkScanning"]),
        .library(name: "SpaceLensScanning", targets: ["SpaceLensScanning"]),
        .library(name: "UninstallerScanning", targets: ["UninstallerScanning"]),
        .library(name: "ToolkitScanning", targets: ["ToolkitScanning"]),
        .library(name: "CleaningCore", targets: ["CleaningCore"]),
    ],
    targets: [
        .target(
            name: "ScanningShims",
            path: "Sources/ScanningShims",
            publicHeadersPath: "include"
        ),
        .target(name: "ScanningCore", dependencies: ["ScanningShims"]),
        .target(name: "JunkScanning", dependencies: ["ScanningCore"]),
        .target(name: "SpaceLensScanning", dependencies: ["ScanningCore"]),
        .target(name: "CleaningCore", dependencies: ["ScanningCore"]),
        .target(name: "UninstallerScanning", dependencies: ["ScanningCore"]),
        .target(
            name: "ToolkitShims",
            path: "Sources/ToolkitShims",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("CoreServices")]
        ),
        .target(name: "ToolkitScanning", dependencies: ["ScanningCore", "CleaningCore", "ToolkitShims"]),
        .executableTarget(
            name: "ClearMyMac",
            dependencies: ["ScanningCore", "JunkScanning", "CleaningCore", "SpaceLensScanning", "UninstallerScanning", "ToolkitScanning"],
            path: "Sources/ClearMyMac"
        ),
        .testTarget(
            name: "CleaningCoreTests",
            dependencies: ["CleaningCore", "ScanningCore"]
        ),
        .testTarget(
            name: "JunkScanningTests",
            dependencies: ["JunkScanning", "ScanningCore"]
        ),
        .testTarget(
            name: "SpaceLensScanningTests",
            dependencies: ["SpaceLensScanning", "ScanningCore"]
        ),
        .testTarget(
            name: "UninstallerScanningTests",
            dependencies: ["UninstallerScanning", "ScanningCore", "CleaningCore"]
        ),
        .testTarget(
            name: "ToolkitScanningTests",
            dependencies: ["ToolkitScanning", "JunkScanning", "ScanningCore", "CleaningCore"]
        )
    ]
)
