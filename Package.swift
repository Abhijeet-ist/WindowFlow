// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WindowFlow",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "WindowFlowCore",
            targets: ["WindowFlowCore"]
        ),
        .executable(
            name: "WindowFlow",
            targets: ["WindowFlowApp"]
        ),
        .executable(
            name: "windowflow-probe",
            targets: ["WindowFlowProbe"]
        )
    ],
    targets: [
        .target(
            name: "WindowFlowCore",
            dependencies: []
        ),
        .target(
            name: "WindowFlowMac",
            dependencies: ["WindowFlowCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "WindowFlowApp",
            dependencies: ["WindowFlowCore", "WindowFlowMac"]
        ),
        .executableTarget(
            name: "WindowFlowProbe",
            dependencies: ["WindowFlowCore", "WindowFlowMac"]
        ),
        .testTarget(
            name: "WindowFlowCoreTests",
            dependencies: ["WindowFlowCore"]
        )
    ]
)
