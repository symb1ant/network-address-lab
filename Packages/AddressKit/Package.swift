// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

let package = Package(
    name: "AddressKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AddressKit", targets: ["AddressKit"]),
        .library(name: "AddressScan", targets: ["AddressScan"]),
    ],
    targets: [
        // Address logic only: no networking, no UI.
        .target(name: "AddressKit"),
        // Talks to the network: sends probes and reads the ARP table.
        .target(
            name: "AddressScan",
            dependencies: ["AddressKit"],
            linkerSettings: [.linkedFramework("SystemConfiguration")]
        ),
        .testTarget(name: "AddressKitTests", dependencies: ["AddressKit"]),
        .testTarget(name: "AddressScanTests", dependencies: ["AddressScan", "AddressKit"]),
    ]
)
