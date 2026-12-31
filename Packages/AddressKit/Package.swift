// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

let package = Package(
    name: "AddressKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AddressKit", targets: ["AddressKit"]),
    ],
    targets: [
        .target(name: "AddressKit"),
        .testTarget(name: "AddressKitTests", dependencies: ["AddressKit"]),
    ]
)
