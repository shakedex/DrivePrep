// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrivePrep",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Updates. An exact version, because it replaces the app on people's Macs.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        // Everything that reads or changes a drive. The only place allowed to erase.
        .target(name: "PrepKit", path: "Packages/PrepKit/Sources"),
        .testTarget(name: "PrepKitTests", dependencies: ["PrepKit"], path: "Packages/PrepKit/Tests"),
        // The window.
        .executableTarget(name: "DrivePrep",
                          dependencies: ["PrepKit", .product(name: "Sparkle", package: "Sparkle")],
                          path: "DrivePrep/Sources",
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "DrivePrepTests", dependencies: ["DrivePrep", "PrepKit"], path: "DrivePrep/Tests"),
    ],
    swiftLanguageModes: [.v5]
)
