// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The user's devices, by address. Double-click or Return edits; Delete removes, after asking.
struct DeviceListView: View {
    let plan: NetworkPlan
    @Binding var selection: Device.ID?
    let onEdit: (Device) -> Void
    let onDelete: (Device) -> Void

    private func device(_ id: Device.ID?) -> Device? {
        plan.devices.first { $0.id == id }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(plan.sortedDevices) { device in
                DeviceRow(device: device, inDHCPRange: device.address.map(plan.dhcpRange.contains) ?? false)
                    .tag(device.id)
            }
        }
        .contextMenu(forSelectionType: Device.ID.self) { ids in
            if let device = device(ids.first) {
                Button("Edit…") { onEdit(device) }
                Button("Delete…", role: .destructive) { onDelete(device) }
            }
        } primaryAction: { ids in
            if let device = device(ids.first) { onEdit(device) }
        }
        .onDeleteCommand {
            if let device = device(selection) { onDelete(device) }
        }
        .overlay {
            if plan.devices.isEmpty {
                ContentUnavailableView(
                    "No Devices",
                    systemImage: "tag",
                    description: Text("Add a device with the + button, or click an address on the grid.")
                )
            }
        }
    }
}

private struct DeviceRow: View {
    let device: Device
    let inDHCPRange: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(device.name).fontWeight(.medium)
            HStack(spacing: 6) {
                Text(device.address?.description ?? "No address")
                    .monospacedDigit()
                if inDHCPRange {
                    Text("in DHCP range")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .background(.orange.opacity(0.25), in: Capsule())
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if let mac = device.mac {
                Text(mac.description)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
