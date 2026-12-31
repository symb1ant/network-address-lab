// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AppKit
import Foundation
import SwiftUI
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
        #expect(reloaded.plan?.nextFree == subnet.host(1))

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

@MainActor
struct ViewSmokeTests {
    private func render(_ view: some View) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 980, height: 640)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width > 0)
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
}
