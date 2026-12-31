// swift-tools-version:5.9
// Only for running the tests of Core without a Mac: swift test
import PackageDescription
let package = Package(name: "ShootingDiary", targets: [
    .target(name: "ShootingDiary", path: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["ShootingDiary"], path: "Tests", exclude: ["ScreenTests.swift", "FolderTests.swift"]),
])
