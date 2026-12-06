// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ledge",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "LedgeCore"),
        .executableTarget(
            name: "Ledge",
            dependencies: ["LedgeCore"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("Quartz"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "LedgeCoreTests", dependencies: ["LedgeCore"]),
    ]
)
