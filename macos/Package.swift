// swift-tools-version: 6.2

import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let rustReleaseDir = URL(fileURLWithPath: packageDir)
    .deletingLastPathComponent()
    .appendingPathComponent("target/release")
    .path

let rustStaticLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-L\(rustReleaseDir)", "-lprism_ffi"]),
    .linkedFramework("AppKit"),
    .linkedFramework("Foundation"),
    .linkedFramework("CoreGraphics"),
    .linkedFramework("CoreFoundation"),
    .linkedFramework("Security"),
    .linkedFramework("SystemConfiguration"),
    .linkedFramework("IOKit"),
    .linkedFramework("UserNotifications"),
    .linkedLibrary("objc"),
    .linkedLibrary("c++"),
    .linkedLibrary("iconv"),
    .linkedLibrary("sqlite3"),
]

let package = Package(
    name: "PrismMac",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .executable(name: "prism", targets: ["PrismMacApp"]),
        .library(name: "PrismWire", targets: ["PrismWire"]),
        .library(name: "PrismDesign", targets: ["PrismDesign"]),
        .library(name: "PrismCoreBridge", targets: ["PrismCoreBridge"]),
    ],
    targets: [
        .target(
            name: "CPrismFFI",
            path: "Sources/CPrismFFI",
            publicHeadersPath: "include"
        ),
        .target(
            name: "PrismWire",
            path: "Sources/PrismWire"
        ),
        .target(
            name: "PrismCoreBridge",
            dependencies: [
                "CPrismFFI",
                "PrismWire",
            ],
            path: "Sources/PrismCoreBridge",
            linkerSettings: rustStaticLinkerSettings
        ),
        .target(
            name: "PrismDesign",
            dependencies: [
                "PrismWire",
            ],
            path: "Sources/PrismDesign"
        ),
        .executableTarget(
            name: "PrismMacApp",
            dependencies: [
                "PrismWire",
                "PrismCoreBridge",
                "PrismDesign",
            ],
            path: "App",
            linkerSettings: rustStaticLinkerSettings
        ),
        .testTarget(
            name: "PrismWireTests",
            dependencies: [
                "PrismWire",
            ],
            path: "Tests/PrismWireTests"
        ),
    ]
)
