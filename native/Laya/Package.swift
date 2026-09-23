// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Laya", platforms: [.macOS(.v14)], products: [.executable(name: "Laya", targets: ["Laya"])], targets: [.executableTarget(name: "Laya"), .testTarget(name: "LayaTests", dependencies: ["Laya"])])
