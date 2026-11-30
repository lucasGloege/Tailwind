// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FlightKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FlightKit", targets: ["FlightKit"]),
        .executable(name: "tailwind-cli", targets: ["TailwindCLI"]),
    ],
    targets: [
        .target(
            name: "FlightKit",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "TailwindCLI",
            dependencies: ["FlightKit"]
        ),
        .testTarget(
            name: "FlightKitTests",
            dependencies: ["FlightKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
