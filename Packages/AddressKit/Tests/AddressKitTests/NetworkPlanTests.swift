// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Foundation
import Testing

/// Made-up devices on 192.0.2.0/24 with a DHCP range of .100 to .199: the milestone 1 check.
func examplePlan() throws -> NetworkPlan {
    let subnet = try Subnet("192.0.2.0/24")
    return try NetworkPlan(
        subnet: subnet,
        dhcpRange: DHCPRange(first: subnet.host(100), last: subnet.host(199)),
        devices: [
            Device(name: "Router", address: subnet.host(1), mac: MACAddress("00:00:5e:00:53:01")),
            Device(name: "Printer", address: subnet.host(2), mac: MACAddress("00:00:5e:00:53:02"),
                   notes: "Upstairs"),
            Device(name: "Laptop", mac: MACAddress("00:00:5e:00:53:03")),
        ])
}

func address(_ text: String) -> IPv4Address { IPv4Address(text)! }

struct NetworkPlanTests {
    @Test func statusOfEachHost() throws {
        let plan = try examplePlan()
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.1")) == .listed(plan.device(at: address("192.0.2.1"))!, .notScanned))
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.3")) == .free)
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.100")) == .dhcpRange)
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.199")) == .dhcpRange)
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.200")) == .free)
    }

    @Test func nextFreeSkipsDevicesAndTheRange() throws {
        var plan = try examplePlan()
        #expect(AddressMap(plan: plan, scan: nil).nextFree == address("192.0.2.3"))
        for number in 3...99 {
            try plan.add(Device(name: "Device \(number)", address: plan.subnet.host(number)))
        }
        #expect(AddressMap(plan: plan, scan: nil).nextFree == address("192.0.2.200"))
    }

    @Test func nextFreeIsNilWhenNothingIsLeft() throws {
        let subnet = try Subnet("192.0.2.0/24")
        var plan = try NetworkPlan(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(1), last: subnet.host(254)))
        #expect(AddressMap(plan: plan, scan: nil).nextFree == nil)
        try plan.setNetwork(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(2), last: subnet.host(254)))
        #expect(AddressMap(plan: plan, scan: nil).nextFree == address("192.0.2.1"))
    }

    @Test func aListedDeviceInTheRangeShowsAsListed() throws {
        var plan = try examplePlan()
        let device = Device(name: "Old camera", address: address("192.0.2.150"))
        try plan.add(device)
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.150")) == .listed(device, .notScanned))
    }

    @Test func refusesASharedAddressOrMAC() throws {
        var plan = try examplePlan()
        let addressThief = Device(name: "Speaker", address: address("192.0.2.1"))
        #expect(throws: PlanError.addressTaken(address("192.0.2.1"), by: "Router")) { try plan.add(addressThief) }
        let macThief = Device(name: "Speaker", mac: MACAddress("00:00:5E:00:53:03"))
        #expect(throws: PlanError.macTaken(MACAddress("00:00:5e:00:53:03")!, by: "Laptop")) { try plan.add(macThief) }
        #expect(plan.devices.count == 3)
    }

    @Test func listsEveryProblemWithADraft() throws {
        let plan = try examplePlan()
        let draft = Device(name: "  ")
        #expect(plan.problems(with: draft) == [.emptyName, .noAddressOrMAC])
        let outside = Device(name: "Far away", address: address("198.51.100.1"))
        #expect(plan.problems(with: outside) == [.addressOutsideSubnet(address("198.51.100.1"), plan.subnet)])
    }

    @Test func updatesKeepTheirOwnAddressAndTrimNames() throws {
        var plan = try examplePlan()
        var printer = try #require(plan.device(at: address("192.0.2.2")))
        printer.name = "  Office printer "
        printer.notes = "Moved downstairs"
        try plan.update(printer)
        #expect(plan.device(at: address("192.0.2.2"))?.name == "Office printer")
        #expect(plan.devices.count == 3)
    }

    @Test func updatingOrAddingTheSameIdTwiceIsRefused() throws {
        var plan = try examplePlan()
        #expect(throws: PlanError.unknownDevice) { try plan.update(Device(name: "Ghost", address: address("192.0.2.9"))) }
        let router = try #require(plan.device(at: address("192.0.2.1")))
        var copy = router
        copy.address = address("192.0.2.9")
        copy.mac = nil
        #expect(throws: PlanError.unknownDevice) { try plan.add(copy) }
    }

    @Test func removesADevice() throws {
        var plan = try examplePlan()
        let router = try #require(plan.device(at: address("192.0.2.1")))
        plan.removeDevice(id: router.id)
        #expect(AddressMap(plan: plan, scan: nil).status(of: address("192.0.2.1")) == .free)
        #expect(AddressMap(plan: plan, scan: nil).nextFree == address("192.0.2.1"))
    }

    @Test func checksTheRange() throws {
        let subnet = try Subnet("192.0.2.0/24")
        #expect(throws: PlanError.rangeReversed(first: subnet.host(200), last: subnet.host(100))) {
            try NetworkPlan(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(200), last: subnet.host(100)))
        }
        #expect(throws: PlanError.rangeOutsideSubnet(subnet)) {
            try NetworkPlan(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(100), last: address("192.0.2.255")))
        }
    }

    @Test func changingTheNetworkKeepsDevicesInside() throws {
        var plan = try examplePlan()
        let other = try Subnet("198.51.100.0/24")
        let range = DHCPRange(first: other.host(100), last: other.host(199))
        #expect(throws: PlanError.devicesOutsideSubnet(names: ["Router", "Printer"], other)) {
            try plan.setNetwork(subnet: other, dhcpRange: range)
        }
        #expect(plan.subnet.description == "192.0.2.0/24")
    }

    @Test func withNoRangeNothingIsFree() throws {
        var plan = try NetworkPlan(subnet: Subnet("192.0.2.0/24"), dhcpRange: nil)
        try plan.add(Device(name: "Router", address: address("192.0.2.1")))
        let scan = ScanResult(date: .now, subnet: plan.subnet, interface: "en0",
                              probes: ProbeCounts(attempted: 253, sent: 253),
                              sightings: [Sighting(address: address("192.0.2.30"), mac: MACAddress("00:00:5e:00:53:30")!)])
        for map in [AddressMap(plan: plan, scan: nil), AddressMap(plan: plan, scan: scan)] {
            #expect(map.nextFree == nil)
            #expect(!map.plan.subnet.hosts.contains { map.status(of: $0) == .free || map.status(of: $0) == .dhcpRange })
            #expect(map.status(of: address("192.0.2.2")) == .maybeInDHCPRange)
        }
        #expect(AddressMap(plan: plan, scan: scan).status(of: address("192.0.2.30"))
            == .unknown(MACAddress("00:00:5e:00:53:30")!, inDHCPRange: false))

        try plan.setNetwork(subnet: plan.subnet, dhcpRange: DHCPRange(first: address("192.0.2.100"), last: address("192.0.2.199")))
        #expect(AddressMap(plan: plan, scan: scan).nextFree == address("192.0.2.2"))
    }

    @Test func withNoRangeThereAreNoDHCPWarningsAndReservedMarksAreKept() throws {
        let camera = Device(name: "Camera", address: address("192.0.2.150"), reservedInRouter: true)
        let speaker = Device(name: "Speaker", address: address("192.0.2.151"))
        var plan = try NetworkPlan(subnet: Subnet("192.0.2.0/24"), dhcpRange: nil, devices: [camera, speaker])
        #expect(AddressMap(plan: plan, scan: nil).warnings.isEmpty)
        #expect(plan.keepsReservedMark(true, at: address("192.0.2.20")))
        #expect(!plan.keepsReservedMark(false, at: address("192.0.2.150")))

        try plan.setNetwork(subnet: plan.subnet, dhcpRange: DHCPRange(first: address("192.0.2.100"), last: address("192.0.2.199")))
        #expect(plan.devices.first { $0.name == "Camera" }?.reservedInRouter == true)
        #expect(AddressMap(plan: plan, scan: nil).warnings == [.inDHCPRange(speaker, address("192.0.2.151"))])
        #expect(!plan.keepsReservedMark(true, at: address("192.0.2.20")))
        #expect(plan.keepsReservedMark(true, at: address("192.0.2.150")))
    }

    @Test func sortsByAddressThenName() throws {
        let plan = try examplePlan()
        #expect(plan.sortedDevices.map(\.name) == ["Router", "Printer", "Laptop"])
    }
}

