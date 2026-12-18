// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-numbers-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "NumbersMCPCore"),
        .executableTarget(
            name: "apple-numbers-mcp",
            dependencies: ["NumbersMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "NumbersMCPCoreTests", dependencies: ["NumbersMCPCore"]),
    ]
)
