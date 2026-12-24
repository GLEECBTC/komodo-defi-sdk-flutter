// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "komodo_device_vault",
    platforms: [
        .iOS("15.0"),
        .macOS("12.0"),
    ],
    products: [
        .library(name: "komodo-device-vault", targets: ["komodo_device_vault"]),
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
    ],
    targets: [
        .target(
            name: "komodo_device_vault",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
            ]
        ),
    ]
)
