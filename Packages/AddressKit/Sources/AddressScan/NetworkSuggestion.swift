// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit

/// A network the Mac is on, offered on first launch so nobody has to work out a /24 themselves.
public struct NetworkSuggestion: Hashable, Sendable, Identifiable {
    /// The /24 the Mac's address is in, whatever the connection's own prefix.
    public let subnet: Subnet
    /// The connection, such as en0.
    public let interface: String
    /// The Mac's own address on it.
    public let address: IPv4Address
    /// The connection's real prefix length, which may not be 24.
    public let prefixLength: Int
    public let router: IPv4Address?

    public var id: String { "\(interface)-\(subnet)" }

    public init(subnet: Subnet, interface: String, address: IPv4Address, prefixLength: Int, router: IPv4Address?) {
        self.subnet = subnet
        self.interface = interface
        self.address = address
        self.prefixLength = prefixLength
        self.router = router
    }

    /// The suggestions for the Mac's connections right now. Reads only the Mac's own settings.
    public static func current() -> [NetworkSuggestion] {
        suggestions(from: LocalInterface.all())
    }

    /// The best guess first: the primary connection, then others with a router, then the rest, each
    /// group by name. Order matters with a VPN on, when the primary connection is the VPN's and
    /// isn't in `interfaces`, and with virtual machines, whose bridge100 sorts before en0 by name.
    /// Self-assigned 169.254.x.x addresses are left out: they mean no router gave the Mac an address.
    /// A network reached through two connections is offered once.
    public static func suggestions(from interfaces: [LocalInterface]) -> [NetworkSuggestion] {
        func rank(_ interface: LocalInterface) -> Int {
            interface.isPrimary ? 0 : interface.router != nil ? 1 : 2
        }
        var seen = Set<Subnet>()
        return interfaces
            .filter { !$0.address.isLinkLocal }
            .sorted { (rank($0), $0.name) < (rank($1), $1.name) }
            .compactMap { interface in
                let subnet = Subnet(containing: interface.address)
                guard seen.insert(subnet).inserted else { return nil }
                return NetworkSuggestion(subnet: subnet, interface: interface.name, address: interface.address,
                                         prefixLength: interface.prefixLength, router: interface.router)
            }
    }
}
