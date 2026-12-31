// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AppKit
import SwiftUI

/// What the device editor sheet is for.
enum EditorRequest: Identifiable {
    case new(address: IPv4Address?)
    case edit(Device)

    var id: String {
        switch self {
        case .new(let address): "new-\(address?.description ?? "")"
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
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let plan = model.plan {
                main(plan)
            } else {
                NetworkSettingsView(model: model, plan: nil, onDone: {})
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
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

    private func main(_ plan: NetworkPlan) -> some View {
        NavigationSplitView {
            DeviceListView(
                plan: plan,
                selection: $selection,
                onEdit: { editor = .edit($0) },
                onDelete: { pendingDelete = $0 }
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
            .toolbar {
                ToolbarItem {
                    Button("Add Device", systemImage: "plus") { editor = .new(address: plan.nextFree) }
                        .help("Add a device to your list")
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                NoScanBanner()
                AddressGridView(plan: plan, selection: $selection) { address in
                    editor = .new(address: address)
                }
                LegendView()
            }
            .padding()
            .navigationTitle(plan.subnet.description)
            .navigationSubtitle("DHCP \(plan.dhcpRange.first.description) – \(plan.dhcpRange.last.description)")
            .toolbar {
                ToolbarItemGroup {
                    NextFreeView(address: plan.nextFree)
                    Button("Network Settings", systemImage: "network") { editingNetwork = true }
                        .help("Change the network or its DHCP range")
                }
            }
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

/// Until scanning arrives in milestone 2, "free" can't take into account what is answering.
struct NoScanBanner: View {
    var body: some View {
        Label {
            Text("No scan yet. “Free” only means not on your list and not in the DHCP range: "
                + "something you haven’t listed may still be using it.")
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// The toolbar's "Next free" address, with a button that copies it.
struct NextFreeView: View {
    let address: IPv4Address?
    @State private var copied = false

    var body: some View {
        if let address {
            HStack(spacing: 6) {
                Text("Next free:").foregroundStyle(.secondary)
                Text(address.description).monospacedDigit().textSelection(.enabled)
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(address.description, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                .labelStyle(.titleAndIcon)
                .help("Copy \(address.description) to the clipboard")
            }
            .padding(.horizontal, 4)
        } else {
            Text("No free address").foregroundStyle(.secondary)
        }
    }
}
