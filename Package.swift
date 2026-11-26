// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MOB4CPA",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MOB4CPA", targets: ["MOB4CPA"])],
    targets: [
        .target(name: "PersonalCore", resources: [.process("Resources")], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "MOB4CPA", dependencies: ["PersonalCore"]),
        .executableTarget(name: "PersonalCoreChecks", dependencies: ["PersonalCore"], path: "Tests/PersonalCoreTests"),
    ])
