// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Engine",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "EngineCore", targets: ["EngineCore"]),
        .library(name: "EngineMetal", targets: ["EngineMetal"]),
        .library(name: "EngineMac", targets: ["EngineMac"]),
        .library(name: "Engine", type: .static, targets: ["EngineCore", "EngineMetal", "EngineMac"]),
    ],
    targets: [
        .target(name: "EngineCore"),
        .target(name: "EngineMetal"),
        .target(name: "EngineMac"),
    ],
    swiftLanguageModes: [.v5]
)
