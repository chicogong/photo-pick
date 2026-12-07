// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "PhotoPickCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "PhotoPickCore", targets: ["PhotoPickCore"])],
    targets: [
        .target(name: "PhotoPickCore"),
        .testTarget(name: "PhotoPickCoreTests", dependencies: ["PhotoPickCore"])
    ]
)
