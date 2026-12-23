// swift-tools-version: 6.0
import PackageDescription

// Dependencies point inward only: Daykeep (app) -> DaykeepServices -> DaykeepDomain.
let package = Package(
    name: "Daykeep",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DaykeepDomain"),
        .testTarget(name: "DaykeepDomainTests", dependencies: ["DaykeepDomain"]),
    ]
)
