// swift-tools-version: 6.0
import PackageDescription

// Dependencies point inward only: Daykeep (app) -> DaykeepServices -> DaykeepDomain.
let package = Package(
    name: "Daykeep",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DaykeepDomain"),
        .target(name: "DaykeepServices", dependencies: ["DaykeepDomain"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Daykeep", dependencies: ["DaykeepServices", "DaykeepDomain"]),
        .testTarget(name: "DaykeepDomainTests", dependencies: ["DaykeepDomain"]),
        .testTarget(name: "DaykeepServicesTests", dependencies: ["DaykeepServices"]),
        .testTarget(name: "DaykeepTests", dependencies: ["Daykeep"]),
    ]
)
