// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "StarkfinKit",
    platforms: [
        .tvOS("26.1"),
        .iOS("18.6"),
        .macOS(.v15),
    ],
    products: [
        .library(name: "StarkfinKit", targets: ["StarkfinKit"]),
        .library(name: "StarkfinCast", targets: ["StarkfinCast"]),
    ],
    targets: [
        // AvatarUploads: the exact bytes uploaded as a server picture, copied unchanged (NER-1080).
        .target(name: "StarkfinKit", resources: [.copy("AvatarUploads")]),
        .testTarget(name: "StarkfinKitTests", dependencies: ["StarkfinKit"], resources: [.copy("Fixtures")]),
        .target(name: "StarkfinCast"),
        .testTarget(name: "StarkfinCastTests", dependencies: ["StarkfinCast"]),
    ]
)
