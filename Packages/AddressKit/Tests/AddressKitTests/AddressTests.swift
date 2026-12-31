// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Testing

struct IPv4AddressTests {
    @Test(arguments: ["192.0.2.1", "0.0.0.0", "255.255.255.255", " 198.51.100.7 "])
    func parsesValidAddresses(text: String) throws {
        let address = try #require(IPv4Address(text))
        #expect(address.description == text.trimmingCharacters(in: .whitespaces))
    }

    @Test(arguments: ["", "192.0.2", "192.0.2.1.5", "192.0.2.256", "192.0.2.-1", "192.0.2.01",
                      "192.0..1", "a.b.c.d", "192.0.2.1/24", "١٩٢.0.2.1"])
    func rejectsInvalidAddresses(text: String) {
        #expect(IPv4Address(text) == nil)
    }

    @Test func ordersNumerically() throws {
        let nine = try #require(IPv4Address("192.0.2.9"))
        let ten = try #require(IPv4Address("192.0.2.10"))
        #expect(nine < ten)
    }
}

struct SubnetTests {
    @Test func parsesASlash24() throws {
        let subnet = try Subnet("192.0.2.0/24")
        #expect(subnet.description == "192.0.2.0/24")
        #expect(subnet.hostPrefix == "192.0.2.")
        #expect(try Subnet("192.0.2.0") == subnet)
    }

    @Test func refusesOtherPrefixLengths() {
        #expect(throws: PlanError.unsupportedPrefix(16)) { try Subnet("192.0.0.0/16") }
    }

    @Test func suggestsTheNetworkAddress() {
        #expect(throws: PlanError.notNetworkAddress(given: "192.0.2.5/24", suggestion: "192.0.2.0/24")) {
            try Subnet("192.0.2.5/24")
        }
    }

    @Test(arguments: ["", "192.0.2.0/", "192.0.2.0/x", "192.0.2.0/24/24", "192.0.2.0/33"])
    func rejectsMalformedText(text: String) {
        #expect(throws: PlanError.self) { try Subnet(text) }
    }

    @Test func hostsRunFromOneTo254() throws {
        let subnet = try Subnet("192.0.2.0/24")
        #expect(subnet.hosts.count == 254)
        #expect(subnet.hosts.first?.description == "192.0.2.1")
        #expect(subnet.hosts.last?.description == "192.0.2.254")
        #expect(subnet.hostNumber(of: IPv4Address("192.0.2.0")!) == nil)
        #expect(subnet.hostNumber(of: IPv4Address("192.0.2.255")!) == nil)
        #expect(subnet.hostNumber(of: IPv4Address("198.51.100.1")!) == nil)
    }

    @Test func parsesHostsInFullOrByLastPart() throws {
        let subnet = try Subnet("192.0.2.0/24")
        #expect(try subnet.parseHost("10").description == "192.0.2.10")
        #expect(try subnet.parseHost("192.0.2.10").description == "192.0.2.10")
        #expect(throws: PlanError.invalidAddress("255")) { try subnet.parseHost("255") }
        #expect(throws: PlanError.addressOutsideSubnet(IPv4Address("198.51.100.1")!, subnet)) {
            try subnet.parseHost("198.51.100.1")
        }
    }
}

struct MACAddressTests {
    @Test(arguments: ["00:00:5e:00:53:01", "00-00-5E-00-53-01", "0:0:5e:0:53:1", "0000.5e00.5301",
                      "00005E005301", " 00:00:5e:00:53:01 "])
    func normalisesEveryForm(text: String) throws {
        #expect(try #require(MACAddress(text)).description == "00:00:5e:00:53:01")
    }

    @Test(arguments: ["", "00:00:5e:00:53", "00:00:5e:00:53:01:02", "00:00:5e:00:53:0g", "00:00:5e:00:53:001",
                      "0000.5e00.530", "00005e00530", "00005e0053011"])
    func rejectsInvalidText(text: String) {
        #expect(MACAddress(text) == nil)
    }
}
