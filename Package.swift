// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "SwipeCore", platforms: [.macOS(.v14), .iOS(.v17)], products: [.library(name: "SwipeCore", targets: ["SwipeCore"])], targets: [.target(name: "SwipeCore"), .testTarget(name: "SwipeCoreTests", dependencies: ["SwipeCore"])])
