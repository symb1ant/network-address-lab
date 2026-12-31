// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Something on the list that doesn't fit the network. Each names the device and address concerned.
public enum AddressWarning: Hashable, Sendable, Identifiable {
    /// A listed device's address is inside the DHCP range, so the router may hand it to something
    /// else. Not raised for a device marked as reserved in the router.
    case inDHCPRange(Device, IPv4Address)
    /// The device's listed address answered with a different MAC: something else is using it.
    case wrongMAC(Device, IPv4Address, answered: MACAddress)
    /// The device's MAC answered, but only at other addresses: it has moved.
    case moved(Device, from: IPv4Address, to: [IPv4Address])

    public var device: Device {
        switch self {
        case .inDHCPRange(let device, _), .wrongMAC(let device, _, _), .moved(let device, _, _): device
        }
    }

    /// The listed address the warning is about.
    public var address: IPv4Address {
        switch self {
        case .inDHCPRange(_, let address), .wrongMAC(_, let address, _), .moved(_, let address, _): address
        }
    }

    public var id: String {
        switch self {
        case .inDHCPRange(let device, _): "range-\(device.id)"
        case .wrongMAC(let device, _, _): "mac-\(device.id)"
        case .moved(let device, _, _): "moved-\(device.id)"
        }
    }

    public var title: String {
        switch self {
        case .inDHCPRange: "Inside the DHCP range"
        case .wrongMAC: "Another device has this address"
        case .moved: "Device has moved"
        }
    }

    public var message: String {
        switch self {
        case .inDHCPRange(let device, let address):
            "\(device.name) is listed at \(address), inside the DHCP range. The router may give that address to another device."
        case .wrongMAC(let device, let address, let answered):
            "\(device.name) is listed at \(address), but \(address) answered as \(answered), not \(device.mac?.description ?? "its MAC address")."
        case .moved(let device, let from, let to):
            "\(device.name) is listed at \(from), but answered at \(to.map(\.description).joined(separator: ", ")) instead."
        }
    }
}

extension AddressMap {
    /// Every warning, by listed address, then in the order the enum lists them. The DHCP warning
    /// needs no scan, but needs the range; the other two need a scan.
    public var warnings: [AddressWarning] {
        var warnings: [AddressWarning] = []
        for device in plan.sortedDevices {
            guard let address = device.address else { continue }
            if plan.isInDHCPRange(address), !device.reservedInRouter {
                warnings.append(.inDHCPRange(device, address))
            }
            guard scan != nil, let mac = device.mac else { continue }
            if let answered = answering(address), answered != mac {
                warnings.append(.wrongMAC(device, address, answered: answered))
            }
            if case .elsewhere(let addresses) = sighting(of: device), !addresses.contains(address) {
                warnings.append(.moved(device, from: address, to: addresses))
            }
        }
        return warnings
    }

    public func warnings(for device: Device) -> [AddressWarning] {
        warnings.filter { $0.device.id == device.id }
    }

    public func warnings(at address: IPv4Address) -> [AddressWarning] {
        warnings.filter { $0.address == address }
    }
}
