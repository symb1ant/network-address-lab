// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AppKit
import Foundation
import SwiftUI
import os
import Testing
@testable import NetworkAddressLab

/// Each test gets its own folder, so the real saved list is never touched.
private func temporaryFileURL() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "NetworkAddressLabTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appending(path: "network.json")
}

@MainActor
struct AppModelTests {
    @Test func startsEmptyWithNoFile() throws {
        let model = AppModel(fileURL: try temporaryFileURL())
        #expect(model.plan == nil)
        #expect(model.notice == nil)
    }

    @Test func savesAndReloads() throws {
        let url = try temporaryFileURL()
        let model = AppModel(fileURL: url)
        let subnet = try Subnet("192.0.2.0/24")
        try model.setNetwork(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(100), last: subnet.host(199)))
        let printer = Device(name: "Printer", address: subnet.host(2), mac: MACAddress("00:00:5e:00:53:02"))
        try model.add(printer)
        try model.add(Device(name: "Laptop", mac: MACAddress("00:00:5e:00:53:03")))

        let reloaded = AppModel(fileURL: url)
        #expect(reloaded.plan == model.plan)
        #expect(reloaded.map?.nextFree == subnet.host(1))

        try reloaded.removeDevice(id: printer.id)
        #expect(AppModel(fileURL: url).plan?.devices.map(\.name) == ["Laptop"])
    }

    @Test func aRefusedChangeIsNotSaved() throws {
        let url = try temporaryFileURL()
        let model = AppModel(fileURL: url)
        let subnet = try Subnet("192.0.2.0/24")
        try model.setNetwork(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(100), last: subnet.host(199)))
        try model.add(Device(name: "Router", address: subnet.host(1)))
        #expect(throws: PlanError.self) { try model.add(Device(name: "Copycat", address: subnet.host(1))) }
        #expect(AppModel(fileURL: url).plan?.devices.count == 1)
    }

    @Test func setsAsideAnUnreadableFile() throws {
        let url = try temporaryFileURL()
        try Data("not json".utf8).write(to: url)
        let model = AppModel(fileURL: url)
        #expect(model.plan == nil)
        #expect(model.notice?.contains("couldn’t be read") == true)
        let kept = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(kept.count == 1)
        #expect(kept.first?.hasPrefix("network.unreadable-") == true)
    }
}

private let documentationSubnet = try! Subnet("192.0.2.0/24")

private func mac(_ last: Int) -> MACAddress {
    MACAddress(bytes: [0x00, 0x00, 0x5e, 0x00, 0x53, UInt8(last)])!
}

/// A stand-in for the real scanner, so tests never touch the network.
private func fakeScan(unreachable: Int = 0, sightings: [Sighting] = [], failure: (any Error)? = nil) -> AppModel.ScanFunction {
    { subnet, progress in
        progress(0.5)
        if let failure { throw failure }
        return ScanResult(date: Date(timeIntervalSince1970: 1_800_000_000), subnet: subnet, interface: "en0",
                          probes: ProbeCounts(attempted: 253, sent: 253 - unreachable, unreachable: unreachable),
                          sightings: sightings)
    }
}

/// A model with the example network and a router at .1, scanning with `scan`.
@MainActor
private func modelWithRouter(at url: URL, scan: @escaping AppModel.ScanFunction) throws -> AppModel {
    let model = AppModel(fileURL: url, scan: scan, blockedRetryDelay: .milliseconds(10))
    if model.plan == nil {
        try model.setNetwork(subnet: documentationSubnet,
                             dhcpRange: DHCPRange(first: documentationSubnet.host(100), last: documentationSubnet.host(199)))
        try model.add(Device(name: "Router", address: documentationSubnet.host(1), mac: mac(1)))
    }
    return model
}

/// Counts calls from a scan closure, which may run off the main actor.
private final class Counter: Sendable {
    private let count = OSAllocatedUnfairLock(initialState: 0)
    func next() -> Int { count.withLock { $0 += 1; return $0 } }
    var value: Int { count.withLock { $0 } }
}

