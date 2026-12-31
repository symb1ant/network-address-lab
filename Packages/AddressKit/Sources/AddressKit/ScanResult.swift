// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// One address that answered during a scan, with the MAC address it answered from.
public struct Sighting: Hashable, Sendable, Codable, Identifiable {
    public var id: IPv4Address { address }
    public let address: IPv4Address
    public let mac: MACAddress

    public init(address: IPv4Address, mac: MACAddress) {
        self.address = address
        self.mac = mac
    }
}

/// What happened to the probes a scan sent: one to each host but the Mac itself.
public struct ProbeCounts: Hashable, Sendable, Codable {
    public var attempted = 0
    public var sent = 0
    /// Failed with EHOSTUNREACH: what macOS returns when it blocks local network access.
    public var unreachable = 0
    public var otherFailures = 0

    public init(attempted: Int = 0, sent: Int = 0, unreachable: Int = 0, otherFailures: Int = 0) {
        self.attempted = attempted
        self.sent = sent
        self.unreachable = unreachable
        self.otherFailures = otherFailures
    }

    /// More than half the probes were refused as unreachable. macOS does this when the app hasn't
    /// been allowed on the local network; in testing it refused 252 of 253. Such a scan says nothing
    /// about which addresses are free.
    public var isBlocked: Bool {
        attempted > 0 && unreachable * 2 > attempted
    }
}

/// The outcome of one scan of a /24 network.
public struct ScanResult: Hashable, Sendable, Codable {
    public let date: Date
    public let subnet: Subnet
    /// The Mac's network connection that was used, such as en0.
    public let interface: String
    public let probes: ProbeCounts
    /// One per address, in address order. Includes the Mac itself.
    public let sightings: [Sighting]

    public init(date: Date, subnet: Subnet, interface: String, probes: ProbeCounts, sightings: [Sighting]) {
        self.date = date
        self.subnet = subnet
        self.interface = interface
        self.probes = probes
        var seen = Set<IPv4Address>()
        self.sightings = sightings
            .filter { subnet.hostNumber(of: $0.address) != nil && $0.mac.isUnicastDevice }
            .sorted { $0.address < $1.address }
            .filter { seen.insert($0.address).inserted }
    }

    public var isBlocked: Bool { probes.isBlocked }
}
