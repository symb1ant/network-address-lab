// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The warnings under the scan banner, each with what can be done about it. Collapsible, so a
/// long list doesn't crowd out the grid.
struct WarningsView: View {
    let map: AddressMap
    let onSelect: (Device) -> Void
    let onEdit: (Device) -> Void
    /// Saves a corrected device. Returns an error message if it couldn't be saved.
    let onFix: (Device) -> String?

    @State private var expanded = true
    @State private var fixError: String?

    static let symbol = "exclamationmark.triangle.fill"

    var body: some View {
        let warnings = map.warnings
        if !warnings.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(warnings) { warning in
                            row(warning)
                        }
                        if let fixError {
                            Text(fixError).font(.callout).foregroundStyle(.red)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
            } label: {
                Label(warnings.count == 1 ? "1 warning" : "\(warnings.count) warnings", systemImage: Self.symbol)
                    .foregroundStyle(.orange)
                    .font(.callout.weight(.semibold))
            }
            .padding(10)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func row(_ warning: AddressWarning) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(warning.title).fontWeight(.medium)
                Text(warning.message)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            .font(.callout)
            .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if let fix = quickFix(for: warning) {
                    Button(fix.label) { fixError = onFix(fix.device) }
                        .help(fix.help)
                }
                Button("Edit…") { onEdit(warning.device) }
            }
            .fixedSize()
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelect(warning.device) }
    }

    /// The one-click correction for a warning, where there is an obvious one.
    private func quickFix(for warning: AddressWarning) -> (label: String, help: String, device: Device)? {
        var device = warning.device
        switch warning {
        case .inDHCPRange(_, let address):
            guard let free = map.nextFree else { return nil }
            device.address = free
            return ("Move to \(free)", "Change \(device.name)’s listed address from \(address) to the next free address, \(free)", device)
        case .moved(_, _, let addresses):
            guard addresses.count == 1, let address = addresses.first, map.plan.device(at: address) == nil else { return nil }
            device.address = address
            return ("Use \(address)", "Change \(device.name)’s listed address to \(address), where it answered", device)
        case .wrongMAC:
            // Either the MAC on the list is wrong or another device has taken the address: the user
            // has to say which, in the editor.
            return nil
        }
    }
}
