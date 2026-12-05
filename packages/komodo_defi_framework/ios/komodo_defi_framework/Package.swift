// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "komodo_defi_framework",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "komodo-defi-framework", targets: ["komodo_defi_framework"]),
    ],
    targets: [
        .binaryTarget(name: "KdfIOS", path: "KdfIOS.xcframework"),
        .target(
            name: "komodo_defi_framework",
            dependencies: ["KdfIOS"],
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedLibrary("c++"),
                .linkedLibrary("resolv"),
            ]
        ),
    ]
)
