// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Foundation
import Testing

private func mac(_ last: Int) -> MACAddress {
    MACAddress(bytes: [0x00, 0x00, 0x5e, 0x00, 0x53, UInt8(last)])!
}

private func scan(of plan: NetworkPlan, _ pairs: [(Int, Int)]) -> ScanResult {
    ScanResult(date: Date(timeIntervalSince1970: 1_800_000_000), subnet: plan.subnet, interface: "en0",
               probes: ProbeCounts(attempted: 253, sent: 253),
               sightings: pairs.map { Sighting(address: plan.subnet.host($0.0), mac: mac($0.1)) })
}

/// The example plan (Router .1 with MAC 01, Printer .2 with MAC 02, Laptop with MAC 03 and no address).
private func device(_ name: String, in plan: NetworkPlan) -> Device {
    plan.devices.first { $0.name == name }!
}

struct AddressWarningTests {
    @Test func noWarningsWhenEverythingMatches() throws {
        let plan = try examplePlan()
        #expect(AddressMap(plan: plan, scan: nil).warnings.isEmpty)
        #expect(AddressMap(plan: plan, scan: scan(of: plan, [(1, 1), (2, 2), (40, 3)])).warnings.isEmpty)
    }

    @Test func aStaticDeviceInTheRangeNeedsNoScan() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: plan.subnet.host(150)))
        let camera = device("Camera", in: plan)
        let warnings = AddressMap(plan: plan, scan: nil).warnings
        #expect(warnings == [.inDHCPRange(camera, plan.subnet.host(150))])
        #expect(warnings[0].message.contains("Camera"))
        #expect(warnings[0].message.contains("192.0.2.150"))

        var fixed = camera
        fixed.address = plan.subnet.host(50)
        try plan.update(fixed)
        #expect(AddressMap(plan: plan, scan: nil).warnings.isEmpty)
    }

    @Test func aListedAddressAnsweringWithAnotherMAC() throws {
        var plan = try examplePlan()
        var printer = device("Printer", in: plan)
        printer.mac = mac(9)                         // the wrong MAC typed in the list
        try plan.update(printer)
        let result = scan(of: plan, [(1, 1), (2, 2)])
        let warnings = AddressMap(plan: plan, scan: result).warnings
        #expect(warnings == [.wrongMAC(printer, plan.subnet.host(2), answered: mac(2))])
        #expect(warnings[0].message.contains("Printer"))
        #expect(warnings[0].message.contains("192.0.2.2"))
        #expect(warnings[0].message.contains("00:00:5e:00:53:02"))

        printer.mac = mac(2)
        try plan.update(printer)
        #expect(AddressMap(plan: plan, scan: result).warnings.isEmpty)
    }

    @Test func aDeviceThatHasMoved() throws {
        var plan = try examplePlan()
        var printer = device("Printer", in: plan)
        printer.address = plan.subnet.host(7)         // the wrong address typed in the list
        try plan.update(printer)
        let result = scan(of: plan, [(1, 1), (2, 2)])
        let warnings = AddressMap(plan: plan, scan: result).warnings
        #expect(warnings == [.moved(printer, from: plan.subnet.host(7), to: [plan.subnet.host(2)])])
        #expect(warnings[0].message.contains("192.0.2.7"))
        #expect(warnings[0].message.contains("192.0.2.2"))

        printer.address = plan.subnet.host(2)
        try plan.update(printer)
        #expect(AddressMap(plan: plan, scan: result).warnings.isEmpty)
    }

    @Test func eachProblemGetsItsOwnWarning() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: plan.subnet.host(150), mac: mac(5)))
        // The router moved to .3 and the printer's address now answers as the router.
        let result = scan(of: plan, [(2, 1), (3, 1), (150, 5)])
        let map = AddressMap(plan: plan, scan: result)
        let router = device("Router", in: plan), printer = device("Printer", in: plan)
        #expect(map.warnings == [
            .moved(router, from: plan.subnet.host(1), to: [plan.subnet.host(2), plan.subnet.host(3)]),
            .wrongMAC(printer, plan.subnet.host(2), answered: mac(1)),
            .inDHCPRange(device("Camera", in: plan), plan.subnet.host(150)),
        ])
        #expect(map.warnings(for: printer).count == 1)
        #expect(map.warnings(at: plan.subnet.host(2)) == [.wrongMAC(printer, plan.subnet.host(2), answered: mac(1))])
    }

    @Test func aDeviceSeenAtItsAddressAndAnotherHasNotMoved() throws {
        let plan = try examplePlan()
        #expect(AddressMap(plan: plan, scan: scan(of: plan, [(1, 1), (9, 1)])).warnings.isEmpty)
    }

    @Test func devicesWithoutAMACOnlyGetTheRangeWarning() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: plan.subnet.host(7)))
        #expect(AddressMap(plan: plan, scan: scan(of: plan, [(7, 9)])).warnings.isEmpty)
    }
}
