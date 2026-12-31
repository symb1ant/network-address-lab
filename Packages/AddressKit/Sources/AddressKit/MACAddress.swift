// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A MAC address, always shown and saved lowercase with colons: 00:00:5e:00:53:01.
public struct MACAddress: Hashable, Comparable, Sendable, CustomStringConvertible, Codable {
    public let bytes: [UInt8]

    /// Accepts colons or dashes (with or without leading zeros, as macOS `arp` prints them), Cisco
    /// dots (0000.5e00.5301), or twelve hex digits with no separators, in any case.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let groups: [Substring]
        if trimmed.contains(":") || trimmed.contains("-") {
            groups = trimmed.split(separator: /[:-]/, omittingEmptySubsequences: false)
            guard groups.count == 6, groups.allSatisfy({ (1...2).contains($0.count) }) else { return nil }
        } else if trimmed.contains(".") {
            let quads = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard quads.count == 3, quads.allSatisfy({ $0.count == 4 }) else { return nil }
            groups = Self.pairs(quads.joined())
        } else {
            guard trimmed.count == 12 else { return nil }
            groups = Self.pairs(trimmed)
        }
        var bytes: [UInt8] = []
        for group in groups {
            guard group.allSatisfy(\.isHexDigit), let byte = UInt8(group, radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.bytes = bytes
    }

    public init?(bytes: [UInt8]) {
        guard bytes.count == 6 else { return nil }
        self.bytes = bytes
    }

    /// Set on private ("random") addresses that phones and computers make up for each network.
    /// They can change, so a device using one may need linking again.
    public var isLocallyAdministered: Bool { bytes[0] & 0x02 != 0 }

    /// False for all zeros, broadcast and multicast, which never belong to one device.
    public var isUnicastDevice: Bool {
        bytes[0] & 0x01 == 0 && bytes.contains { $0 != 0 }
    }

    private static func pairs(_ text: String) -> [Substring] {
        let text = Substring(text)
        return stride(from: 0, to: text.count, by: 2).map { offset in
            let start = text.index(text.startIndex, offsetBy: offset)
            return text[start..<text.index(start, offsetBy: 2)]
        }
    }

    public var description: String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    public static func < (lhs: MACAddress, rhs: MACAddress) -> Bool {
        lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let mac = MACAddress(text) else { throw PlanError.invalidMAC(text) }
        self = mac
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