@MainActor
private func waitForScan(_ model: AppModel) async {
    for _ in 0..<200 where model.isScanning {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
struct ScanningTests {
    @Test func aGoodScanIsShownSavedAndReloaded() async throws {
        let url = try temporaryFileURL()
        let sightings = [Sighting(address: documentationSubnet.host(1), mac: mac(1)),
                         Sighting(address: documentationSubnet.host(2), mac: mac(9))]
        let model = try modelWithRouter(at: url, scan: fakeScan(sightings: sightings))
        model.startScan()
        await waitForScan(model)
        #expect(model.scanState == .idle)
        #expect(model.map?.status(of: documentationSubnet.host(2)) == .unknown(mac(9), inDHCPRange: false))
        #expect(model.map?.nextFree == documentationSubnet.host(3))
        #expect(FileManager.default.fileExists(atPath: model.scanFileURL.path))

        let reloaded = AppModel(fileURL: url, scan: fakeScan())
        #expect(reloaded.lastScan == model.lastScan)
        #expect(reloaded.map?.nextFree == documentationSubnet.host(3))
    }

    @Test func aBlockedScanIsReportedAndNeverSaved() async throws {
        let url = try temporaryFileURL()
        let good = try modelWithRouter(at: url, scan: fakeScan(sightings: [Sighting(address: documentationSubnet.host(2), mac: mac(9))]))
        good.startScan()
        await waitForScan(good)

        let model = try modelWithRouter(at: url, scan: fakeScan(unreachable: 252))
        model.startScan()
        await waitForScan(model)
        #expect(model.scanState == .blocked(ProbeCounts(attempted: 253, sent: 1, unreachable: 252)))
        // The earlier good scan is kept, so .2 still isn't offered as free.
        #expect(model.map?.nextFree == documentationSubnet.host(3))
        #expect(AppModel(fileURL: url).lastScan == good.lastScan)
    }

    @Test func aScanBlockedOnceIsTriedAgainBeforeTheUserIsTold() async throws {
        let calls = Counter()
        let model = try modelWithRouter(at: try temporaryFileURL()) { subnet, progress in
            // Blocked the first time, as while macOS is still checking local network access.
            let first = calls.next() == 1
            return try await fakeScan(unreachable: first ? 252 : 0,
                                      sightings: [Sighting(address: documentationSubnet.host(1), mac: mac(1))])(subnet, progress)
        }
        model.startScan()
        await waitForScan(model)
        #expect(calls.value == 2)
        #expect(model.scanState == .idle)
        #expect(model.lastScan?.isBlocked == false)
    }

    @Test func aScanBlockedTwiceIsReported() async throws {
        let calls = Counter()
        let model = try modelWithRouter(at: try temporaryFileURL()) { subnet, progress in
            _ = calls.next()
            return try await fakeScan(unreachable: 252)(subnet, progress)
        }
        model.startScan()
        await waitForScan(model)
        #expect(calls.value == 2)
        #expect(model.scanState == .blocked(ProbeCounts(attempted: 253, sent: 1, unreachable: 252)))
    }

    @Test func aFailedScanSaysWhy() async throws {
        let subnet = documentationSubnet
        let model = try modelWithRouter(at: try temporaryFileURL(),
                                        scan: fakeScan(failure: PlanError.addressOutsideSubnet(subnet.host(1), subnet)))
        model.startScan()
        await waitForScan(model)
        guard case .failed(let message) = model.scanState else {
            Issue.record("expected a failure, got \(model.scanState)")
            return
        }
        #expect(message.contains("192.0.2.1"))
        #expect(model.lastScan == nil)
    }

    @Test func anUnreadableLastScanIsIgnored() throws {
        let url = try temporaryFileURL()
        _ = try modelWithRouter(at: url, scan: fakeScan())
        try Data("not json".utf8).write(to: url.deletingLastPathComponent().appending(path: "last-scan.json"))
        let model = AppModel(fileURL: url)
        #expect(model.lastScan == nil)
        #expect(model.plan != nil)
        #expect(model.notice == nil)
    }

    @Test func correctingAMovedDeviceClearsItsWarning() async throws {
        let url = try temporaryFileURL()
        // The router answers at .5, not its listed .1.
        let model = try modelWithRouter(at: url, scan: fakeScan(sightings: [Sighting(address: documentationSubnet.host(5), mac: mac(1))]))
        model.startScan()
        await waitForScan(model)
        var router = try #require(model.plan?.devices.first)
        #expect(model.map?.warnings == [.moved(router, from: documentationSubnet.host(1), to: [documentationSubnet.host(5)])])

        router.address = documentationSubnet.host(5)
        try model.update(router)
        #expect(model.map?.warnings.isEmpty == true)
        #expect(AppModel(fileURL: url).map?.warnings.isEmpty == true)
    }

    @Test func linkingReplacesTheMAC() async throws {
        let url = try temporaryFileURL()
        let model = try modelWithRouter(at: url, scan: fakeScan(sightings: [Sighting(address: documentationSubnet.host(2), mac: mac(9))]))
        model.startScan()
        await waitForScan(model)
        let router = try #require(model.plan?.devices.first)
        try model.link(router.id, to: mac(9))
        #expect(AppModel(fileURL: url).plan?.devices.first?.mac == mac(9))
        #expect(model.map?.status(of: documentationSubnet.host(2)) == .seen(model.plan!.devices[0]))
    }
}

@MainActor
struct ReservedInRouterAppTests {
    @Test func markingAsReservedClearsTheWarningAndSurvivesARelaunch() throws {
        let url = try temporaryFileURL()
        let model = try modelWithRouter(at: url, scan: fakeScan())
        var camera = Device(name: "Camera", address: documentationSubnet.host(150))
        try model.add(camera)
        #expect(AddressMap(plan: model.plan!, scan: nil).warnings.count == 1)

        camera.reservedInRouter = true
        try model.update(camera)
        #expect(AddressMap(plan: model.plan!, scan: nil).warnings.isEmpty)
        #expect(AddressMap(plan: AppModel(fileURL: url).plan!, scan: nil).warnings.isEmpty)

        camera.reservedInRouter = false
        try model.update(camera)
        #expect(AddressMap(plan: AppModel(fileURL: url).plan!, scan: nil).warnings.count == 1)
    }
}

@MainActor
struct ResetTests {
    @Test func resetStartsAgainAndSurvivesARelaunch() async throws {
        let url = try temporaryFileURL()
        let model = try modelWithRouter(at: url, scan: fakeScan(sightings: [Sighting(address: documentationSubnet.host(1), mac: mac(1))]))
        model.startScan()
        await waitForScan(model)
        #expect(model.lastScan != nil)
        #expect(FileManager.default.fileExists(atPath: model.scanFileURL.path(percentEncoded: false)))

        try model.reset(movingToTrash: false)
        #expect(model.plan == nil)
        #expect(model.lastScan == nil)
        #expect(model.map == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: model.scanFileURL.path(percentEncoded: false)))

        let relaunched = AppModel(fileURL: url)
        #expect(relaunched.plan == nil)
        #expect(relaunched.lastScan == nil)
    }
}

@MainActor
struct ImportExportTests {
    @Test func exportDeleteImportBringsTheDeviceBack() throws {
        let url = try temporaryFileURL()
        let model = try modelWithRouter(at: url, scan: fakeScan())
        try model.add(Device(name: "Printer", address: documentationSubnet.host(2), mac: mac(2), notes: "Upstairs"))
        let file = url.deletingLastPathComponent().appending(path: DeviceFile.defaultName)
        try Data(DeviceCSV.export(model.plan!).utf8).write(to: file)

        let printer = try #require(model.plan?.device(at: documentationSubnet.host(2)))
        try model.removeDevice(id: printer.id)
        let preview = try ImportPreview(csv: DeviceFile.text(at: file), into: model.plan!)
        #expect(preview.added.map(\.device.name) == ["Printer"])
        try model.applyImport(preview)

        let reloaded = AppModel(fileURL: url)
        #expect(reloaded.plan?.device(at: documentationSubnet.host(2))?.notes == "Upstairs")
        #expect(reloaded.plan?.devices.count == 2)
    }

    @Test func anImportIsRefusedIfTheListChangedSinceThePreview() throws {
        let model = try modelWithRouter(at: try temporaryFileURL(), scan: fakeScan())
        let preview = try ImportPreview(csv: "name,address\nTablet,20\n", into: model.plan!)
        try model.add(Device(name: "Camera", address: documentationSubnet.host(7)))
        #expect(throws: CSVImportError.self) { try model.applyImport(preview) }
        #expect(model.plan?.devices.count == 2)
    }

    @Test func readsFilesSavedAsWindowsLatin1() throws {
        let file = try temporaryFileURL().deletingLastPathComponent().appending(path: "old.csv")
        try Data("name,address\nCaf\u{E9} speaker,9\n".data(using: .windowsCP1252)!).write(to: file)
        let rows = try DeviceCSV.read(DeviceFile.text(at: file), subnet: documentationSubnet).rows
        #expect(rows.first?.name == "Caf\u{E9} speaker")
    }
}

@MainActor
struct ViewSmokeTests {
    private func render(_ view: some View) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 980, height: 640)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width > 0)
    }

    @Test func hostDetailRendersForEveryKindOfHost() throws {
        let model = try modelWithRouter(at: try temporaryFileURL(), scan: fakeScan())
        let map = AddressMap(plan: model.plan!, scan: nil)
        for number in [1, 2, 120] {
            let address = documentationSubnet.host(number)
            render(HostDetailView(map: map, address: address, isNextFree: map.nextFree == address,
                                  warnings: [], hint: "Click to add a device at this address."))
        }
    }

    @Test func importPreviewRenders() throws {
        let model = try modelWithRouter(at: try temporaryFileURL(), scan: fakeScan())
        let csv = "name,address,mac,room\nMain router,1,00:00:5e:00:53:01,Hall\nTablet,20,,\n"
        let preview = try ImportPreview(csv: csv, into: model.plan!)
        render(ImportPreviewView(preview: preview, fileName: "devices.csv", onImport: {}, onCancel: {}))
    }

    @Test func setupScreenRenders() throws {
        render(ContentView(model: AppModel(fileURL: try temporaryFileURL())))
    }

    @Test func listAndGridRender() throws {
        let model = AppModel(fileURL: try temporaryFileURL())
        let subnet = try Subnet("192.0.2.0/24")
        try model.setNetwork(subnet: subnet, dhcpRange: DHCPRange(first: subnet.host(100), last: subnet.host(199)))
        try model.add(Device(name: "Router", address: subnet.host(1), mac: MACAddress("00:00:5e:00:53:01")))
        render(ContentView(model: model))
    }

    @Test func gridRendersAfterAScan() async throws {
        let model = try modelWithRouter(at: try temporaryFileURL(), scan: fakeScan(sightings: [
            Sighting(address: documentationSubnet.host(1), mac: mac(2)),
            Sighting(address: documentationSubnet.host(3), mac: mac(1)),
            Sighting(address: documentationSubnet.host(2), mac: mac(9)),
            Sighting(address: documentationSubnet.host(150), mac: mac(10)),
        ]))
        try model.add(Device(name: "Camera", address: documentationSubnet.host(150)))
        model.startScan()
        await waitForScan(model)
        #expect(model.map?.warnings.count == 3)
        render(ContentView(model: model))
    }
}
