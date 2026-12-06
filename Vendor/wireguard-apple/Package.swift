// swift-tools-version:6.0
//
// Copie locale de WireGuardKit (https://git.zx2c4.com/wireguard-apple, révision 2fec12a6,
// licence MIT, voir COPYING). Deux écarts avec l'original, imposés par Xcode 27 :
//  - plateformes minimales relevées (iOS 15 / macOS 12 ne sont plus acceptées par SwiftPM) ;
//  - `#include <sys/types.h>` ajouté dans WireGuardKitC.h (modules Clang explicites).

import PackageDescription

let package = Package(
    name: "WireGuardKit",
    platforms: [
        .macOS(.v14),
        .iOS(.v18)
    ],
    products: [
        .library(name: "WireGuardKit", targets: ["WireGuardKit"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "WireGuardKit",
            dependencies: ["WireGuardKitGo", "WireGuardKitC"]
        ),
        .target(
            name: "WireGuardKitC",
            dependencies: [],
            publicHeadersPath: "."
        ),
        .target(
            name: "WireGuardKitGo",
            dependencies: [],
            exclude: [
                "goruntime-boottime-over-monotonic.diff",
                "go.mod",
                "go.sum",
                "api-apple.go",
                "Makefile"
            ],
            publicHeadersPath: ".",
            linkerSettings: [.linkedLibrary("wg-go")]
        )
    ],
    swiftLanguageModes: [.v5]
)
