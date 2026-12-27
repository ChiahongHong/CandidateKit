// swift-tools-version: 6.2

import PackageDescription

// A package of its own, so that the input method and the CandidateKit tests never build it.
let package = Package(
    name: "CandidateKitBenchmark",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(path: "..")
    ],
    targets: [
        .executableTarget(
            name: "CandidateKitBenchmark",
            dependencies: [.product(name: "CandidateKit", package: "CandidateKit")]
        )
    ]
)