struct PlanFileTests {
    @Test func roundTrips() throws {
        let plan = try examplePlan()
        let data = try PlanFile.encode(plan)
        #expect(try PlanFile.decode(data) == plan)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains(#""version" : 2"#))
        #expect(json.contains(#""subnet" : "192.0.2.0/24""#))
        #expect(json.contains(#""mac" : "00:00:5e:00:53:01""#))
    }

    @Test func refusesANewerFormat() throws {
        let data = Data(#"{"version": 3, "plan": {}}"#.utf8)
        #expect(throws: PlanError.unsupportedFileVersion(3)) { try PlanFile.decode(data) }
    }

    @Test func aPlanWithNoRangeSavesAndReloads() throws {
        var plan = try NetworkPlan(subnet: Subnet("192.0.2.0/24"), dhcpRange: nil)
        try plan.add(Device(name: "Router", address: address("192.0.2.1")))
        let data = try PlanFile.encode(plan)
        #expect(!String(decoding: data, as: UTF8.self).contains("dhcpRange"))
        let reloaded = try PlanFile.decode(data)
        #expect(reloaded == plan)
        #expect(reloaded.dhcpRange == nil)
    }

    @Test func aVersion1FileStillLoads() throws {
        let json = #"{"version": 1, "plan": {"subnet": "192.0.2.0/24", "dhcpRange": {"first": "192.0.2.100", "last": "192.0.2.199"}, "devices": []}}"#
        let plan = try PlanFile.decode(Data(json.utf8))
        #expect(plan.dhcpRange == DHCPRange(first: address("192.0.2.100"), last: address("192.0.2.199")))
    }

    @Test func refusesAFileThatBreaksTheRules() throws {
        let plan = try examplePlan()
        var json = try #require(String(data: try PlanFile.encode(plan), encoding: .utf8))
        json = json.replacingOccurrences(of: "192.0.2.2", with: "192.0.2.1")
        #expect(throws: PlanError.addressTaken(address("192.0.2.1"), by: "Router")) {
            try PlanFile.decode(Data(json.utf8))
        }
    }
}
