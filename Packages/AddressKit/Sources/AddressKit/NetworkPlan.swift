// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A device on the user's own list. Names are the user's and are tied to the MAC address; the
/// address is optional, and so is the MAC, but a device has at least one of them.
public struct Device: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var address: IPv4Address?
    public var mac: MACAddress?
    public var notes: String
    /// The router has been set to always give this device its address (a DHCP reservation), so
    /// being inside the DHCP range is expected rather than a problem.
    public var reservedInRouter: Bool

    public init(id: UUID = UUID(), name: String, address: IPv4Address? = nil, mac: MACAddress? = nil,
                notes: String = "", reservedInRouter: Bool = false) {
        self.id = id
        self.name = name
        self.address = address
        self.mac = mac
        self.notes = notes
        self.reservedInRouter = reservedInRouter
    }

    private enum CodingKeys: String, CodingKey { case id, name, address, mac, notes, reservedInRouter }

    // Written out so that lists saved before `reservedInRouter` existed still load.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        address = try container.decodeIfPresent(IPv4Address.self, forKey: .address)
        mac = try container.decodeIfPresent(MACAddress.self, forKey: .mac)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        reservedInRouter = try container.decodeIfPresent(Bool.self, forKey: .reservedInRouter) ?? false
    }
}

/// The addresses the router hands out by itself, typed in by the user. Both ends are included.
public struct DHCPRange: Hashable, Sendable, Codable {
    public let first: IPv4Address
    public let last: IPv4Address

    public init(first: IPv4Address, last: IPv4Address) {
        self.first = first
        self.last = last
    }

    public func contains(_ address: IPv4Address) -> Bool {
        first <= address && address <= last
    }
}

/// The network, its DHCP range and the user's devices. Every change is checked, so a plan is always
/// valid: the range is inside the network, and no two devices share an address or a MAC.
public struct NetworkPlan: Hashable, Sendable, Codable {
    public private(set) var subnet: Subnet
    /// Nil until the user knows it: a Mac can't find out the router's DHCP range. Without it, no
    /// address can be called free, because the router might give any of them out.
    public private(set) var dhcpRange: DHCPRange?
    public private(set) var devices: [Device]

    public init(subnet: Subnet, dhcpRange: DHCPRange?, devices: [Device] = []) throws(PlanError) {
        try Self.check(dhcpRange, in: subnet)
        self.subnet = subnet
        self.dhcpRange = dhcpRange
        self.devices = []
        for device in devices { try add(device) }
    }

    private static func check(_ range: DHCPRange?, in subnet: Subnet) throws(PlanError) {
        guard let range else { return }
        guard subnet.hostNumber(of: range.first) != nil, subnet.hostNumber(of: range.last) != nil else {
            throw .rangeOutsideSubnet(subnet)
        }
        guard range.first <= range.last else { throw .rangeReversed(first: range.first, last: range.last) }
    }

    /// Changes the network or the range. Refused if a device's address would fall outside the network.
    /// Reserved marks are kept as they are, even with no range.
    public mutating func setNetwork(subnet: Subnet, dhcpRange: DHCPRange?) throws(PlanError) {
        try Self.check(dhcpRange, in: subnet)
        let outside = devices.filter { device in
            device.address.map { subnet.hostNumber(of: $0) == nil } ?? false
        }
        guard outside.isEmpty else { throw .devicesOutsideSubnet(names: outside.map(\.name), subnet) }
        self.subnet = subnet
        self.dhcpRange = dhcpRange
    }

    /// Everything that stops this device being added, or saved over the device with the same id.
    /// Empty means it can be saved.
    public func problems(with device: Device) -> [PlanError] {
        var problems: [PlanError] = []
        if device.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append(.emptyName) }
        if device.address == nil && device.mac == nil { problems.append(.noAddressOrMAC) }
        let others = devices.filter { $0.id != device.id }
        if let address = device.address {
            if subnet.hostNumber(of: address) == nil {
                problems.append(.addressOutsideSubnet(address, subnet))
            } else if let other = others.first(where: { $0.address == address }) {
                problems.append(.addressTaken(address, by: other.name))
            }
        }
        if let mac = device.mac, let other = others.first(where: { $0.mac == mac }) {
            problems.append(.macTaken(mac, by: other.name))
        }
        return problems
    }

    public mutating func add(_ device: Device) throws(PlanError) {
        if let problem = problems(with: device).first { throw problem }
        guard !devices.contains(where: { $0.id == device.id }) else { throw .unknownDevice }
        devices.append(Self.tidied(device))
    }

    public mutating func update(_ device: Device) throws(PlanError) {
        guard let index = devices.firstIndex(where: { $0.id == device.id }) else { throw .unknownDevice }
        if let problem = problems(with: device).first { throw problem }
        devices[index] = Self.tidied(device)
    }

    public mutating func removeDevice(id: Device.ID) {
        devices.removeAll { $0.id == id }
    }

    private static func tidied(_ device: Device) -> Device {
        var device = device
        device.name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return device
    }

    /// False when the range isn't known.
    public func isInDHCPRange(_ address: IPv4Address) -> Bool {
        dhcpRange?.contains(address) ?? false
    }

    /// Whether a device at `address` keeps a reserved mark of `reserved`. The mark only means
    /// something inside the range, so it is dropped for an address outside it; with no range, it
    /// can't be told, so the mark is kept as it is.
    public func keepsReservedMark(_ reserved: Bool, at address: IPv4Address?) -> Bool {
        guard let dhcpRange else { return reserved }
        return reserved && address.map(dhcpRange.contains) == true
    }

    public func device(at address: IPv4Address) -> Device? {
        devices.first { $0.address == address }
    }

    /// Devices by address, then those without one; each group by name.
    public var sortedDevices: [Device] {
        devices.sorted { lhs, rhs in
            switch (lhs.address, rhs.address) {
            case let (l?, r?) where l != r: l < r
            case (.some, nil): true
            case (nil, .some): false
            default: lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }

    // Decoding goes through the checking initialiser, so a hand-edited file can't break the rules.
    private enum CodingKeys: String, CodingKey { case subnet, dhcpRange, devices }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(subnet: container.decode(Subnet.self, forKey: .subnet),
                      dhcpRange: container.decodeIfPresent(DHCPRange.self, forKey: .dhcpRange),
                      devices: container.decode([Device].self, forKey: .devices))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(subnet, forKey: .subnet)
        try container.encodeIfPresent(dhcpRange, forKey: .dhcpRange)
        try container.encode(devices, forKey: .devices)
    }
}
