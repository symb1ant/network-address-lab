// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What answered at an address the user has listed.
public enum Presence: Hashable, Sendable {
    case notScanned
    case answering(MACAddress)
    case silent
}

/// What one host address is used for, from the user's list and the last scan together.
public enum HostStatus: Hashable, Sendable {
    /// On the user's list at this address. Listed beats everything else, even the DHCP range.
    case listed(Device, Presence)
    /// Not listed at this address, but a listed device's MAC answered here.
    case seen(Device)
    /// A MAC that isn't on the list answered here. Inside the DHCP range that is how DHCP works,
    /// so it is shown as part of the range, marked as answering.
    case unknown(MACAddress, inDHCPRange: Bool)
    /// In the DHCP range, and nothing answered (or no scan has run).
    case dhcpRange
    /// Not listed, not in the DHCP range, and not answering. Without a scan, only the first two.
    case free
    /// Not listed and not answering, but the DHCP range isn't known, so the router might give this
    /// address out: it is never called free.
    case maybeInDHCPRange
}

/// Where a listed device was found in the last scan.
public enum DeviceSighting: Hashable, Sendable {
    case notScanned
    /// Its MAC didn't answer; or, with no MAC on the list, nothing answered at its address.
    case notSeen
    /// Its MAC answered at its listed address.
    case atListedAddress
    /// Its MAC answered, but not (only) at its listed address.
    case elsewhere([IPv4Address])
    /// It has no MAC on the list, and something answered at its address with this MAC.
    case addressAnswering(MACAddress)
}

/// The user's plan seen through the last scan. A scan of a different network is ignored.
public struct AddressMap: Sendable {
    public let plan: NetworkPlan
    /// The scan in use: nil if there is none, or if it was of another network.
    public let scan: ScanResult?
    private let macAt: [IPv4Address: MACAddress]
    private let addressesOf: [MACAddress: [IPv4Address]]
    private let deviceWith: [MACAddress: Device]

    public init(plan: NetworkPlan, scan: ScanResult?) {
        self.plan = plan
        let scan = scan?.subnet == plan.subnet ? scan : nil
        self.scan = scan
        let sightings = scan?.sightings ?? []
        macAt = Dictionary(sightings.map { ($0.address, $0.mac) }, uniquingKeysWith: { first, _ in first })
        addressesOf = Dictionary(grouping: sightings, by: \.mac).mapValues { $0.map(\.address) }
        deviceWith = Dictionary(plan.devices.compactMap { device in device.mac.map { ($0, device) } },
                                uniquingKeysWith: { first, _ in first })
    }

    /// The MAC that answered at this address in the last scan.
    public func answering(_ address: IPv4Address) -> MACAddress? {
        macAt[address]
    }

    public func status(of address: IPv4Address) -> HostStatus {
        if let device = plan.device(at: address) {
            let presence: Presence = if scan == nil { .notScanned } else { macAt[address].map { .answering($0) } ?? .silent }
            return .listed(device, presence)
        }
        let inRange = plan.isInDHCPRange(address)
        if let mac = macAt[address] {
            if let device = deviceWith[mac] { return .seen(device) }
            return .unknown(mac, inDHCPRange: inRange)
        }
        guard plan.dhcpRange != nil else { return .maybeInDHCPRange }
        return inRange ? .dhcpRange : .free
    }

    /// The lowest free host address, or nil if none is left. Always nil while the DHCP range isn't known.
    public var nextFree: IPv4Address? {
        guard plan.dhcpRange != nil else { return nil }
        return plan.subnet.hosts.first { status(of: $0) == .free }
    }

    public func sighting(of device: Device) -> DeviceSighting {
        guard scan != nil else { return .notScanned }
        guard let mac = device.mac else {
            guard let address = device.address, let answered = macAt[address] else { return .notSeen }
            return .addressAnswering(answered)
        }
        let addresses = addressesOf[mac] ?? []
        if addresses.isEmpty { return .notSeen }
        if let address = device.address, addresses == [address] { return .atListedAddress }
        return .elsewhere(addresses)
    }

    /// Answering MACs that aren't on the list, by address.
    public var unknownSightings: [Sighting] {
        (scan?.sightings ?? []).filter { deviceWith[$0.mac] == nil && plan.device(at: $0.address) == nil }
    }
}
