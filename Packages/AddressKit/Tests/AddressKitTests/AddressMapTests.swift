// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Foundation
import Testing

private func mac(_ last: Int) -> MACAddress {
    MACAddress(bytes: [0x00, 0x00, 0x5e, 0x00, 0x53, UInt8(last)])!
}

/// The example plan (Router .1, Printer .2, Laptop with no address; DHCP .100 to .199) plus a NAS at
/// .10 and a camera at .7 with no MAC, all made up.
private func planForScanning() throws -> NetworkPlan {
    var plan = try examplePlan()
    try plan.add(Device(name: "NAS", address: address("192.0.2.10"), mac: mac(4)))
    try plan.add(Device(name: "Camera", address: address("192.0.2.7")))
    return plan
}

private let scanDate = Date(timeIntervalSince1970: 1_800_000_000)

private func scan(_ pairs: [(String, Int)], subnet: String = "192.0.2.0/24", probes: ProbeCounts? = nil) throws -> ScanResult {
    try ScanResult(date: scanDate, subnet: Subnet(subnet), interface: "en0",
                   probes: probes ?? ProbeCounts(attempted: 253, sent: 253),
                   sightings: pairs.map { Sighting(address: address($0.0), mac: mac($0.1)) })
}

private let exampleScan = [
    ("192.0.2.1", 1),    // Router, at its listed address
    ("192.0.2.3", 13),   // unknown, outside the range
    ("192.0.2.7", 12),   // Camera's address; it has no MAC on the list
    ("192.0.2.11", 4),   // NAS, away from its listed .10
    ("192.0.2.40", 3),   // Laptop, which has no listed address
    ("192.0.2.150", 11), // unknown, inside the DHCP range
]

struct AddressMapTests {
    @Test func statusCombinesListAndScan() throws {
        let plan = try planForScanning()
        let map = AddressMap(plan: plan, scan: try scan(exampleScan))
        let device = { (name: String) in plan.devices.first { $0.name == name }! }
        #expect(map.status(of: address("192.0.2.1")) == .listed(device("Router"), .answering(mac(1))))
        #expect(map.status(of: address("192.0.2.2")) == .listed(device("Printer"), .silent))
        #expect(map.status(of: address("192.0.2.3")) == .unknown(mac(13), inDHCPRange: false))
        #expect(map.status(of: address("192.0.2.4")) == .free)
        #expect(map.status(of: address("192.0.2.7")) == .listed(device("Camera"), .answering(mac(12))))
        #expect(map.status(of: address("192.0.2.10")) == .listed(device("NAS"), .silent))
        #expect(map.status(of: address("192.0.2.11")) == .seen(device("NAS")))
        #expect(map.status(of: address("192.0.2.40")) == .seen(device("Laptop")))
        #expect(map.status(of: address("192.0.2.150")) == .unknown(mac(11), inDHCPRange: true))
        #expect(map.status(of: address("192.0.2.151")) == .dhcpRange)
    }

    @Test func nextFreeSkipsAnythingAnswering() throws {
        let plan = try planForScanning()
        #expect(AddressMap(plan: plan, scan: nil).nextFree == address("192.0.2.3"))
        #expect(AddressMap(plan: plan, scan: try scan(exampleScan)).nextFree == address("192.0.2.4"))
    }

    @Test func whereEachDeviceWasSeen() throws {
        let plan = try planForScanning()
        let device = { (name: String) in plan.devices.first { $0.name == name }! }
        let unscanned = AddressMap(plan: plan, scan: nil)
        #expect(unscanned.sighting(of: device("Router")) == .notScanned)

        let map = AddressMap(plan: plan, scan: try scan(exampleScan))
        #expect(map.sighting(of: device("Router")) == .atListedAddress)
        #expect(map.sighting(of: device("Printer")) == .notSeen)
        #expect(map.sighting(of: device("NAS")) == .elsewhere([address("192.0.2.11")]))
        #expect(map.sighting(of: device("Laptop")) == .elsewhere([address("192.0.2.40")]))
        #expect(map.sighting(of: device("Camera")) == .addressAnswering(mac(12)))
        // .7 answered at the camera's listed address, so it isn't unknown.
        #expect(map.unknownSightings.map(\.address) == [address("192.0.2.3"), address("192.0.2.150")])
    }

