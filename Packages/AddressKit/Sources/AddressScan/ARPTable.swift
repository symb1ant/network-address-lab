// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Darwin

/// One entry in the Mac's ARP table: an IPv4 address and, once the device has answered, its MAC.
public struct ARPEntry: Hashable, Sendable {
    public let address: IPv4Address
    /// Nil while the entry is incomplete: asked about, but not answered.
    public let mac: MACAddress?
    /// The network connection it was learnt on, as an interface index.
    public let interfaceIndex: UInt16

    public init(address: IPv4Address, mac: MACAddress?, interfaceIndex: UInt16) {
        self.address = address
        self.mac = mac
        self.interfaceIndex = interfaceIndex
    }
}

/// Reads the ARP table in-process with `sysctl`, the way `arp -a` does, without starting `arp`.
public enum ARPTable {
    public static func read() throws(ScanError) -> [ARPEntry] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO]
        // The table can grow between asking its size and reading it, so leave room and retry.
        for _ in 0..<5 {
            var length = 0
            guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { throw .arpTable(errno) }
            if length == 0 { return [] }
            length += 8192
            var buffer = [UInt8](repeating: 0, count: length)
            if sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 {
                return parse(Array(buffer.prefix(length)))
            }
            guard errno == ENOMEM else { throw .arpTable(errno) }
        }
        throw .arpTable(ENOMEM)
    }

    /// Parses the routing messages `sysctl` returns: each an `rt_msghdr` followed by socket
    /// addresses, the destination (`sockaddr_in`) and gateway (`sockaddr_dl`, holding the MAC).
    public static func parse(_ bytes: [UInt8]) -> [ARPEntry] {
        let headerSize = MemoryLayout<rt_msghdr>.size
        var entries: [ARPEntry] = []
        bytes.withUnsafeBytes { raw in
            var offset = 0
            while offset + headerSize <= raw.count {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
                let messageLength = Int(header.rtm_msglen)
                guard messageLength >= headerSize, offset + messageLength <= raw.count else { break }
                let end = offset + messageLength
                var cursor = offset + headerSize
                var address: IPv4Address?
                var mac: MACAddress?
                var index = header.rtm_index
                for bit in 0..<RTAX_MAX where header.rtm_addrs & (1 << bit) != 0 {
                    guard cursor + 2 <= end else { break }
                    let length = Int(raw[cursor])
                    let family = Int32(raw[cursor + 1])
                    if bit == RTAX_DST, family == AF_INET, cursor + 8 <= end {
                        address = IPv4Address(value: UInt32(raw[cursor + 4]) << 24 | UInt32(raw[cursor + 5]) << 16
                            | UInt32(raw[cursor + 6]) << 8 | UInt32(raw[cursor + 7]))
                    } else if bit == RTAX_GATEWAY, family == AF_LINK, cursor + 8 <= end {
                        // sockaddr_dl: len, family, index (2), type, nlen, alen, slen, then name and address.
                        index = raw.loadUnaligned(fromByteOffset: cursor + 2, as: UInt16.self)
                        let nameLength = Int(raw[cursor + 5])
                        let addressLength = Int(raw[cursor + 6])
                        let start = cursor + 8 + nameLength
                        if addressLength == 6, start + 6 <= end {
                            mac = MACAddress(bytes: Array(raw[start..<start + 6]))
                        }
                    }
                    // Socket addresses are padded to 4 bytes; an empty one still takes 4.
                    cursor += length == 0 ? 4 : (length + 3) & ~3
                }
                if let address {
                    entries.append(ARPEntry(address: address, mac: mac, interfaceIndex: index))
                }
                offset = end
            }
        }
        return entries
    }
}
