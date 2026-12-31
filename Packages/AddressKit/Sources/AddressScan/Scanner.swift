// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Darwin
import Foundation

/// Finds what is answering on a /24 network: sends one UDP datagram to each host so the Mac asks
/// for its MAC address, waits, then reads the ARP table.
///
/// macOS only lets an app do this once it has the local network permission. A shell's child process
/// skips that check, so test scans by launching the app with `open`, never by running its binary.
public enum Scanner {
    /// The discard port: nothing is expected to reply. The datagram only makes the Mac ask, by ARP,
    /// who has the address.
    static let probePort: UInt16 = 9
    static let delayBetweenProbes: Duration = .milliseconds(3)
    static let waitForAnswers: Duration = .seconds(4)

    /// Scans `subnet` through the Mac's connection to it. `progress` gets 0 to 1 as probes go out.
    /// Throws `CancellationError` if the task is cancelled.
    @concurrent
    public static func scan(_ subnet: Subnet, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ScanResult {
        let interfaces = LocalInterface.all()
        guard let interface = interfaces.first(where: { subnet.hostNumber(of: $0.address) != nil }) else {
            throw ScanError.notOnNetwork(subnet, connections: interfaces.map(\.summary))
        }

        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else { throw ScanError.socket(errno) }
        defer { close(socket) }

        var probes = ProbeCounts()
        let targets = subnet.hosts.filter { $0 != interface.address }
        for (number, target) in targets.enumerated() {
            try Task.checkCancellation()
            probes.attempted += 1
            let error = send(on: socket, to: target)
            if error == 0 {
                probes.sent += 1
            } else if error == EHOSTUNREACH {
                probes.unreachable += 1
            } else {
                probes.otherFailures += 1
            }
            progress(Double(number + 1) / Double(targets.count) * 0.8)
            try await Task.sleep(for: delayBetweenProbes)
        }

        // A blocked scan gets no answers, so don't make the user wait for them.
        if !probes.isBlocked {
            try await Task.sleep(for: waitForAnswers)
        }
        progress(1)

        return result(subnet: subnet, interface: interface, probes: probes, entries: try ARPTable.read(), date: .now)
    }

    /// Builds the result from ARP entries: only complete ones, on the scanned connection, in the
    /// subnet; plus the Mac itself, which the ARP table never lists.
    static func result(subnet: Subnet, interface: LocalInterface, probes: ProbeCounts, entries: [ARPEntry],
                       date: Date) -> ScanResult {
        var sightings = entries.compactMap { entry -> Sighting? in
            guard entry.interfaceIndex == interface.index, let mac = entry.mac else { return nil }
            return Sighting(address: entry.address, mac: mac)
        }
        if let mac = interface.mac {
            sightings.append(Sighting(address: interface.address, mac: mac))
        }
        return ScanResult(date: date, subnet: subnet, interface: interface.name, probes: probes, sightings: sightings)
    }

    /// Sends a one-byte datagram. Returns 0, or the errno it failed with.
    private static func send(on socket: Int32, to target: IPv4Address) -> Int32 {
        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = probePort.bigEndian
        destination.sin_addr.s_addr = target.value.bigEndian
        var byte: UInt8 = 0
        let sent = withUnsafePointer(to: &destination) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(socket, &byte, 1, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return sent == 1 ? 0 : errno
    }
}
