// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A /24 network, such as 192.0.2.0/24, with hosts .1 to .254. Version 1 supports /24 only.
/// Saved as its text, such as "192.0.2.0/24".
public struct Subnet: Hashable, Sendable, CustomStringConvertible, Codable {
    public static let prefixLength = 24
    /// The host numbers a /24 network can give out: not the network (.0) or broadcast (.255).
    public static let hostNumbers: ClosedRange<Int> = 1...254

    /// The network address, whose last part is 0.
    public let network: IPv4Address

    /// Parses "192.0.2.0/24". A bare "192.0.2.0" is taken as /24.
    public init(_ text: String) throws(PlanError) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let pieces = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count), let address = IPv4Address(String(pieces[0])) else {
            throw .invalidSubnet(trimmed)
        }
        if pieces.count == 2 {
            guard let length = Int(pieces[1]), (0...32).contains(length) else { throw .invalidSubnet(trimmed) }
            guard length == Self.prefixLength else { throw .unsupportedPrefix(length) }
        }
        let network = IPv4Address(value: address.value & 0xFFFF_FF00)
        guard network == address else {
            throw .notNetworkAddress(given: trimmed, suggestion: "\(network)/\(Self.prefixLength)")
        }
        self.network = network
    }

    /// The /24 network an address is in, such as 192.0.2.0/24 for 192.0.2.20.
    public init(containing address: IPv4Address) {
        network = IPv4Address(value: address.value & 0xFFFF_FF00)
    }

    public var description: String { "\(network)/\(Self.prefixLength)" }

    /// "192.0.2." for 192.0.2.0/24: the part every host shares.
    public var hostPrefix: String {
        network.octets.prefix(3).map(String.init).joined(separator: ".") + "."
    }

    public func contains(_ address: IPv4Address) -> Bool {
        address.value & 0xFFFF_FF00 == network.value
    }

    /// The last part of a host address in this network, or nil if the address is outside it or is
    /// the network or broadcast address.
    public func hostNumber(of address: IPv4Address) -> Int? {
        guard contains(address) else { return nil }
        let number = Int(address.value & 0xFF)
        return Self.hostNumbers.contains(number) ? number : nil
    }

    public func host(_ number: Int) -> IPv4Address {
        precondition(Self.hostNumbers.contains(number), "host number \(number) is outside .1 to .254")
        return IPv4Address(value: network.value | UInt32(number))
    }

    /// Every host address, .1 to .254, in order.
    public var hosts: [IPv4Address] {
        Self.hostNumbers.map(host)
    }

    /// Reads a host address typed in full ("192.0.2.10") or as just its last part ("10").
    public func parseHost(_ text: String) throws(PlanError) -> IPv4Address {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let number = Int(trimmed), trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) {
            guard Self.hostNumbers.contains(number) else { throw .invalidAddress(trimmed) }
            return host(number)
        }
        guard let address = IPv4Address(trimmed) else { throw .invalidAddress(trimmed) }
        guard hostNumber(of: address) != nil else { throw .addressOutsideSubnet(address, self) }
        return address
    }

    public init(from decoder: any Decoder) throws {
        try self.init(decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
