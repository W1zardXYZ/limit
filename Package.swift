// swift-tools-version: 6.2
import PackageDescription

// The sync server. It compiles the iPhone app's own rule and Gatekeeper code, so every device decides alike.
let package = Package(
    name: "limit-server",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "limit-server",
            dependencies: [.product(name: "Hummingbird", package: "hummingbird"), .product(name: "Crypto", package: "swift-crypto")],
            path: ".",
            exclude: ["Mac"],
            sources: ["Server", "Shared/Model.swift", "Shared/Gate.swift", "Shared/Change.swift", "Shared/Storage.swift", "Shared/AppCatalog.swift", "Gatekeeper"]),
    ]
)
