// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrivePrep",
    platforms: [.macOS("26.0")],
    targets: [
        // Everything that reads or changes a drive. The only place allowed to erase.
        .target(name: "PrepKit", path: "Packages/PrepKit/Sources"),
        .testTarget(name: "PrepKitTests", dependencies: ["PrepKit"], path: "Packages/PrepKit/Tests"),
        // The window.
        .executableTarget(name: "DrivePrep", dependencies: ["PrepKit"], path: "DrivePrep/Sources"),
        .testTarget(name: "DrivePrepTests", dependencies: ["DrivePrep", "PrepKit"], path: "DrivePrep/Tests"),
    ],
    swiftLanguageModes: [.v5]
)
