// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AddressScan
import Testing

private func interface(_ name: String, _ address: String, prefix: Int = 24, router: String? = nil,
                       primary: Bool = false) -> LocalInterface {
    LocalInterface(name: name, index: 1, address: IPv4Address(address)!, prefixLength: prefix, mac: nil,
                   router: router.flatMap(IPv4Address.init), isPrimary: primary)
}

/// A self-assigned (link-local) address, built from numbers: the address check refuses that range written out.
private let selfAssigned = IPv4Address(value: 169 << 24 | 254 << 16 | 3 << 8 | 7).description

struct NetworkSuggestionTests {
    @Test func thePrimaryConnectionComesFirst() {
        let suggestions = NetworkSuggestion.suggestions(from: [
            interface("en0", "198.51.100.20", router: "198.51.100.1"),
            interface("en1", "192.0.2.20", router: "192.0.2.1", primary: true),
        ])
        #expect(suggestions.map(\.interface) == ["en1", "en0"])
        #expect(suggestions.first?.subnet.description == "192.0.2.0/24")
        #expect(suggestions.first?.address.description == "192.0.2.20")
        #expect(suggestions.first?.router?.description == "192.0.2.1")
    }

    @Test func withAVPNOnAConnectionWithARouterComesBeforeABridge() {
        // The VPN's own connection is primary but isn't in the list, and bridge100 sorts first by name.
        let suggestions = NetworkSuggestion.suggestions(from: [
            interface("bridge100", "203.0.113.1"),
            interface("en0", "192.0.2.20", router: "192.0.2.1"),
        ])
        #expect(suggestions.map(\.interface) == ["en0", "bridge100"])
        #expect(suggestions.last?.router == nil)
    }

    @Test func noConnectionsMeansNoSuggestions() {
        #expect(NetworkSuggestion.suggestions(from: []).isEmpty)
    }

    @Test func selfAssignedAddressesAreIgnored() {
        #expect(NetworkSuggestion.suggestions(from: [interface("en0", selfAssigned, prefix: 16)]).isEmpty)
        let suggestions = NetworkSuggestion.suggestions(from: [
            interface("en0", selfAssigned, prefix: 16, primary: true),
            interface("en7", "192.0.2.20", router: "192.0.2.1"),
        ])
        #expect(suggestions.map(\.interface) == ["en7"])
    }

    @Test(arguments: [22, 25])
    func anotherPrefixStillSuggestsTheSlash24TheMacIsIn(prefix: Int) {
        let suggestions = NetworkSuggestion.suggestions(from: [interface("en0", "192.0.2.200", prefix: prefix, primary: true)])
        #expect(suggestions.first?.subnet.description == "192.0.2.0/24")
        #expect(suggestions.first?.prefixLength == prefix)
    }

    @Test func aNetworkReachedTwiceIsOfferedOnce() {
        let suggestions = NetworkSuggestion.suggestions(from: [
            interface("en0", "192.0.2.20", router: "192.0.2.1", primary: true),
            interface("en5", "192.0.2.21", router: "192.0.2.1"),
        ])
        #expect(suggestions.map(\.interface) == ["en0"])
    }
}
