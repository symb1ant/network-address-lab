// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Everything that can be wrong with what the user typed or with a saved plan. Each case has a
/// message written for the user.
public enum PlanError: Error, Hashable, Sendable, LocalizedError {
    case invalidAddress(String)
    case invalidMAC(String)
    case invalidSubnet(String)
    case unsupportedPrefix(Int)
    case notNetworkAddress(given: String, suggestion: String)
    case addressOutsideSubnet(IPv4Address, Subnet)
    case rangeOutsideSubnet(Subnet)
    case rangeReversed(first: IPv4Address, last: IPv4Address)
    case rangeIncomplete
    case emptyName
    case noAddressOrMAC
    case addressTaken(IPv4Address, by: String)
    case macTaken(MACAddress, by: String)
    case devicesOutsideSubnet(names: [String], Subnet)
    case unknownDevice
    case unsupportedFileVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress(let text):
            "“\(text)” isn’t an IPv4 address. Use four numbers from 0 to 255, such as 192.0.2.10."
        case .invalidMAC(let text):
            "“\(text)” isn’t a MAC address. Use six pairs of hex digits, such as 00:00:5e:00:53:01."
        case .invalidSubnet(let text):
            "“\(text)” isn’t a network. Use the form 192.0.2.0/24."
        case .unsupportedPrefix(let length):
            "Only /24 networks are supported in this version, not /\(length)."
        case .notNetworkAddress(let given, let suggestion):
            "\(given) isn’t the start of a network. Did you mean \(suggestion)?"
        case .addressOutsideSubnet(let address, let subnet):
            "\(address) isn’t a host address in \(subnet). Use .1 to .254."
        case .rangeOutsideSubnet(let subnet):
            "The DHCP range must be inside \(subnet), from .1 to .254."
        case .rangeReversed(let first, let last):
            "The DHCP range starts at \(first), after its end at \(last)."
        case .rangeIncomplete:
            "Fill in both ends of the DHCP range, or leave both empty if you don’t know it yet."
        case .emptyName:
            "Give the device a name."
        case .noAddressOrMAC:
            "Give the device an address, a MAC address, or both."
        case .addressTaken(let address, let name):
            "\(address) is already used by \(name)."
        case .macTaken(let mac, let name):
            "\(mac) is already used by \(name)."
        case .devicesOutsideSubnet(let names, let subnet):
            "These devices have addresses outside \(subnet): \(names.joined(separator: ", ")). "
                + "Change or remove their addresses first."
        case .unknownDevice:
            "That device is no longer on the list."
        case .unsupportedFileVersion(let version):
            "The saved list is from a newer version of Network Address Lab (format \(version))."
        }
    }
}
