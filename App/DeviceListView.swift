// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The user's devices, by address, with where each was seen in the last scan. Double-click or Return
/// edits; Delete removes, after asking.
struct DeviceListView: View {
    let map: AddressMap
    @Binding var selection: Device.ID?
    let onEdit: (Device) -> Void
    let onDelete: (Device) -> Void

    private func device(_ id: Device.ID?) -> Device? {
        map.plan.devices.first { $0.id == id }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(map.plan.sortedDevices) { device in
                DeviceRow(
                    device: device,
                    reserved: device.reservedInRouter && device.address.map(map.plan.dhcpRange.contains) == true,
                    sighting: map.sighting(of: device),
                    warnings: map.warnings(for: device)
                )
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
            if map.plan.devices.isEmpty {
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
    let reserved: Bool
    let sighting: DeviceSighting
    let warnings: [AddressWarning]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(device.name).fontWeight(.medium)
            HStack(spacing: 6) {
                Text(device.address?.description ?? "No address")
                    .monospacedDigit()
                if reserved {
                    Badge(text: "reserved in router", color: .blue)
                        .help("The router has been set to always give this device its address.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if let mac = device.mac {
                HStack(spacing: 6) {
                    Text(mac.description)
                        .font(.caption.monospaced())
                    if mac.isLocallyAdministered {
                        Badge(text: "private", color: .gray)
                            .help("A private MAC address, made up by the device for this network. It may change, and then the device needs linking again.")
                    }
                }
                .foregroundStyle(.secondary)
            }
            ForEach(warnings) { warning in
                Label {
                    Text(warning.title)
                } icon: {
                    WarningBadge()
                }
                .font(.caption.weight(.medium))
                .help(warning.message)
            }
            if let text = sightingText {
                Label(text.words, systemImage: text.symbol)
                    .font(.caption)
                    .foregroundStyle(text.symbol == HostStyle.answeringSymbol ? Color.primary : .secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var sightingText: (words: String, symbol: String)? {
        switch sighting {
        case .notScanned: nil
        case .notSeen: ("Not seen in the last scan", "moon.zzz")
        case .atListedAddress: ("Answering", HostStyle.answeringSymbol)
        case .elsewhere(let addresses):
            ("Seen at \(addresses.map(\.description).joined(separator: ", "))", HostStyle.answeringSymbol)
        case .addressAnswering(let mac): ("Its address answered, as \(mac)", HostStyle.answeringSymbol)
        }
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 4)
            .background(color.opacity(0.25), in: Capsule())
    }
}
