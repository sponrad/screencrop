// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ScreenCrop",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ScreenCrop",
            linkerSettings: [
                .linkedFramework("Carbon"),
            ]
        ),
    ]
)
