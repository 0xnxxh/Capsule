// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Hostlight",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "HostlightCore", targets: ["HostlightCore"]),
        .executable(name: "Hostlight", targets: ["HostlightApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/orlandos-nl/Citadel.git", exact: "0.12.1"),
        .package(url: "https://github.com/Wellz26/swift-nio-ssh.git", exact: "0.3.6"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.12.3"),
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.11.0")
    ],
    targets: [
        .target(
            name: "HostlightCore",
            dependencies: [
                "Citadel",
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "Sodium", package: "swift-sodium"),
                .product(name: "Clibsodium", package: "swift-sodium")
            ]
        ),
        .executableTarget(
            name: "HostlightApp",
            dependencies: ["HostlightCore"]
        ),
        .testTarget(
            name: "HostlightCoreTests",
            dependencies: ["HostlightCore"]
        )
    ]
)