    @Test func ignoresAScanOfAnotherNetwork() throws {
        let plan = try planForScanning()
        let other = try scan([("198.51.100.3", 13)], subnet: "198.51.100.0/24")
        let map = AddressMap(plan: plan, scan: other)
        #expect(map.scan == nil)
        #expect(map.status(of: address("192.0.2.1")) == .listed(plan.devices[0], .notScanned))
    }

    @Test func linkingAnUnknownDeviceMakesItKnown() throws {
        var plan = try planForScanning()
        let result = try scan(exampleScan)
        var printer = try #require(plan.device(at: address("192.0.2.2")))
        printer.mac = mac(13)
        try plan.update(printer)
        let map = AddressMap(plan: plan, scan: result)
        #expect(map.status(of: address("192.0.2.3")) == .seen(printer))
        #expect(map.sighting(of: printer) == .elsewhere([address("192.0.2.3")]))
    }
}

struct ScanResultTests {
    @Test func keepsOnlyOneUsableSightingPerHost() throws {
        let subnet = try Subnet("192.0.2.0/24")
        let broadcast = MACAddress(bytes: [0xff, 0xff, 0xff, 0xff, 0xff, 0xff])!
        let result = ScanResult(date: scanDate, subnet: subnet, interface: "en0", probes: ProbeCounts(), sightings: [
            Sighting(address: address("192.0.2.9"), mac: mac(9)),
            Sighting(address: address("192.0.2.5"), mac: mac(5)),
            Sighting(address: address("192.0.2.5"), mac: mac(6)),
            Sighting(address: address("192.0.2.255"), mac: broadcast),
            Sighting(address: address("192.0.2.8"), mac: broadcast),
            Sighting(address: address("198.51.100.1"), mac: mac(7)),
        ])
        #expect(result.sightings == [Sighting(address: address("192.0.2.5"), mac: mac(5)),
                                     Sighting(address: address("192.0.2.9"), mac: mac(9))])
    }

    @Test(arguments: [
        (ProbeCounts(attempted: 253, sent: 1, unreachable: 252), true),
        (ProbeCounts(attempted: 253, sent: 126, unreachable: 127), true),
        (ProbeCounts(attempted: 253, sent: 127, unreachable: 126), false),
        (ProbeCounts(attempted: 253, sent: 253), false),
        (ProbeCounts(), false),
    ])
    func decidesWhenAScanWasBlocked(probes: ProbeCounts, blocked: Bool) {
        #expect(probes.isBlocked == blocked)
    }

    @Test func roundTripsThroughItsFile() throws {
        let result = try scan(exampleScan, probes: ProbeCounts(attempted: 253, sent: 250, unreachable: 2, otherFailures: 1))
        let data = try ScanFile.encode(result)
        #expect(try ScanFile.decode(data) == result)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains(#""version" : 1"#))
        #expect(json.contains(#""scan" : {"#))
        #expect(json.contains(#""date" : "2027-01-15T08:00:00Z""#))
    }

    @Test func refusesANewerScanFormat() {
        #expect(throws: PlanError.unsupportedFileVersion(2)) { try ScanFile.decode(Data(#"{"version": 2}"#.utf8)) }
    }
}

struct MACKindTests {
    @Test func spotsPrivateAddresses() throws {
        #expect(mac(1).isLocallyAdministered == false)
        #expect(MACAddress(bytes: [0x02, 0x00, 0x5e, 0x00, 0x53, 0x01])!.isLocallyAdministered)
    }

    @Test func spotsAddressesThatAreNoOnesDevice() {
        #expect(mac(1).isUnicastDevice)
        #expect(!MACAddress(bytes: [0, 0, 0, 0, 0, 0])!.isUnicastDevice)
        #expect(!MACAddress(bytes: [0xff, 0xff, 0xff, 0xff, 0xff, 0xff])!.isUnicastDevice)
        #expect(!MACAddress(bytes: [0x01, 0x00, 0x5e, 0x00, 0x00, 0x01])!.isUnicastDevice)
        #expect(MACAddress(bytes: [1, 2, 3]) == nil)
    }
}
