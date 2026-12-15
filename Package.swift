// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DrePilot",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrePilot", targets: ["DrePilot"])],
    targets: [
        .target(name: "ThermalCore"),
        .executableTarget(name: "DrePilot", dependencies: ["ThermalCore"]),
        .testTarget(name: "ThermalCoreTests", dependencies: ["ThermalCore", "DrePilot"])
    ]
)
