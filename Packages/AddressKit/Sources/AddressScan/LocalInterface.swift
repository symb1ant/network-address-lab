// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Darwin
import SystemConfiguration

/// One of the Mac's own IPv4 network connections.
public struct LocalInterface: Hashable, Sendable {
    public let name: String
    public let index: UInt16
    public let address: IPv4Address
    public let prefixLength: Int
    /// The connection's own MAC, which the ARP table never lists.
    public let mac: MACAddress?

    /// "192.0.2.20 on en0", for messages.
    public var summary: String { "\(address) on \(name)" }

    /// Every connection that is up, can broadcast and isn't loopback, with the primary one first.
    public static func all() -> [LocalInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }

        var macs: [String: MACAddress] = [:]
        var found: [(name: String, address: UInt32, mask: UInt32)] = []
        var cursor = head
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let name = String(cString: entry.pointee.ifa_name)
            guard let socketAddress = entry.pointee.ifa_addr else { continue }
            let family = Int32(socketAddress.pointee.sa_family)
            if family == AF_LINK {
                socketAddress.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { link in
                    let nameLength = Int(link.pointee.sdl_nlen)
                    guard link.pointee.sdl_alen == 6 else { return }
                    let bytes = UnsafeRawPointer(link).advanced(by: 8 + nameLength)
                    macs[name] = MACAddress(bytes: Array(UnsafeRawBufferPointer(start: bytes, count: 6)))
                }
                continue
            }
            let flags = Int32(bitPattern: entry.pointee.ifa_flags)
            guard family == AF_INET,
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  flags & IFF_BROADCAST != 0, flags & IFF_LOOPBACK == 0,
                  let netmask = entry.pointee.ifa_netmask
            else { continue }
            let address = socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            found.append((name, address, mask))
        }

        let primary = primaryInterfaceName()
        return found
            .map { item in
                LocalInterface(name: item.name, index: UInt16(truncatingIfNeeded: if_nametoindex(item.name)),
                               address: IPv4Address(value: item.address), prefixLength: item.mask.nonzeroBitCount,
                               mac: macs[item.name])
            }
            .sorted { ($0.name == primary ? 0 : 1, $0.name) < ($1.name == primary ? 0 : 1, $1.name) }
    }

    /// The connection macOS uses for the internet, such as en0.
    private static func primaryInterfaceName() -> String? {
        let store = SCDynamicStoreCreate(nil, "NetworkAddressLab" as CFString, nil, nil)
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        return global?["PrimaryInterface"] as? String
    }
}
