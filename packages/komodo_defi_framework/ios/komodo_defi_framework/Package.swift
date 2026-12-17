// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "komodo_defi_framework",
    platforms: [.iOS(.v15)],
    products: [
        // Dynamic, so the framework keeps exporting KDF's functions. Dart looks
        // them up by name at run time, and archiving an app strips the exports
        // of the app executable, which a static product is linked into.
        .library(
            name: "komodo-defi-framework",
            type: .dynamic,
            targets: ["komodo_defi_framework"]
        ),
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
