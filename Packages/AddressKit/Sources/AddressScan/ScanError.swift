// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Darwin
import Foundation

/// Why a scan couldn't run. A blocked scan is not an error: it comes back as a `ScanResult` whose
/// probes show it was blocked.
public enum ScanError: Error, Hashable, Sendable, LocalizedError {
    /// The Mac has no IPv4 connection in the network being scanned. Lists what it is connected to.
    case notOnNetwork(Subnet, connections: [String])
    case socket(Int32)
    case arpTable(Int32)

    public var errorDescription: String? {
        switch self {
        case .notOnNetwork(let subnet, let connections):
            if connections.isEmpty {
                "This Mac isn’t connected to a network, so \(subnet) can’t be scanned."
            } else {
                "This Mac isn’t on \(subnet), so it can’t scan it. It is on \(connections.joined(separator: ", "))."
            }
        case .socket(let code):
            "The scan couldn’t start: \(String(cString: strerror(code)))."
        case .arpTable(let code):
            "The scan couldn’t read the list of devices that answered: \(String(cString: strerror(code)))."
        }
    }
}
