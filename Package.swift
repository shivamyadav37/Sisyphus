// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Sisyphus", platforms: [.macOS(.v14)], targets: [
    .target(name: "ArchiveReader", linkerSettings: [.linkedLibrary("archive")]),
    .executableTarget(name: "Sisyphus", dependencies: ["ArchiveReader"]),
    .testTarget(name: "SisyphusTests", dependencies: ["Sisyphus"])
])
