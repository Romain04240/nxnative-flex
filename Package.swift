// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NXNativeFlex",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Flex"),
        .testTarget(name: "FlexTests", dependencies: ["Flex"])
    ]
)
