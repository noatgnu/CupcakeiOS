// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CupcakeKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
    ],
    products: [
        .library(name: "CupcakeModels", targets: ["CupcakeModels"]),
        .library(name: "CupcakeNetworking", targets: ["CupcakeNetworking"]),
        .library(name: "CupcakeAuth", targets: ["CupcakeAuth"]),
        .library(name: "CupcakeSync", targets: ["CupcakeSync"]),
        .library(name: "CupcakeOntology", targets: ["CupcakeOntology"]),
        .library(name: "CupcakeTranscription", targets: ["CupcakeTranscription"]),
        .library(name: "CupcakeWatchShared", targets: ["CupcakeWatchShared"]),
    ],
    dependencies: [
        .package(url: "https://github.com/yangzichao/argmax-oss-swift", revision: "9e59d8d39ab95a69b886584b74d811bff1789882"),
        .package(path: "../Vendor/sherpa-onnx"),
    ],
    targets: [
        // Foundation + SwiftData only. No networking, no UI.
        .target(name: "CupcakeModels"),

        // Pure DTOs + endpoint constants. No SwiftData, no UI.
        .target(name: "CupcakeNetworking"),

        // JWT bootstrap -> DeviceToken exchange, Keychain wrapper.
        .target(
            name: "CupcakeAuth",
            dependencies: ["CupcakeNetworking"]
        ),

        // Outbox engine, delta-sync, deletion-feed consumption, DTO<->@Model mapping.
        .target(
            name: "CupcakeSync",
            dependencies: ["CupcakeModels", "CupcakeNetworking", "CupcakeAuth"]
        ),

        // GitHub releases manifest fetch, per-table sqlite.gz import, SDRF column list.
        .target(
            name: "CupcakeOntology",
            dependencies: ["CupcakeModels"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),

        .target(
            name: "CBZip2",
            linkerSettings: [.linkedLibrary("bz2")]
        ),
        .target(
            name: "CupcakeTranscription",
            dependencies: [
                "CupcakeModels",
                "CupcakeWatchShared",
                "CBZip2",
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
                .product(name: "sherpa-onnx", package: "sherpa-onnx"),
            ],
            resources: [.copy("Resources/common-english-words.txt")]
        ),
        .target(name: "CupcakeWatchShared"),

        .testTarget(
            name: "CupcakeNetworkingTests",
            dependencies: ["CupcakeNetworking"]
        ),
        .testTarget(
            name: "CupcakeSyncTests",
            dependencies: ["CupcakeSync"]
        ),
        .testTarget(
            name: "CupcakeAuthTests",
            dependencies: ["CupcakeAuth"]
        ),
        .testTarget(
            name: "CupcakeOntologyTests",
            dependencies: ["CupcakeOntology", "CupcakeModels"]
        ),
        .testTarget(
            name: "CupcakeTranscriptionTests",
            dependencies: ["CupcakeTranscription"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "CupcakeWatchSharedTests",
            dependencies: ["CupcakeWatchShared"]
        ),
    ]
)
