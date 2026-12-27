// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ToDock",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")],
    targets: [.executableTarget(
        name: "ToDock", dependencies: [.product(name: "Sparkle", package: "Sparkle")], path: "Sources/ToDock",
        linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])])]
)
