// swift-tools-version: 6.0
import PackageDescription

let package = Package(
	name: "KitGripCore",
	platforms: [.macOS(.v14)],
	products: [
		.library(name: "KitGripCore", targets: ["KitGripCore"]),
		.executable(name: "kitgrip", targets: ["KitGripCommand"]),
	],
	targets: [
		.target(name: "KitGripCore"),
		.executableTarget(name: "KitGripCommand", dependencies: ["KitGripCore"]),
		.testTarget(name: "KitGripCoreTests", dependencies: ["KitGripCore", "KitGripCommand"]),
	]
)
