// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nib",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "NibDriver", targets: ["NibDriver"]),
        .library(name: "NibInk", targets: ["NibInk"]),
        .library(name: "NibNotebook", targets: ["NibNotebook"]),
        .executable(name: "nibd", targets: ["nibd"]),
        .executable(name: "NibApp", targets: ["NibApp"]),
    ],
    targets: [
        .target(name: "NibDriver"),
        .target(name: "NibInk"),
        .target(name: "NibNotebook", dependencies: ["NibInk"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "nibd", dependencies: ["NibDriver"]),
        .executableTarget(name: "NibApp", dependencies: ["NibDriver", "NibInk", "NibNotebook"]),
        .testTarget(name: "NibDriverTests", dependencies: ["NibDriver", "NibInk", "NibNotebook"]),
    ]
)
