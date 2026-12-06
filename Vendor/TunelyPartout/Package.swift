// swift-tools-version: 6.0
// Dépendance OpenVPN : Partout (GPLv3), version figée.
// Le cœur natif (Zig/C, OpenSSL inclus) est le binaire publié avec la même version,
// vérifié par sa somme de contrôle SHA-256.

import PackageDescription

let package = Package(
    name: "TunelyPartout",
    platforms: [.iOS(.v18), .macOS("26.0")],
    products: [
        .library(name: "TunelyPartout", targets: ["TunelyPartout"]),
    ],
    dependencies: [
        .package(url: "https://github.com/partout-io/partout.git", exact: "0.176.3"),
    ],
    targets: [
        .target(
            name: "TunelyPartout",
            dependencies: [
                .product(name: "PartoutRuntime", package: "partout"),
                "PartoutNative",
            ]
        ),
        .binaryTarget(
            name: "PartoutNative",
            url: "https://github.com/partout-io/partout/releases/download/0.176.3/PartoutNative.xcframework.zip",
            checksum: "16546118c251b2284338fcb0b4a3530bd5ffab1a2dbf2463b68f99ab7ab6eeaa"
        ),
    ]
)
