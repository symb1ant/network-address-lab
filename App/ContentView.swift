// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AppKit
import SwiftUI

/// What the device editor sheet is for.
enum EditorRequest: Identifiable {
    case new(address: IPv4Address?, mac: MACAddress? = nil)
    case edit(Device)

    var id: String {
        switch self {
        case .new(let address, let mac): "new-\(address?.description ?? "")-\(mac?.description ?? "")"
        case .edit(let device): device.id.uuidString
        }
    }
}

/// The one window: network setup on first launch, then the device list beside the address grid.
struct ContentView: View {
    let model: AppModel
    @State private var selection: Device.ID?
    @State private var editor: EditorRequest?
    @State private var editingNetwork = false
    @State private var pendingDelete: Device?
    @State private var chosenUnknown: Sighting?
    @State private var linking: Sighting?
    @State private var errorMessage: String?
    @State private var exporting: DeviceCSVDocument?
    @State private var importing = false
    @State private var importPreview: (preview: ImportPreview, fileName: String)?
    @State private var confirmingReset = false

    var body: some View {
        Group {
            if let map = model.map {
                main(map)
            } else {
                NetworkSettingsView(model: model, plan: nil, onDone: {})
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .onChange(of: model.fileRequest) { _, request in
            guard let request, let plan = model.plan else { return }
            model.fileRequest = nil
            switch request {
            case .exportDevices: exporting = DeviceCSVDocument(text: DeviceCSV.export(plan))
            case .importDevices: importing = true
            case .reset: confirmingReset = true
            }
        }
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            document: exporting,
            contentType: .commaSeparatedText,
            defaultFilename: DeviceFile.defaultName
        ) { result in
            if case .failure(let error) = result { errorMessage = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            readImport(result)
        }
        .sheet(isPresented: Binding(get: { importPreview != nil }, set: { if !$0 { importPreview = nil } })) {
            if let importPreview {
                ImportPreviewView(preview: importPreview.preview, fileName: importPreview.fileName) {
                    do {
                        try model.applyImport(importPreview.preview)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                    self.importPreview = nil
                } onCancel: {
                    self.importPreview = nil
                }
            }
        }
        .sheet(item: $editor) { request in
            if let plan = model.plan {
                DeviceEditorView(model: model, plan: plan, request: request) { saved in
                    selection = saved
                    editor = nil
                } onCancel: {
                    editor = nil
                }
            }
        }
        .sheet(isPresented: $editingNetwork) {
            NetworkSettingsView(model: model, plan: model.plan) { editingNetwork = false }
                .frame(width: 460)
        }
        .sheet(item: $linking) { sighting in
            if let plan = model.plan {
                LinkDeviceView(plan: plan, sighting: sighting) { device in
                    do {
                        try model.link(device.id, to: sighting.mac)
                        selection = device.id
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                    linking = nil
                } onCancel: {
                    linking = nil
                }
            }
        }
        .confirmationDialog(
            "Unknown device at \(chosenUnknown?.address.description ?? "")",
            isPresented: Binding(get: { chosenUnknown != nil }, set: { if !$0 { chosenUnknown = nil } }),
            presenting: chosenUnknown
        ) { sighting in
            Button("Add as Device…") { editor = .new(address: sighting.address, mac: sighting.mac) }
            Button("Link to a Device on Your List…") { linking = sighting }
                .disabled(model.plan?.devices.isEmpty ?? true)
        } message: { sighting in
            Text("It answered as \(sighting.mac.description)"
                + (sighting.mac.isLocallyAdministered
                    ? ", a private MAC address that may change. If it’s a device you’ve listed, link it." : "."))
        }
        .confirmationDialog("Reset everything?", isPresented: $confirmingReset) {
            Button("Reset Everything", role: .destructive) {
                do {
                    try model.reset()
                } catch {
                    errorMessage = "Network Address Lab couldn’t be reset. \(error.localizedDescription)"
                }
            }
            Button("Export Devices First…") { model.fileRequest = .exportDevices }
        } message: {
            let count = model.plan?.devices.count ?? 0
            Text("This removes all \(count == 1 ? "1 device" : "\(count) devices") on your list, the network settings "
                + "and the last scan, and starts again. The saved files are moved to the Trash.")
        }
        .confirmationDialog(
            "Delete \(pendingDelete?.name ?? "this device")?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { device in
            Button("Delete", role: .destructive) { delete(device) }
        } message: { _ in
            Text("It will be removed from your list.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(
            "Your saved list",
            isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.notice ?? "")
        }
    }

    private func main(_ map: AddressMap) -> some View {
        let plan = map.plan
        return NavigationSplitView {
            DeviceListView(
                map: map,
                selection: $selection,
                onEdit: { editor = .edit($0) },
                onDelete: { pendingDelete = $0 }
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
            .toolbar {
                ToolbarItem {
                    Button("Add Device", systemImage: "plus") { editor = .new(address: map.nextFree) }
                        .help("Add a device to your list")
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                ScanBanner(model: model, map: map)
                WarningsView(map: map) { device in
                    selection = device.id
                } onEdit: { device in
                    editor = .edit(device)
                } onFix: { device in
                    do {
                        try model.update(device)
                        selection = device.id
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                }
                AddressGridView(map: map, selection: $selection) { address in
                    editor = .new(address: address)
                } onUnknown: { sighting in
                    chosenUnknown = sighting
                }
                LegendView(scanned: map.scan != nil, hasRange: plan.dhcpRange != nil, hasWarnings: !map.warnings.isEmpty,
                           hasReserved: map.plan.devices.contains { device in
                               device.reservedInRouter && device.address.map(map.plan.isInDHCPRange) == true
                           })
            }
            .padding()
            .navigationTitle(plan.subnet.description)
            .navigationSubtitle(plan.dhcpRange.map { "DHCP \($0.first.description) – \($0.last.description)" }
                ?? "DHCP range not set")
            .toolbar {
                ToolbarItemGroup {
                    if plan.dhcpRange == nil {
                        Button("Add the DHCP range to see the next free address") { editingNetwork = true }
                            .help("Open Network Settings to add the range of addresses the router gives out")
                    } else {
                        NextFreeLabel(address: map.nextFree)
                        CopyNextFreeButton(address: map.nextFree)
                            .keyboardShortcut("c", modifiers: [.command, .shift])
                    }
                    Button("Scan", systemImage: HostStyle.answeringSymbol) { model.startScan() }
                        .keyboardShortcut("r")
                        .disabled(model.isScanning)
                        .help("Find what is answering on \(plan.subnet.description) (⌘R)")
                    Menu("Import or Export", systemImage: "arrow.up.arrow.down.square") {
                        Button("Import Devices…") { model.fileRequest = .importDevices }
                        Button("Export Devices…") { model.fileRequest = .exportDevices }
                    }
                    .help("Import devices from a CSV file, or export your list as one")
                    Button("Network Settings", systemImage: "network") { editingNetwork = true }
                        .help("Change the network or its DHCP range")
                }
            }
        }
    }

    /// Reads a chosen file and shows what importing it would change. A bad row is reported by number.
    private func readImport(_ result: Result<URL, any Error>) {
        guard let plan = model.plan else { return }
        do {
            let url = try result.get()
            let preview = try ImportPreview(csv: DeviceFile.text(at: url), into: plan)
            importPreview = (preview, url.lastPathComponent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ device: Device) {
        do {
            try model.removeDevice(id: device.id)
            if selection == device.id { selection = nil }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Above the grid: what the last scan says, a scan in progress, or why a scan didn't work.
struct ScanBanner: View {
    let model: AppModel
    let map: AddressMap

    private static let localNetworkSettings =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!

    var body: some View {
        switch model.scanState {
        case .scanning(let progress):
            banner(symbol: HostStyle.answeringSymbol, color: .blue) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Scanning \(map.plan.subnet.description)…")
                    ProgressView(value: progress).frame(maxWidth: 320)
                }
            } actions: {
                Button("Cancel") { model.cancelScan() }
            }
        case .blocked(let probes):
            banner(symbol: "hand.raised.fill", color: .red) {
                Text("macOS blocked the scan (\(probes.unreachable) of \(probes.attempted) addresses refused), "
                    + "so it says nothing about which addresses are free. Allow Network Address Lab under "
                    + "Privacy & Security › Local Network in System Settings, then scan again.")
            } actions: {
                Button("Open Settings") { NSWorkspace.shared.open(Self.localNetworkSettings) }
                Button("Scan Again") { model.startScan() }
            }
        case .failed(let message):
            banner(symbol: "exclamationmark.triangle.fill", color: .orange) {
                Text(message)
            } actions: {
                Button("Try Again") { model.startScan() }
            }
        case .idle:
            if let scan = map.scan {
                let unknown = map.unknownSightings.count
                banner(symbol: "clock", color: .secondary) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last scan \(Text(scan.date, style: .relative)) ago, on \(scan.interface): \(scan.sightings.count) answering, \(unknown) unknown.")
                        Text("macOS remembers devices for up to about 20 minutes, so one that has just left may still show as answering.")
                            .foregroundStyle(.secondary)
                    }
                } actions: {
                    Button("Scan Again") { model.startScan() }
                }
            } else {
                banner(symbol: "exclamationmark.triangle.fill", color: .yellow) {
                    Text(map.plan.dhcpRange == nil
                        ? "No scan yet. Until you add the DHCP range in Network Settings, no address is called free."
                        : model.lastScan == nil
                        ? "No scan yet. “Free” only means not on your list and not in the DHCP range: something you haven’t listed may still be using it."
                        : "The last scan was of \(model.lastScan!.subnet.description), not this network. Until you scan, “free” doesn’t take into account what is answering.")
                } actions: {
                    Button("Scan") { model.startScan() }
                }
            }
        }
    }

    private func banner(symbol: String, color: Color, @ViewBuilder content: () -> some View,
                        @ViewBuilder actions: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            // A line limit keeps the banner short however narrow the window is measured.
            content()
                .lineLimit(4)
                .layoutPriority(1)
            Spacer(minLength: 8)
            actions()
                .fixedSize()
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Picks the listed device an unknown MAC belongs to. Its MAC is replaced with the one seen.
struct LinkDeviceView: View {
    let plan: NetworkPlan
    let sighting: Sighting
    let onLink: (Device) -> Void
    let onCancel: () -> Void
    @State private var choice: Device.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Link \(sighting.mac.description) to a Device").font(.headline)
            Text("It answered at \(sighting.address.description). The device you pick will be matched by this MAC address from now on, replacing the one it had.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(plan.sortedDevices, selection: $choice) { device in
                VStack(alignment: .leading) {
                    Text(device.name)
                    Text([device.address?.description, device.mac?.description].compactMap(\.self).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(device.id)
            }
            .frame(minHeight: 200)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Link") {
                    if let device = plan.devices.first(where: { $0.id == choice }) { onLink(device) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(choice == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

/// The toolbar's "Next free" address.
struct NextFreeLabel: View {
    let address: IPv4Address?

    var body: some View {
        Group {
            if let address {
                HStack(spacing: 6) {
                    Text("Next free:").foregroundStyle(.secondary)
                    Text(address.description).monospacedDigit().textSelection(.enabled)
                }
            } else {
                Text("No free address").foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .padding(.horizontal, 6)
    }
}

/// Copies the next free address. Icon only, like other toolbar buttons, so the toolbar never has to
/// cut its label short; the icon turns into a tick for a moment after copying.
struct CopyNextFreeButton: View {
    let address: IPv4Address?
    @State private var copied = false

    var body: some View {
        Button {
            guard let address else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(address.description, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : "Copy Next Free Address", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .disabled(address == nil)
        .help(address.map { "Copy \($0.description) to the clipboard" } ?? "There is no free address to copy")
    }
}
