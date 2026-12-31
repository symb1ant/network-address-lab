// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Darwin
import Foundation
import Testing
@testable import AddressScan

/// Builds one routing message the way `sysctl(NET_RT_FLAGS)` returns it: an `rt_msghdr`, a
/// `sockaddr_in` for the address, and a `sockaddr_dl` holding the MAC (or none, if incomplete).
private func message(_ address: String, mac: [UInt8]?, interface: UInt16) -> [UInt8] {
    var destination = sockaddr_in()
    destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    destination.sin_family = sa_family_t(AF_INET)
    destination.sin_addr.s_addr = IPv4Address(address)!.value.bigEndian
    let destinationBytes = withUnsafeBytes(of: destination) { Array($0) }

    // sockaddr_dl: len, family, index (2), type, nlen, alen, slen, then the address; 20 bytes.
    var link: [UInt8] = [20, UInt8(AF_LINK)] + withUnsafeBytes(of: interface) { Array($0) }
        + [UInt8(IFT_ETHER), 0, UInt8(mac?.count ?? 0), 0]
    link += mac ?? []
    link += [UInt8](repeating: 0, count: 20 - link.count)

    var header = rt_msghdr()
    header.rtm_msglen = UInt16(MemoryLayout<rt_msghdr>.size + destinationBytes.count + link.count)
    header.rtm_version = UInt8(RTM_VERSION)
    header.rtm_type = UInt8(RTM_GET)
    header.rtm_addrs = RTA_DST | RTA_GATEWAY
    header.rtm_index = interface
    return withUnsafeBytes(of: header) { Array($0) } + destinationBytes + link
}

private let documentationMAC: [UInt8] = [0x00, 0x00, 0x5e, 0x00, 0x53, 0x01]

struct ARPTableTests {
    @Test func parsesCompleteAndIncompleteEntries() {
        let bytes = message("192.0.2.1", mac: documentationMAC, interface: 4)
            + message("192.0.2.2", mac: nil, interface: 4)
            + message("198.51.100.9", mac: [0x00, 0x00, 0x5e, 0x00, 0x53, 0x09], interface: 7)
        let entries = ARPTable.parse(bytes)
        #expect(entries == [
            ARPEntry(address: IPv4Address("192.0.2.1")!, mac: MACAddress(bytes: documentationMAC), interfaceIndex: 4),
            ARPEntry(address: IPv4Address("192.0.2.2")!, mac: nil, interfaceIndex: 4),
            ARPEntry(address: IPv4Address("198.51.100.9")!, mac: MACAddress("00:00:5e:00:53:09"), interfaceIndex: 7),
        ])
    }

    @Test func stopsAtATruncatedMessage() {
        let whole = message("192.0.2.1", mac: documentationMAC, interface: 4)
        let bytes = whole + Array(message("192.0.2.2", mac: documentationMAC, interface: 4).prefix(40))
        #expect(ARPTable.parse(bytes).count == 1)
        #expect(ARPTable.parse([]).isEmpty)
        #expect(ARPTable.parse([0, 0, 0]).isEmpty)
    }

    @Test func readsTheRealTableWithoutFailing() throws {
        // Only checks the sysctl call works here; what it holds is never looked at or kept.
        _ = try ARPTable.read()
    }
}

struct ScannerResultTests {
    @Test func keepsCompleteEntriesOnTheScannedConnectionAndAddsTheMac() throws {
        let subnet = try Subnet("192.0.2.0/24")
        let ownMAC = MACAddress("00:00:5e:00:53:20")!
        let interface = LocalInterface(name: "en0", index: 4, address: subnet.host(20), prefixLength: 24, mac: ownMAC)
        let entries = [
            ARPEntry(address: subnet.host(1), mac: MACAddress("00:00:5e:00:53:01"), interfaceIndex: 4),
            ARPEntry(address: subnet.host(2), mac: nil, interfaceIndex: 4),
            ARPEntry(address: subnet.host(3), mac: MACAddress("00:00:5e:00:53:03"), interfaceIndex: 9),
            ARPEntry(address: IPv4Address("192.0.2.255")!, mac: MACAddress(bytes: [UInt8](repeating: 0xff, count: 6)), interfaceIndex: 4),
        ]
        let probes = ProbeCounts(attempted: 253, sent: 253)
        let result = Scanner.result(subnet: subnet, interface: interface, probes: probes, entries: entries, date: .now)
        #expect(result.sightings == [
            Sighting(address: subnet.host(1), mac: MACAddress("00:00:5e:00:53:01")!),
            Sighting(address: subnet.host(20), mac: ownMAC),
        ])
        #expect(result.interface == "en0")
        #expect(!result.isBlocked)
    }
}
