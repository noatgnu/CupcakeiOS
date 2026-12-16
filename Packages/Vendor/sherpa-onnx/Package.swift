// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "sherpa-onnx",
    platforms: [
        .iOS(.v15),
        .macOS(.v10_15),
    ],
    products: [
        .library(name: "sherpa-onnx", targets: ["SherpaOnnx"]),
    ],
    dependencies: [
        .package(path: "../onnxruntime-libs"),
    ],
    targets: [
        .binaryTarget(
            name: "SherpaOnnxMacOS",
            url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.3-macos-static.xcframework.zip",
            checksum: "f54fb8f2dc19a655e7043fc9f1b260cd4b7e9fd7eceb0136310653ae459a015f"
        ),
        .binaryTarget(
            name: "SherpaOnnxIOS",
            url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.3-ios-static.xcframework.zip",
            checksum: "36603efc0908a18a3b4b5ec1a81a15accddbe9948720bf4d931ee14506f42481"
        ),
        .target(
            name: "SherpaOnnx",
            dependencies: [
                .product(name: "onnxruntime-macos", package: "onnxruntime-libs", condition: .when(platforms: [.macOS])),
                .product(name: "onnxruntime-ios", package: "onnxruntime-libs", condition: .when(platforms: [.iOS])),
                .target(name: "SherpaOnnxMacOS", condition: .when(platforms: [.macOS])),
                .target(name: "SherpaOnnxIOS", condition: .when(platforms: [.iOS])),
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
            ]
        ),
    ]
)
