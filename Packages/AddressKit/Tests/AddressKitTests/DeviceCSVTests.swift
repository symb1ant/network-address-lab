// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Foundation
import Testing

private let subnet = try! Subnet("192.0.2.0/24")

private func readError(_ csv: String) -> CSVImportError? {
    do {
        _ = try DeviceCSV.read(csv, subnet: subnet)
        return nil
    } catch {
        return error
    }
}

struct DeviceCSVTests {
    @Test func exportsAHeaderThenDevicesByAddress() throws {
        let csv = DeviceCSV.export(try examplePlan())
        #expect(csv == """
            name,address,mac,notes,reserved\r
            Router,192.0.2.1,00:00:5e:00:53:01,,\r
            Printer,192.0.2.2,00:00:5e:00:53:02,Upstairs,\r
            Laptop,,00:00:5e:00:53:03,,\r

            """)
    }

    @Test func quotesFieldsThatNeedIt() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Speaker, \"big\"", address: subnet.host(9), notes: "Line one\nLine two"))
        try plan.add(Device(name: "=SUM(A1)", address: subnet.host(8)))
        let csv = DeviceCSV.export(plan)
        #expect(csv.contains("\"Speaker, \"\"big\"\"\",192.0.2.9,,\"Line one\nLine two\","))
        #expect(csv.contains("'=SUM(A1),192.0.2.8"))

        let rows = try DeviceCSV.read(csv, subnet: subnet).rows
        #expect(rows.first { $0.address == subnet.host(9) }?.name == "Speaker, \"big\"")
        #expect(rows.first { $0.address == subnet.host(9) }?.notes == "Line one\nLine two")
        #expect(rows.first { $0.address == subnet.host(8) }?.name == "=SUM(A1)")
    }

    @Test func readsColumnsInAnyOrderAndCase() throws {
        let csv = "\u{FEFF}MAC,Name,Room,Address\n00-00-5E-00-53-07,Camera,Hall,7\n\n"
        let contents = try DeviceCSV.read(csv, subnet: subnet)
        #expect(contents.rows.count == 1)
        let row = try #require(contents.rows.first)
        #expect(row.name == "Camera")
        #expect(row.address == subnet.host(7))
        #expect(row.mac?.description == "00:00:5e:00:53:07")
        #expect(row.notes == "")
        #expect(row.row == 2)
        #expect(contents.ignoredColumns == ["room"])
    }

    @Test func countsRowsAsASpreadsheetDoes() throws {
        let csv = "name,address,notes\r\nA,1,\"two\r\nlines\"\r\n\r\nB,2,\r\n"
        let rows = try DeviceCSV.read(csv, subnet: subnet).rows
        #expect(rows.map(\.row) == [2, 4])
    }

    @Test(arguments: [
        ("name,address\nRouter,192.0.2.1\nPrinter,192.0.2.300\n", 3, "isn’t an IPv4 address"),
        ("name,address\nRouter,198.51.100.1\n", 2, "isn’t a host address in 192.0.2.0/24"),
        ("name,mac\nRouter,00:00:5e:00:53\n", 2, "isn’t a MAC address"),
        ("name,address\n,192.0.2.1\n", 2, "has no name"),
        ("name,address,mac\nRouter,,\n", 2, "neither an address nor a MAC"),
        ("name,address\nRouter,192.0.2.1,extra\n", 2, "3 fields"),
        ("name,address\n\"Router,192.0.2.1\n", 2, "never closed"),
        ("name,address\nRou\"ter,192.0.2.1\n", 2, "quote mark appears in the middle"),
        ("address,mac\n192.0.2.1,\n", 1, "including “name”"),
        ("name,Name\nRouter,Router\n", 1, "appears twice"),
        ("name,address,reserved\nCamera,150,maybe\n", 2, "should be yes, no or empty"),
    ])
    func saysWhichRowIsBad(csv: String, row: Int, reason: String) throws {
        let error = try #require(readError(csv))
        #expect(error.row == row)
        #expect(error.reason.contains(reason), "\(error.reason)")
        #expect(error.localizedDescription.hasPrefix("Row \(row): "))
    }

    @Test func anEmptyFileSaysSo() {
        #expect(readError("")?.reason == "The file is empty.")
    }
}

struct ImportPreviewTests {
    @Test func exportDeleteImportBringsItBack() throws {
        var plan = try examplePlan()
        let csv = DeviceCSV.export(plan)
        let printer = try #require(plan.device(at: subnet.host(2)))
        plan.removeDevice(id: printer.id)

        let preview = try ImportPreview(csv: csv, into: plan)
        #expect(preview.added.map(\.device.name) == ["Printer"])
        #expect(preview.added.first?.row == 3)
        #expect(preview.changed.isEmpty)
        #expect(preview.unchanged == 2)
        #expect(preview.result.sortedDevices.map(\.name) == ["Router", "Printer", "Laptop"])
        #expect(preview.result.device(at: subnet.host(2))?.notes == "Upstairs")
    }

    @Test func importingTheSameFileChangesNothing() throws {
        let plan = try examplePlan()
        let preview = try ImportPreview(csv: DeviceCSV.export(plan), into: plan)
        #expect(!preview.changesAnything)
        #expect(preview.unchanged == 3)
    }

    @Test func matchesByMACAndShowsWhatChanges() throws {
        let plan = try examplePlan()
        let router = try #require(plan.device(at: subnet.host(1)))
        let csv = "name,address,mac,notes\nMain router,192.0.2.1,00:00:5e:00:53:01,Hallway\nTablet,192.0.2.20,,\n"
        let preview = try ImportPreview(csv: csv, into: plan)
        #expect(preview.changed.count == 1)
        #expect(preview.changed.first?.before == router)
        #expect(preview.changed.first?.after.name == "Main router")
        #expect(preview.changed.first?.after.id == router.id)
        #expect(preview.added.map(\.device.name) == ["Tablet"])
        #expect(preview.result.devices.count == 4)
    }

    @Test func aRowWithoutAMACMatchesTheDeviceAtItsAddressThatHasNone() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: subnet.host(7)))
        let preview = try ImportPreview(csv: "name,address\nGarden camera,7\n", into: plan)
        #expect(preview.added.isEmpty)
        #expect(preview.changed.map(\.after.name) == ["Garden camera"])
    }

    @Test func aClashNamesTheRow() throws {
        let plan = try examplePlan()
        // Row 3 claims the router's address with another MAC.
        let csv = "name,address,mac\nTablet,192.0.2.20,\nIntruder,192.0.2.1,00:00:5e:00:53:09\n"
        #expect(throws: CSVImportError(row: 3, "192.0.2.1 is already used by Router.")) {
            try ImportPreview(csv: csv, into: plan)
        }
    }

    @Test func theSameDeviceTwiceNamesBothRows() throws {
        let plan = try examplePlan()
        let csv = "name,mac\nRouter,00:00:5e:00:53:01\nRouter again,00:00:5E:00:53:01\n"
        #expect(throws: CSVImportError(row: 3, "It is the same device as row 2 (Router).")) {
            try ImportPreview(csv: csv, into: plan)
        }
    }

    @Test func swappingTwoAddressesWorks() throws {
        let plan = try examplePlan()
        let csv = "name,address,mac\nRouter,192.0.2.2,00:00:5e:00:53:01\nPrinter,192.0.2.1,00:00:5e:00:53:02\n"
        let preview = try ImportPreview(csv: csv, into: plan)
        #expect(preview.changed.count == 2)
        #expect(preview.result.device(at: subnet.host(1))?.name == "Printer")
    }
}

struct ReservedInRouterTests {
    @Test func aReservedDeviceInTheRangeHasNoWarning() throws {
        var plan = try examplePlan()
        var camera = Device(name: "Camera", address: subnet.host(150))
        try plan.add(camera)
        #expect(AddressMap(plan: plan, scan: nil).warnings.count == 1)

        camera.reservedInRouter = true
        try plan.update(camera)
        #expect(AddressMap(plan: plan, scan: nil).warnings.isEmpty)

        camera.reservedInRouter = false
        try plan.update(camera)
        #expect(AddressMap(plan: plan, scan: nil).warnings == [.inDHCPRange(camera, subnet.host(150))])
    }

    @Test func listsSavedBeforeTheMarkStillLoad() throws {
        let json = #"{"version": 1, "plan": {"subnet": "192.0.2.0/24", "dhcpRange": {"first": "192.0.2.100", "last": "192.0.2.199"}, "devices": [{"id": "6B1C1D52-6C0E-4C4B-9C1B-2D0A3E4F5A6B", "name": "Router", "address": "192.0.2.1", "notes": ""}]}}"#
        let plan = try PlanFile.decode(Data(json.utf8))
        #expect(plan.devices.first?.reservedInRouter == false)
    }

    @Test func theMarkSurvivesSavingAndCSV() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: subnet.host(150), reservedInRouter: true))
        #expect(try PlanFile.decode(PlanFile.encode(plan)).device(at: subnet.host(150))?.reservedInRouter == true)

        let csv = DeviceCSV.export(plan)
        #expect(csv.contains("Camera,192.0.2.150,,,yes\r\n"))
        let camera = try #require(plan.device(at: subnet.host(150)))
        plan.removeDevice(id: camera.id)
        let preview = try ImportPreview(csv: csv, into: plan)
        #expect(preview.result.device(at: subnet.host(150))?.reservedInRouter == true)
    }

    @Test func aFileWithoutTheColumnLeavesTheMarkAlone() throws {
        var plan = try examplePlan()
        try plan.add(Device(name: "Camera", address: subnet.host(150), reservedInRouter: true))
        let preview = try ImportPreview(csv: "name,address\nCamera,150\n", into: plan)
        #expect(!preview.changesAnything)
        #expect(preview.result.device(at: subnet.host(150))?.reservedInRouter == true)

        let cleared = try ImportPreview(csv: "name,address,reserved\nCamera,150,no\n", into: plan)
        #expect(cleared.changed.first?.after.reservedInRouter == false)
    }
}
