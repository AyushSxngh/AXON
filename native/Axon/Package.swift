// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Axon", platforms: [.macOS(.v14)], products: [.executable(name: "Axon", targets: ["Axon"])], targets: [.executableTarget(name: "Axon"), .testTarget(name: "AxonTests", dependencies: ["Axon"])])
