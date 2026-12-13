// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoolRest",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CoolRest", targets: ["CoolRest"])
    ],
    targets: [
        .executableTarget(
            name: "CoolRest",
            path: "Sources/CoolRest",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "CoolRestTests",
            dependencies: ["CoolRest"],
            path: "Tests/CoolRestTests"
        )
    ]
)
