// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DisparoCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "DisparoCore", targets: ["DisparoCore"])],
    targets: [
        .target(name: "DisparoCore"),
        .testTarget(name: "DisparoCoreTests", dependencies: ["DisparoCore"]),
    ]
)
